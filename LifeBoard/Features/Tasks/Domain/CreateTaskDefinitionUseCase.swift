import Foundation

private final class CreateTaskDefinitionMutationState: @unchecked Sendable {
    private let lock = NSLock()
    private var storedError: Error?
    private var storedCreatedCount = 0

    func recordError(_ error: Error) {
        lock.lock()
        if storedError == nil {
            storedError = error
        }
        lock.unlock()
    }

    func addCreatedCount(_ count: Int) {
        lock.lock()
        storedCreatedCount += count
        lock.unlock()
    }

    func firstError() -> Error? {
        lock.lock()
        let error = storedError
        lock.unlock()
        return error
    }

    func createdCount() -> Int {
        lock.lock()
        let count = storedCreatedCount
        lock.unlock()
        return count
    }
}

public final class CreateTaskDefinitionUseCase: @unchecked Sendable {
    let repository: TaskDefinitionRepositoryProtocol
    private let taskTagLinkRepository: TaskTagLinkRepositoryProtocol?
    private let taskDependencyRepository: TaskDependencyRepositoryProtocol?
    private let recurrenceMaterializer: RecurringTaskMaterializer

    /// Initializes a new instance.
    public init(
        repository: TaskDefinitionRepositoryProtocol,
        taskTagLinkRepository: TaskTagLinkRepositoryProtocol? = nil,
        taskDependencyRepository: TaskDependencyRepositoryProtocol? = nil,
        plannedSeriesEpoch: Date = PlannedSeriesEpoch.resolve()
    ) {
        self.repository = repository
        self.taskTagLinkRepository = taskTagLinkRepository
        self.taskDependencyRepository = taskDependencyRepository
        self.recurrenceMaterializer = RecurringTaskMaterializer(
            repository: repository,
            taskTagLinkRepository: taskTagLinkRepository,
            plannedSeriesEpoch: plannedSeriesEpoch
        )
    }

    /// Executes execute.
    public func execute(
        title: String,
        projectID: UUID,
        dueDate: Date?,
        details: String?,
        completion: @escaping @Sendable (Result<TaskDefinition, Error>) -> Void
    ) {
        let request = CreateTaskDefinitionRequest(
            title: title,
            details: details,
            projectID: projectID,
            dueDate: dueDate,
            createdAt: Date()
        )
        execute(request: request, completion: completion)
    }

    /// Executes execute.
    public func execute(
        request: CreateTaskDefinitionRequest,
        scheduleIsIndependent: Bool = false,
        completion: @escaping @Sendable (Result<TaskDefinition, Error>) -> Void
    ) {
        persist(request: request, scheduleIsIndependent: scheduleIsIndependent) { result in
            if case .success(let createdTask) = result { Self.announce(createdTask) }
            completion(result)
        }
    }

    /// Writes the task, its links and its repeats, and tells nobody. A batch
    /// announces its tasks once every one of them is stored.
    func persist(
        request: CreateTaskDefinitionRequest,
        scheduleIsIndependent: Bool,
        completion: @escaping @Sendable (Result<TaskDefinition, Error>) -> Void
    ) {
        var normalizedRequest = normalizedRequestForStorage(request)
        if scheduleIsIndependent {
            normalizedRequest.dueDate = request.dueDate
            normalizedRequest.scheduledStartAt = request.scheduledStartAt
            normalizedRequest.scheduledEndAt = request.scheduledEndAt
            normalizedRequest.isAllDay = request.scheduledStartAt == nil && request.plannedDate != nil
        }
        let persistedRequest = normalizedRequest

        repository.create(request: persistedRequest) { result in
            switch result {
            case .success(let createdTask):
                self.persistLinks(taskID: createdTask.id, request: persistedRequest) { linkResult in
                    switch linkResult {
                    case .success:
                        self.materializeRecurringTasksIfNeeded(
                            rootTask: createdTask,
                            rootRequest: persistedRequest
                        ) { recurrenceResult in
                            completion(recurrenceResult.map { _ in createdTask })
                        }
                    case .failure(let error):
                        completion(.failure(error))
                    }
                }
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    static func announce(_ createdTask: TaskDefinition) {
        TaskNotificationDispatcher.postOnMain(name: NSNotification.Name("TaskCreated"), object: createdTask)
        let payload = HomeTaskMutationPayload(
            reason: .created,
            source: "createTaskDefinitionUseCase",
            taskID: createdTask.id,
            newIsComplete: createdTask.isComplete,
            newDueDate: createdTask.dueDate,
            newCompletionDate: createdTask.dateCompleted,
            newProjectID: createdTask.projectID,
            newPriorityRawValue: createdTask.priority.rawValue
        )
        TaskNotificationDispatcher.postOnMain(name: .homeTaskMutation, userInfo: payload.userInfo)
    }

    /// Executes maintainRecurringSeries.
    public func maintainRecurringSeries(daysAhead: Int = 45, completion: @escaping @Sendable (Result<Int, Error>) -> Void) {
        recurrenceMaterializer.maintainAllSeries(daysAhead: daysAhead, completion: completion)
    }

    /// Executes persistLinks.
    private func persistLinks(
        taskID: UUID,
        request: CreateTaskDefinitionRequest,
        completion: @escaping @Sendable (Result<Void, Error>) -> Void
    ) {
        let group = DispatchGroup()
        let state = CreateTaskDefinitionMutationState()

        if let taskTagLinkRepository {
            group.enter()
            taskTagLinkRepository.replaceTagLinks(taskID: taskID, tagIDs: request.tagIDs) { result in
                if case .failure(let error) = result {
                    state.recordError(error)
                }
                group.leave()
            }
        }

        if let taskDependencyRepository {
            group.enter()
            let dependencies = request.dependencies.map { dependency in
                TaskDependencyLinkDefinition(
                    id: dependency.id,
                    taskID: taskID,
                    dependsOnTaskID: dependency.dependsOnTaskID,
                    kind: dependency.kind,
                    createdAt: dependency.createdAt
                )
            }
            taskDependencyRepository.replaceDependencies(taskID: taskID, dependencies: dependencies) { result in
                if case .failure(let error) = result {
                    state.recordError(error)
                }
                group.leave()
            }
        }

        group.notify(queue: .main) {
            if let firstError = state.firstError() {
                completion(.failure(firstError))
            } else {
                completion(.success(()))
            }
        }
    }

    /// Executes normalizedRequestForSeriesRoot.
    private func normalizedRequestForSeriesRoot(_ request: CreateTaskDefinitionRequest) -> CreateTaskDefinitionRequest {
        guard request.repeatPattern != nil else { return request }
        var normalized = request
        normalized.recurrenceSeriesID = request.recurrenceSeriesID ?? UUID()
        return normalized
    }

    private func normalizedRequestForStorage(_ request: CreateTaskDefinitionRequest) -> CreateTaskDefinitionRequest {
        var normalized = normalizedRequestForSeriesRoot(request)

        if normalized.isAllDay {
            let allDayAnchorDate = normalized.dueDate ?? normalized.scheduledStartAt ?? normalized.scheduledEndAt
            guard let allDayAnchorDate else {
                normalized.scheduledStartAt = nil
                normalized.scheduledEndAt = nil
                return normalized
            }
            let schedule = TaskScheduleNormalizer.normalize(
                deadlineDate: allDayAnchorDate,
                existingScheduledStartAt: nil,
                existingScheduledEndAt: nil,
                estimatedDuration: normalized.estimatedDuration,
                preserveExistingDuration: false,
                allDayIntent: true
            )
            normalized.dueDate = schedule.dueDate
            normalized.scheduledStartAt = nil
            normalized.scheduledEndAt = nil
            normalized.isAllDay = schedule.isAllDay
            return normalized
        }

        let hasAnyScheduleInput = normalized.dueDate != nil
            || normalized.scheduledStartAt != nil
            || normalized.scheduledEndAt != nil
        guard hasAnyScheduleInput else { return normalized }

        if let start = normalized.scheduledStartAt,
           let end = normalized.scheduledEndAt,
           end > start {
            normalized.dueDate = normalized.dueDate ?? start
            normalized.isAllDay = false
            return normalized
        }

        let fallbackDuration = max(normalized.estimatedDuration ?? (30 * 60), 60)
        let startCandidate = normalized.scheduledStartAt
            ?? normalized.dueDate
            ?? normalized.scheduledEndAt.map { $0.addingTimeInterval(-fallbackDuration) }
        guard let startCandidate else { return normalized }

        let inferredDuration: TimeInterval?
        if let scheduledEndAt = normalized.scheduledEndAt, scheduledEndAt > startCandidate {
            inferredDuration = scheduledEndAt.timeIntervalSince(startCandidate)
        } else {
            inferredDuration = normalized.estimatedDuration
        }

        let schedule = TaskScheduleNormalizer.normalize(
            deadlineDate: startCandidate,
            existingScheduledStartAt: nil,
            existingScheduledEndAt: nil,
            estimatedDuration: inferredDuration,
            preserveExistingDuration: false,
            allDayIntent: false
        )
        normalized.dueDate = schedule.dueDate
        normalized.scheduledStartAt = schedule.scheduledStartAt
        normalized.scheduledEndAt = schedule.scheduledEndAt
        normalized.isAllDay = schedule.isAllDay
        return normalized
    }

    /// Executes materializeRecurringTasksIfNeeded.
    private func materializeRecurringTasksIfNeeded(
        rootTask: TaskDefinition,
        rootRequest: CreateTaskDefinitionRequest,
        completion: @escaping @Sendable (Result<Void, Error>) -> Void
    ) {
        guard
            let repeatPattern = rootRequest.repeatPattern,
            rootRequest.recurrenceAnchor == .scheduledDate,
            rootTask.dueDate ?? rootRequest.scheduledStartAt ?? rootRequest.plannedDate != nil
        else {
            completion(.success(()))
            return
        }

        recurrenceMaterializer.materializeSeries(
            rootTask: rootTask,
            rootRequest: rootRequest,
            repeatPattern: repeatPattern,
            daysAhead: 45,
            completion: completion
        )
    }
}

private final class RecurringTaskMaterializer: @unchecked Sendable {
    private let repository: TaskDefinitionRepositoryProtocol
    private let taskTagLinkRepository: TaskTagLinkRepositoryProtocol?
    private let plannedSeriesEpoch: Date

    /// Initializes a new instance.
    init(
        repository: TaskDefinitionRepositoryProtocol,
        taskTagLinkRepository: TaskTagLinkRepositoryProtocol?,
        plannedSeriesEpoch: Date
    ) {
        self.repository = repository
        self.taskTagLinkRepository = taskTagLinkRepository
        self.plannedSeriesEpoch = plannedSeriesEpoch
    }

    /// Executes maintainAllSeries.
    func maintainAllSeries(daysAhead: Int, completion: @escaping @Sendable (Result<Int, Error>) -> Void) {
        repository.fetchAll(query: nil) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let allTasks):
                let roots = allTasks.filter { $0.recurrenceSeriesID != nil && $0.repeatPattern != nil }
                guard roots.isEmpty == false else {
                    completion(.success(0))
                    return
                }

                let group = DispatchGroup()
                let state = CreateTaskDefinitionMutationState()

                for root in roots {
                    guard let repeatPattern = root.repeatPattern else { continue }
                    let rootRequest = CreateTaskDefinitionRequest(
                        id: root.id,
                        recurrenceSeriesID: root.recurrenceSeriesID,
                        title: root.title,
                        details: root.details,
                        projectID: root.projectID,
                        projectName: root.projectName,
                        iconSymbolName: root.iconSymbolName,
                        lifeAreaID: root.lifeAreaID,
                        sectionID: root.sectionID,
                        dueDate: root.dueDate,
                        scheduledStartAt: root.scheduledStartAt,
                        scheduledEndAt: root.scheduledEndAt,
                        isAllDay: root.isAllDay,
                        parentTaskID: root.parentTaskID,
                        tagIDs: root.tagIDs,
                        dependencies: root.dependencies,
                        priority: root.priority,
                        type: root.type,
                        energy: root.energy,
                        category: root.category,
                        context: root.context,
                        isEveningTask: root.isEveningTask,
                        alertReminderTime: root.alertReminderTime,
                        estimatedDuration: root.estimatedDuration,
                        repeatPattern: repeatPattern,
                        recurrenceAnchor: root.recurrenceAnchor,
                        createdAt: root.createdAt
                    )

                    group.enter()
                    self.materializeSeriesCountingCreated(
                        rootTask: root,
                        rootRequest: rootRequest,
                        repeatPattern: repeatPattern,
                        daysAhead: daysAhead,
                        isTopUp: true
                    ) { result in
                        switch result {
                        case .success(let count):
                            state.addCreatedCount(count)
                        case .failure(let error):
                            state.recordError(error)
                        }
                        group.leave()
                    }
                }

                group.notify(queue: .main) {
                    if let firstError = state.firstError() {
                        completion(.failure(firstError))
                    } else {
                        completion(.success(state.createdCount()))
                    }
                }
            }
        }
    }

    /// Executes materializeSeries.
    func materializeSeries(
        rootTask: TaskDefinition,
        rootRequest: CreateTaskDefinitionRequest,
        repeatPattern: TaskRepeatPattern,
        daysAhead: Int,
        completion: @escaping @Sendable (Result<Void, Error>) -> Void
    ) {
        self.materializeSeriesCountingCreated(
            rootTask: rootTask,
            rootRequest: rootRequest,
            repeatPattern: repeatPattern,
            daysAhead: daysAhead,
            isTopUp: false
        ) { result in
            completion(result.map { _ in () })
        }
    }

    /// Executes materializeSeriesCountingCreated.
    private func materializeSeriesCountingCreated(
        rootTask: TaskDefinition,
        rootRequest: CreateTaskDefinitionRequest,
        repeatPattern: TaskRepeatPattern,
        daysAhead: Int,
        isTopUp: Bool,
        completion: @escaping @Sendable (Result<Int, Error>) -> Void
    ) {
        guard let recurrenceSeriesID = rootTask.recurrenceSeriesID ?? rootRequest.recurrenceSeriesID else {
            completion(.success(0))
            return
        }
        guard let rootDueDate = rootTask.dueDate else {
            materializePlannedSeries(
                rootTask: rootTask,
                rootRequest: rootRequest,
                recurrenceSeriesID: recurrenceSeriesID,
                repeatPattern: repeatPattern,
                daysAhead: daysAhead,
                isTopUp: isTopUp,
                completion: completion
            )
            return
        }

        repository.fetchAll(query: nil) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let tasks):
                let calendar = Calendar.current
                let horizonEnd = calendar.date(byAdding: .day, value: max(daysAhead, 1), to: Date()) ?? Date()
                let existingDayKeys = Set(tasks.compactMap { task -> Date? in
                    guard task.recurrenceSeriesID == recurrenceSeriesID, let dueDate = task.dueDate else { return nil }
                    return calendar.startOfDay(for: dueDate)
                })

                let candidateDates = Self.seriesDates(
                    startDate: rootDueDate,
                    repeatPattern: repeatPattern,
                    horizonEnd: horizonEnd
                )

                let missingDates = candidateDates.filter { date in
                    existingDayKeys.contains(calendar.startOfDay(for: date)) == false
                }

                let requests: [CreateTaskDefinitionRequest] = missingDates.map { dueDate in
                    let schedule = TaskScheduleNormalizer.normalize(
                        deadlineDate: dueDate,
                        existingScheduledStartAt: rootTask.scheduledStartAt,
                        existingScheduledEndAt: rootTask.scheduledEndAt,
                        estimatedDuration: rootTask.estimatedDuration,
                        preserveExistingDuration: true,
                        allDayIntent: rootTask.isAllDay ? true : nil
                    )
                    return CreateTaskDefinitionRequest(
                        id: UUID(),
                        recurrenceSeriesID: recurrenceSeriesID,
                        title: rootTask.title,
                        details: rootTask.details,
                        projectID: rootTask.projectID,
                        projectName: rootTask.projectName,
                        iconSymbolName: rootTask.iconSymbolName,
                        lifeAreaID: rootTask.lifeAreaID,
                        sectionID: rootTask.sectionID,
                        dueDate: schedule.dueDate,
                        scheduledStartAt: schedule.scheduledStartAt,
                        scheduledEndAt: schedule.scheduledEndAt,
                        isAllDay: schedule.isAllDay,
                        parentTaskID: rootTask.parentTaskID,
                        tagIDs: rootRequest.tagIDs,
                        dependencies: [],
                        priority: rootTask.priority,
                        type: rootTask.type,
                        energy: rootTask.energy,
                        category: rootTask.category,
                        context: rootTask.context,
                        isEveningTask: rootTask.isEveningTask,
                        alertReminderTime: nil,
                        estimatedDuration: rootTask.estimatedDuration,
                        repeatPattern: nil,
                        createdAt: Date()
                    )
                }
                self.createOccurrences(requests, completion: completion)
            }
        }
    }

    /// Executes createTaskWithoutNotifications.
    private func createTaskWithoutNotifications(
        request: CreateTaskDefinitionRequest,
        completion: @escaping @Sendable (Result<Void, Error>) -> Void
    ) {
        repository.create(request: request) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let task):
                self.persistTagLinks(taskID: task.id, tagIDs: request.tagIDs, completion: completion)
            }
        }
    }

    /// Executes persistTagLinks.
    private func persistTagLinks(
        taskID: UUID,
        tagIDs: [UUID],
        completion: @escaping @Sendable (Result<Void, Error>) -> Void
    ) {
        guard let taskTagLinkRepository else {
            completion(.success(()))
            return
        }
        taskTagLinkRepository.replaceTagLinks(taskID: taskID, tagIDs: tagIDs, completion: completion)
    }

    /// Executes seriesDates.
    private static func seriesDates(
        startDate: Date,
        repeatPattern: TaskRepeatPattern,
        horizonEnd: Date
    ) -> [Date] {
        guard horizonEnd > startDate else { return [] }
        switch repeatPattern {
        case .biweekly, .monthly, .custom:
            // `nextOccurrence` alone never skips a week, finds "the 3rd Friday",
            // or stops at a last day.
            return PlannedSeriesDates.dates(repeatPattern, after: startDate, through: horizonEnd, calendar: .current)
        case .daily, .weekdays, .weekly, .yearly:
            break
        }

        var dates: [Date] = []
        var cursor = startDate
        var guardrail = 0
        while cursor < horizonEnd, guardrail < 512 {
            guard let next = repeatPattern.nextOccurrence(after: cursor) else {
                break
            }
            if next > horizonEnd {
                break
            }
            dates.append(next)
            cursor = next
            guardrail += 1
        }
        return dates
    }
}

private extension RecurringTaskMaterializer {
    /// A series with no deadline repeats on its planned day. The copies are
    /// planned too, because a plan must never turn into a deadline.
    func materializePlannedSeries(
        rootTask: TaskDefinition,
        rootRequest: CreateTaskDefinitionRequest,
        recurrenceSeriesID: UUID,
        repeatPattern: TaskRepeatPattern,
        daysAhead: Int,
        isTopUp: Bool,
        completion: @escaping @Sendable (Result<Int, Error>) -> Void
    ) {
        // A completion-anchored task gets its next copy when it is completed.
        guard rootRequest.recurrenceAnchor == .scheduledDate else {
            completion(.success(0))
            return
        }
        let fill: @Sendable (Date, Date?) -> Void = { anchor, lastCopyCreatedAt in
            let dates = PlannedSeriesDates.missing(
                pattern: repeatPattern,
                anchor: anchor,
                lastCopyCreatedAt: lastCopyCreatedAt,
                daysAhead: daysAhead,
                now: Date(),
                calendar: .current
            )
            self.createOccurrences(
                dates.map { Self.plannedOccurrence(on: $0, rootTask: rootTask, rootRequest: rootRequest, seriesID: recurrenceSeriesID) },
                completion: completion
            )
        }
        guard isTopUp else {
            guard let anchor = rootRequest.scheduledStartAt
                ?? rootRequest.plannedDate.map({ Calendar.current.startOfDay(for: $0) }) else {
                completion(.success(0))
                return
            }
            fill(anchor, nil)
            return
        }

        repository.fetchAll(query: nil) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let tasks):
                let members = tasks.filter { $0.recurrenceSeriesID == recurrenceSeriesID }
                let copies = members.filter { $0.id != rootTask.id }
                // Copies without a deadline only come from here, so they also
                // keep a series going after a reinstall resets the epoch.
                let isPlannedSeries = copies.contains { $0.dueDate == nil }
                let isNew = rootTask.createdAt >= self.plannedSeriesEpoch && rootTask.isComplete == false
                guard isPlannedSeries || isNew else {
                    completion(.success(0))
                    return
                }
                let lastCopyCreatedAt = copies.map(\.createdAt).max()
                self.fetchAnchor(rootTask: rootTask, members: members, pattern: repeatPattern) { result in
                    switch result {
                    case .failure(let error):
                        completion(.failure(error))
                    case .success(nil):
                        completion(.success(0))
                    case .success(let anchor?):
                        fill(anchor, lastCopyCreatedAt)
                    }
                }
            }
        }
    }

    /// The day the series counts from, read from its own tasks. Nil when the
    /// rule needs a day and none can be read: no copy beats one on a wrong day.
    func fetchAnchor(
        rootTask: TaskDefinition,
        members: [TaskDefinition],
        pattern: TaskRepeatPattern,
        completion: @escaping @Sendable (Result<Date?, Error>) -> Void
    ) {
        let calendar = Calendar.current
        if rootTask.scheduledStartAt != nil {
            completion(.success(PlannedSeriesDates.anchor(
                pattern: pattern, members: members.compactMap(\.scheduledStartAt), calendar: calendar
            )))
            return
        }
        guard PlannedSeriesDates.countsFromADay(pattern) else {
            // "Every monday" falls on the same days wherever counting starts.
            let first = pattern.firstOccurrence(onOrAfter: rootTask.createdAt, calendar: calendar)
            completion(.success(calendar.startOfDay(for: first)))
            return
        }
        guard let reader = repository as? TaskPlannedDayReading else {
            completion(.success(nil))
            return
        }
        reader.plannedDays(taskIDs: Set(members.map(\.id))) { result in
            completion(result.map { days in
                PlannedSeriesDates.anchor(pattern: pattern, members: Array(days.values), calendar: calendar)
            })
        }
    }

    static func plannedOccurrence(
        on date: Date,
        rootTask: TaskDefinition,
        rootRequest: CreateTaskDefinitionRequest,
        seriesID: UUID
    ) -> CreateTaskDefinitionRequest {
        let start = rootRequest.scheduledStartAt == nil ? nil : date
        let length = rootRequest.scheduledStartAt.flatMap { rootRequest.scheduledEndAt?.timeIntervalSince($0) }
        return CreateTaskDefinitionRequest(
            id: UUID(),
            recurrenceSeriesID: seriesID,
            title: rootTask.title,
            details: rootTask.details,
            projectID: rootTask.projectID,
            projectName: rootTask.projectName,
            iconSymbolName: rootTask.iconSymbolName,
            lifeAreaID: rootTask.lifeAreaID,
            sectionID: rootTask.sectionID,
            plannedDate: date,
            scheduledStartAt: start,
            scheduledEndAt: start.flatMap { start in length.map { start.addingTimeInterval($0) } },
            isAllDay: start == nil,
            parentTaskID: rootTask.parentTaskID,
            tagIDs: rootRequest.tagIDs,
            priority: rootTask.priority,
            type: rootTask.type,
            energy: rootTask.energy,
            category: rootTask.category,
            context: rootTask.context,
            isEveningTask: rootTask.isEveningTask,
            estimatedDuration: rootTask.estimatedDuration,
            createdAt: Date()
        )
    }

    func createOccurrences(
        _ requests: [CreateTaskDefinitionRequest],
        completion: @escaping @Sendable (Result<Int, Error>) -> Void
    ) {
        guard requests.isEmpty == false else {
            completion(.success(0))
            return
        }
        let group = DispatchGroup()
        let state = CreateTaskDefinitionMutationState()
        for request in requests {
            group.enter()
            createTaskWithoutNotifications(request: request) { result in
                switch result {
                case .success:
                    state.addCreatedCount(1)
                case .failure(let error):
                    state.recordError(error)
                }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            if let firstError = state.firstError() {
                completion(.failure(firstError))
            } else {
                completion(.success(state.createdCount()))
            }
        }
    }
}

public final class GetTaskChildrenUseCase: @unchecked Sendable {
    private let repository: TaskDefinitionRepositoryProtocol

    /// Initializes a new instance.
    public init(repository: TaskDefinitionRepositoryProtocol) {
        self.repository = repository
    }

    /// Executes execute.
    public func execute(
        parentTaskID: UUID,
        completion: @escaping @Sendable (Result<[TaskDefinition], Error>) -> Void
    ) {
        repository.fetchChildren(parentTaskID: parentTaskID, completion: completion)
    }
}

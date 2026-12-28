import Foundation
import LifeBoardDomain

public final class AssistantActionPipelineUseCase: @unchecked Sendable {

    private struct TransactionResult: Sendable {
        let undoCommands: [AssistantCommand]
        let traceData: Data?
    }

    private struct TransactionFailure: Error {
        let underlying: Error
        let rollbackVerified: Bool
        let traceData: Data?
    }

    private let supportedSchemaVersion = 3
    private let minimumSupportedSchemaVersion = 1
    private let undoWindowSeconds: TimeInterval = 60 * 30
    private let commandTimeoutSeconds: TimeInterval = 10
    private let runTimeoutSeconds: TimeInterval = 90
    private let repository: AssistantActionRepositoryProtocol
    let taskRepository: TaskDefinitionRepositoryProtocol
    private let commandExecutor: AssistantCommandExecutor

    /// Initializes a new instance.
    public init(
        repository: AssistantActionRepositoryProtocol,
        taskRepository: TaskDefinitionRepositoryProtocol,
        commandExecutor: AssistantCommandExecutor = AssistantCommandExecutor()
    ) {
        self.repository = repository
        self.taskRepository = taskRepository
        self.commandExecutor = commandExecutor
    }

    /// Executes propose.
    public func propose(threadID: String, envelope: AssistantCommandEnvelope, completion: @escaping @Sendable (Result<AssistantActionRunDefinition, Error>) -> Void) {
        guard envelope.schemaVersion >= minimumSupportedSchemaVersion && envelope.schemaVersion <= supportedSchemaVersion else {
            completion(.failure(NSError(
                domain: "AssistantActionPipelineUseCase",
                code: 422,
                userInfo: [NSLocalizedDescriptionKey: String(localized: "Couldn’t read these changes.")]
            )))
            return
        }
        guard envelope.commands.isEmpty == false else {
            completion(.failure(NSError(
                domain: "AssistantActionPipelineUseCase",
                code: 422,
                userInfo: [NSLocalizedDescriptionKey: String(localized: "No changes to apply.")]
            )))
            return
        }
        logWarning(
            event: "assistant_propose_started",
            message: "Assistant proposal received",
            fields: [
                "thread_id": threadID,
                "command_count": String(envelope.commands.count)
            ]
        )
        let payload = try? JSONEncoder().encode(envelope)
        let run = AssistantActionRunDefinition(
            id: UUID(),
            threadID: threadID,
            proposalData: payload,
            status: .pending,
            confirmedAt: nil,
            appliedAt: nil,
            rejectedAt: nil,
            resultSummary: nil,
            createdAt: Date()
        )
        repository.createRun(run, completion: completion)
    }

    /// Executes confirm.
    public func confirm(runID: UUID, completion: @escaping @Sendable (Result<AssistantActionRunDefinition, Error>) -> Void) {
        repository.fetchRun(id: runID) { result in
            switch result {
            case .success(let run):
                guard var run else {
                    completion(.failure(NSError(domain: "AssistantActionPipelineUseCase", code: 404)))
                    return
                }
                switch run.status {
                case .applied, .undone, .rejected, .failed:
                    completion(.failure(NSError(
                        domain: "AssistantActionPipelineUseCase",
                        code: 409,
                        userInfo: [NSLocalizedDescriptionKey: String(localized: "Already handled.")]
                    )))
                    return
                default:
                    break
                }
                run.status = .confirmed
                run.confirmedAt = Date()
                logWarning(
                    event: "assistant_confirmed",
                    message: "Assistant action run confirmed",
                    fields: ["run_id": runID.uuidString]
                )
                self.repository.updateRun(run, completion: completion)
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    /// Executes fetchRun.
    func fetchRun(id: UUID, completion: @escaping @Sendable (Result<AssistantActionRunDefinition?, Error>) -> Void) {
        repository.fetchRun(id: id, completion: completion)
    }

    /// Executes applyConfirmedRun.
    public func applyConfirmedRun(id: UUID, completion: @escaping @Sendable (Result<AssistantActionRunDefinition, Error>) -> Void) {
        let callback = AssistantActionCompletion(completion)
        guard V2FeatureFlags.assistantApplyEnabled else {
            callback.deliver(.failure(NSError(domain: "AssistantActionPipelineUseCase", code: 403, userInfo: [NSLocalizedDescriptionKey: String(localized: "Applying changes is off.")])))
            return
        }
        repository.fetchRun(id: id) { result in
            switch result {
            case .success(let run):
                guard let run else {
                    callback.deliver(.failure(NSError(domain: "AssistantActionPipelineUseCase", code: 404)))
                    return
                }
                guard run.status != .applied else {
                    callback.deliver(.failure(NSError(domain: "AssistantActionPipelineUseCase", code: 409, userInfo: [NSLocalizedDescriptionKey: String(localized: "Already applied.")])))
                    return
                }
                guard run.status == .confirmed else {
                    callback.deliver(.failure(NSError(domain: "AssistantActionPipelineUseCase", code: 409, userInfo: [NSLocalizedDescriptionKey: String(localized: "Confirm before applying.")])))
                    return
                }
                let envelope = (run.proposalData).flatMap { try? JSONDecoder().decode(AssistantCommandEnvelope.self, from: $0) }
                guard let envelope else {
                    callback.deliver(.failure(NSError(domain: "AssistantActionPipelineUseCase", code: 422, userInfo: [NSLocalizedDescriptionKey: String(localized: "Couldn’t read these changes.")])))
                    return
                }
                guard envelope.schemaVersion >= self.minimumSupportedSchemaVersion && envelope.schemaVersion <= self.supportedSchemaVersion else {
                    callback.deliver(.failure(NSError(
                        domain: "AssistantActionPipelineUseCase",
                        code: 422,
                        userInfo: [NSLocalizedDescriptionKey: String(localized: "Couldn’t read these changes.")]
                    )))
                    return
                }
                guard self.isAllowlisted(commands: envelope.commands) else {
                    callback.deliver(.failure(NSError(
                        domain: "AssistantActionPipelineUseCase",
                        code: 422,
                        userInfo: [NSLocalizedDescriptionKey: String(localized: "Some changes aren’t supported.")]
                    )))
                    return
                }
                let originalRun = run

                self.executeTransaction(runID: id, commands: envelope.commands) { execResult in
                    switch execResult {
                    case .success(let transaction):
                        var persistedEnvelope = envelope
                        persistedEnvelope.schemaVersion = self.supportedSchemaVersion
                        guard self.validateUndoPlan(forward: envelope.commands, inverse: transaction.undoCommands) else {
                            callback.deliver(.failure(NSError(
                                domain: "AssistantActionPipelineUseCase",
                                code: 422,
                                userInfo: [NSLocalizedDescriptionKey: String(localized: "Couldn’t prepare undo.")]
                            )))
                            return
                        }
                        var appliedRun = originalRun
                        persistedEnvelope.undoCommands = transaction.undoCommands
                        appliedRun.status = .applied
                        appliedRun.appliedAt = Date()
                        appliedRun.proposalData = try? JSONEncoder().encode(persistedEnvelope)
                        appliedRun.resultSummary = "Applied \(envelope.commands.count) commands transactionally"
                        appliedRun.executionTraceData = transaction.traceData
                        appliedRun.rollbackStatus = .notNeeded
                        appliedRun.rollbackVerifiedAt = nil
                        appliedRun.lastErrorCode = nil
                        logWarning(
                            event: "assistant_apply_completed",
                            message: "Assistant action run applied",
                            fields: [
                                "run_id": id.uuidString,
                                "command_count": String(envelope.commands.count)
                            ]
                        )
                        self.repository.updateRun(appliedRun) { result in
                            callback.deliver(result)
                        }
                    case .failure(let error):
                        let transactionFailure = error as? TransactionFailure
                        var failedRun = originalRun
                        failedRun.status = .failed
                        failedRun.resultSummary = transactionFailure?.underlying.localizedDescription ?? error.localizedDescription
                        failedRun.executionTraceData = transactionFailure?.traceData
                        failedRun.rollbackStatus = (transactionFailure?.rollbackVerified == true) ? .verified : .failed
                        failedRun.rollbackVerifiedAt = Date()
                        failedRun.lastErrorCode = "assistant_apply_failed"
                        logError(
                            event: "assistant_apply_failed",
                            message: "Assistant action run apply failed",
                            fields: [
                                "run_id": id.uuidString,
                                "error": transactionFailure?.underlying.localizedDescription ?? error.localizedDescription
                            ]
                        )
                        self.repository.updateRun(failedRun) { _ in }
                        callback.deliver(.failure(transactionFailure?.underlying ?? error))
                    }
                }
            case .failure(let error):
                callback.deliver(.failure(error))
            }
        }
    }

    /// Executes reject.
    public func reject(runID: UUID, completion: @escaping @Sendable (Result<AssistantActionRunDefinition, Error>) -> Void) {
        repository.fetchRun(id: runID) { result in
            switch result {
            case .success(let run):
                guard var run else {
                    completion(.failure(NSError(domain: "AssistantActionPipelineUseCase", code: 404)))
                    return
                }
                run.status = .rejected
                run.rejectedAt = Date()
                run.resultSummary = "Rejected by user"
                logWarning(
                    event: "assistant_rejected",
                    message: "Assistant action run rejected",
                    fields: ["run_id": runID.uuidString]
                )
                self.repository.updateRun(run, completion: completion)
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    /// Executes undoAppliedRun.
    public func undoAppliedRun(id: UUID, completion: @escaping @Sendable (Result<AssistantActionRunDefinition, Error>) -> Void) {
        let callback = AssistantActionCompletion(completion)
        guard V2FeatureFlags.assistantUndoEnabled else {
            callback.deliver(.failure(NSError(
                domain: "AssistantActionPipelineUseCase",
                code: 403,
                userInfo: [NSLocalizedDescriptionKey: String(localized: "Undo is off.")]
            )))
            return
        }
        repository.fetchRun(id: id) { result in
            switch result {
            case .failure(let error):
                callback.deliver(.failure(error))
            case .success(let run):
                guard let run else {
                    callback.deliver(.failure(NSError(domain: "AssistantActionPipelineUseCase", code: 404)))
                    return
                }
                guard run.status == .applied else {
                    callback.deliver(.failure(NSError(
                        domain: "AssistantActionPipelineUseCase",
                        code: 409,
                        userInfo: [NSLocalizedDescriptionKey: String(localized: "Nothing to undo.")]
                    )))
                    return
                }
                guard let appliedAt = run.appliedAt, Date().timeIntervalSince(appliedAt) <= self.undoWindowSeconds else {
                    callback.deliver(.failure(NSError(
                        domain: "AssistantActionPipelineUseCase",
                        code: 410,
                        userInfo: [NSLocalizedDescriptionKey: String(localized: "Undo expired.")]
                    )))
                    return
                }
                guard
                    let payload = run.proposalData,
                    let envelope = try? JSONDecoder().decode(AssistantCommandEnvelope.self, from: payload),
                    let undoCommands = envelope.undoCommands,
                    undoCommands.isEmpty == false
                else {
                    callback.deliver(.failure(NSError(
                        domain: "AssistantActionPipelineUseCase",
                        code: 422,
                        userInfo: [NSLocalizedDescriptionKey: String(localized: "Couldn’t undo these changes.")]
                    )))
                    return
                }
                let originalRun = run

                self.executeTransaction(runID: id, commands: undoCommands) { undoResult in
                    switch undoResult {
                    case .success:
                        var undoneRun = originalRun
                        undoneRun.status = .undone
                        undoneRun.resultSummary = "Undo applied (\(undoCommands.count) commands)"
                        undoneRun.rollbackStatus = .verified
                        undoneRun.rollbackVerifiedAt = Date()
                        undoneRun.lastErrorCode = nil
                        logWarning(
                            event: "assistant_undo_completed",
                            message: "Assistant action run undo completed",
                            fields: ["run_id": id.uuidString]
                        )
                        self.repository.updateRun(undoneRun) { result in
                            callback.deliver(result)
                        }
                    case .failure(let error):
                        logError(
                            event: "assistant_undo_failed",
                            message: "Assistant action run undo failed",
                            fields: [
                                "run_id": id.uuidString,
                                "error": error.localizedDescription
                            ]
                        )
                        callback.deliver(.failure(error))
                    }
                }
            }
        }
    }

    /// Executes executeTransaction.
    private func executeTransaction(
        runID: UUID,
        commands: [AssistantCommand],
        completion: @escaping @MainActor @Sendable (Result<TransactionResult, Error>) -> Void
    ) {
        _Concurrency.Task {
            let result = await self.executeTransactionResult(runID: runID, commands: commands)
            await MainActor.run {
                completion(result)
            }
        }
    }

    private func executeTransactionResult(
        runID: UUID,
        commands: [AssistantCommand]
    ) async -> Result<TransactionResult, Error> {
        do {
            let result = try await commandExecutor.enqueue {
                try await self.executeTransactionAsync(runID: runID, commands: commands)
            }
            return .success(result)
        } catch {
            return .failure(error)
        }
    }

    /// Executes executeTransactionAsync.
    private func executeTransactionAsync(
        runID: UUID,
        commands: [AssistantCommand]
    ) async throws -> TransactionResult {
        var trace = AssistantExecutionTrace(
            runID: runID,
            commandCount: commands.count,
            startedAt: Date(),
            finishedAt: nil,
            durationMillis: nil,
            status: "running",
            rollbackVerified: nil,
            failureReason: nil,
            createdReferences: []
        )
        let baselineTasks = try await fetchAllTasksAsync()
        let baselineMap = Dictionary(uniqueKeysWithValues: baselineTasks.map { ($0.id, $0) })
        var taskMap = baselineMap
        var inverses: [AssistantCommand] = []
        var touchedTaskIDs = Set<UUID>()

        do {
            for command in commands {
                try _Concurrency.Task.checkCancellation()
                if Date().timeIntervalSince(trace.startedAt) > runTimeoutSeconds {
                    throw runTimedOutError()
                }
                let inverse = try await apply(
                    command: command,
                    taskMap: &taskMap,
                    touchedTaskIDs: &touchedTaskIDs,
                    createdReferences: &trace.createdReferences
                )
                inverses.insert(inverse, at: 0)
            }
            trace.finishedAt = Date()
            trace.durationMillis = Int((trace.finishedAt?.timeIntervalSince(trace.startedAt) ?? 0) * 1_000)
            trace.status = "success"
            return TransactionResult(undoCommands: inverses, traceData: encodeTrace(trace))
        } catch {
            let rollbackVerified = await rollbackAndVerify(
                commands: inverses,
                baselineMap: baselineMap,
                touchedTaskIDs: touchedTaskIDs
            )
            trace.finishedAt = Date()
            trace.durationMillis = Int((trace.finishedAt?.timeIntervalSince(trace.startedAt) ?? 0) * 1_000)
            trace.status = "failed"
            trace.rollbackVerified = rollbackVerified
            trace.failureReason = error.localizedDescription
            throw TransactionFailure(
                underlying: error,
                rollbackVerified: rollbackVerified,
                traceData: encodeTrace(trace)
            )
        }
    }

    /// Executes runTimedOutError.
    private func runTimedOutError() -> NSError {
        NSError(
            domain: "AssistantActionPipelineUseCase",
            code: 408,
            userInfo: [NSLocalizedDescriptionKey: "Assistant run timed out"]
        )
    }

    /// Executes rollbackAndVerify.
    private func rollbackAndVerify(
        commands: [AssistantCommand],
        baselineMap: [UUID: TaskDefinition],
        touchedTaskIDs: Set<UUID>
    ) async -> Bool {
        do {
            let current = try await fetchAllTasksAsync()
            var taskMap = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
            var rollbackTouched = Set<UUID>()
            for command in commands {
                var ignoredReferences: [EvaRecordReference] = []
                _ = try await apply(
                    command: command,
                    taskMap: &taskMap,
                    touchedTaskIDs: &rollbackTouched,
                    createdReferences: &ignoredReferences
                )
            }
            let afterRollback = Dictionary(uniqueKeysWithValues: (try await fetchAllTasksAsync()).map { ($0.id, $0) })
            return touchedTaskIDs.allSatisfy { taskID in
                let baseline = baselineMap[taskID]
                let candidate = afterRollback[taskID]
                switch (baseline, candidate) {
                case (nil, nil):
                    return true
                case let (lhs?, rhs?):
                    return tasksEquivalent(lhs, rhs)
                default:
                    return false
                }
            }
        } catch {
            return false
        }
    }

    /// Executes tasksEquivalent.
    private func tasksEquivalent(_ lhs: TaskDefinition, _ rhs: TaskDefinition) -> Bool {
        AssistantTaskSnapshot(task: lhs) == AssistantTaskSnapshot(task: rhs)
    }

    /// Executes apply.
    private func apply(
        command: AssistantCommand,
        taskMap: inout [UUID: TaskDefinition],
        touchedTaskIDs: inout Set<UUID>,
        createdReferences: inout [EvaRecordReference]
    ) async throws -> AssistantCommand {
        switch command {
        case .createTask(let projectID, let title):
            let task = TaskDefinition(
                projectID: projectID,
                projectName: ProjectConstants.inboxProjectName,
                title: title,
                dueDate: nil
            )
            let createdTask = try await withTimeout(seconds: commandTimeoutSeconds) {
                try await self.createTaskAsync(task)
            }
            taskMap[createdTask.id] = createdTask
            touchedTaskIDs.insert(createdTask.id)
            createdReferences.append(.init(kind: .task, recordID: createdTask.id, title: createdTask.title, occurredAt: createdTask.dateAdded))
            return .deleteTask(taskID: createdTask.id)

        case let .restoreTask(taskID, projectID, title, dueDate, isComplete, dateCompleted):
            let snapshot = AssistantTaskSnapshot(task: TaskDefinition(
                id: taskID,
                projectID: projectID,
                projectName: ProjectConstants.inboxProjectName,
                title: title,
                dueDate: dueDate,
                isComplete: isComplete,
                dateAdded: Date(),
                dateCompleted: dateCompleted
            ))
            return try await apply(
                command: .restoreTaskSnapshot(snapshot: snapshot),
                taskMap: &taskMap,
                touchedTaskIDs: &touchedTaskIDs,
                createdReferences: &createdReferences
            )

        case .restoreTaskSnapshot(let snapshot):
            let task = snapshot.toTaskDefinition()
            if taskMap[task.id] == nil {
                let createdTask = try await withTimeout(seconds: commandTimeoutSeconds) {
                    try await self.createTaskAsync(task)
                }
                taskMap[task.id] = createdTask
                touchedTaskIDs.insert(task.id)
                return .deleteTask(taskID: task.id)
            }

            let previous = taskMap[task.id]
            let updatedTask = try await withTimeout(seconds: commandTimeoutSeconds) {
                try await self.updateTaskAsync(task)
            }
            taskMap[task.id] = updatedTask
            touchedTaskIDs.insert(task.id)
            if let previous {
                return .restoreTaskSnapshot(snapshot: AssistantTaskSnapshot(task: previous))
            }
            return .deleteTask(taskID: task.id)

        case .deleteTask(let taskID):
            let previous = taskMap[taskID]
            guard let previous else {
                throw NSError(
                    domain: "AssistantActionPipelineUseCase",
                    code: 422,
                    userInfo: [NSLocalizedDescriptionKey: "Delete command is not invertible without pre-state for task \(taskID)"]
                )
            }
            try await withTimeout(seconds: commandTimeoutSeconds) {
                try await self.deleteTaskAsync(id: taskID)
            }
            taskMap.removeValue(forKey: taskID)
            touchedTaskIDs.insert(taskID)
            return .restoreTaskSnapshot(snapshot: AssistantTaskSnapshot(task: previous))

        case .updateTask(let taskID, let title, let dueDate):
            guard var task = taskMap[taskID] else {
                throw NSError(domain: "AssistantActionPipelineUseCase", code: 404, userInfo: [NSLocalizedDescriptionKey: "Task not found: \(taskID)"])
            }
            let inverse = AssistantCommand.restoreTaskSnapshot(snapshot: AssistantTaskSnapshot(task: task))
            if let title {
                task.title = title
            }
            if let dueDate {
                if TaskScheduleNormalizer.isDateOnly(dueDate) {
                    task.dueDate = Calendar.current.startOfDay(for: dueDate)
                    task.scheduledStartAt = nil
                    task.scheduledEndAt = nil
                    task.isAllDay = true
                } else {
                    task.dueDate = dueDate
                    task.isAllDay = false
                }
            }
            task.updatedAt = Date()
            let taskForUpdate = task
            let updated = try await withTimeout(seconds: commandTimeoutSeconds) {
                try await self.updateTaskAsync(taskForUpdate, plan: dueDate == nil ? .keep : .move(nil))
            }
            taskMap[taskID] = updated
            touchedTaskIDs.insert(taskID)
            return inverse

        case .setTaskCompletion(let taskID, let isComplete, let dateCompleted):
            guard var task = taskMap[taskID] else {
                throw NSError(domain: "AssistantActionPipelineUseCase", code: 404, userInfo: [NSLocalizedDescriptionKey: "Task not found: \(taskID)"])
            }
            let inverse = AssistantCommand.restoreTaskSnapshot(snapshot: AssistantTaskSnapshot(task: task))
            task.isComplete = isComplete
            task.dateCompleted = dateCompleted
            task.updatedAt = Date()
            let taskForUpdate = task
            let updated = try await withTimeout(seconds: commandTimeoutSeconds) {
                try await self.updateTaskAsync(taskForUpdate)
            }
            taskMap[taskID] = updated
            touchedTaskIDs.insert(taskID)
            return inverse

        case .completeTask(let taskID):
            guard var task = taskMap[taskID] else {
                throw NSError(domain: "AssistantActionPipelineUseCase", code: 404, userInfo: [NSLocalizedDescriptionKey: "Task not found: \(taskID)"])
            }
            let inverse = AssistantCommand.restoreTaskSnapshot(snapshot: AssistantTaskSnapshot(task: task))
            task.isComplete = true
            task.dateCompleted = Date()
            task.updatedAt = Date()
            let taskForUpdate = task
            let updated = try await withTimeout(seconds: commandTimeoutSeconds) {
                try await self.updateTaskAsync(taskForUpdate)
            }
            taskMap[taskID] = updated
            touchedTaskIDs.insert(taskID)
            return inverse

        case .moveTask(let taskID, let targetProjectID):
            guard var task = taskMap[taskID] else {
                throw NSError(domain: "AssistantActionPipelineUseCase", code: 404, userInfo: [NSLocalizedDescriptionKey: "Task not found: \(taskID)"])
            }
            let inverse = AssistantCommand.restoreTaskSnapshot(snapshot: AssistantTaskSnapshot(task: task))
            task.projectID = targetProjectID
            task.updatedAt = Date()
            let taskForUpdate = task
            let updated = try await withTimeout(seconds: commandTimeoutSeconds) {
                try await self.updateTaskAsync(taskForUpdate)
            }
            taskMap[taskID] = updated
            touchedTaskIDs.insert(taskID)
            return inverse

        case .createScheduledTask(
            let projectID,
            let title,
            let scheduledStartAt,
            let scheduledEndAt,
            let estimatedDuration,
            let lifeAreaID,
            let priority,
            let energy,
            let category,
            let context,
            let details,
            let tagIDs
        ):
            guard scheduledEndAt > scheduledStartAt else {
                throw NSError(
                    domain: "AssistantActionPipelineUseCase",
                    code: 422,
                    userInfo: [NSLocalizedDescriptionKey: "Scheduled task end must be after start"]
                )
            }
            let duration = estimatedDuration ?? scheduledEndAt.timeIntervalSince(scheduledStartAt)
            let task = TaskDefinition(
                projectID: projectID,
                projectName: projectID == ProjectConstants.inboxProjectID ? ProjectConstants.inboxProjectName : nil,
                lifeAreaID: lifeAreaID,
                title: title,
                details: details,
                priority: priority ?? .low,
                energy: energy ?? .medium,
                category: category ?? .general,
                context: context ?? .anywhere,
                dueDate: scheduledStartAt,
                scheduledStartAt: scheduledStartAt,
                scheduledEndAt: scheduledEndAt,
                tagIDs: tagIDs,
                estimatedDuration: duration,
                planningBucket: .thisWeek
            )
            let createdTask = try await withTimeout(seconds: commandTimeoutSeconds) {
                try await self.createTaskAsync(task)
            }
            taskMap[createdTask.id] = createdTask
            touchedTaskIDs.insert(createdTask.id)
            createdReferences.append(.init(kind: .task, recordID: createdTask.id, title: createdTask.title, occurredAt: createdTask.dateAdded))
            return .deleteTask(taskID: createdTask.id)

        case .createInboxTask(
            let projectID,
            let title,
            let estimatedDuration,
            let lifeAreaID,
            let priority,
            let category,
            let details,
            let tagIDs
        ):
            let task = TaskDefinition(
                projectID: projectID,
                projectName: projectID == ProjectConstants.inboxProjectID ? ProjectConstants.inboxProjectName : nil,
                lifeAreaID: lifeAreaID,
                title: title,
                details: details,
                priority: priority ?? .low,
                category: category ?? .general,
                dueDate: nil,
                tagIDs: tagIDs,
                estimatedDuration: estimatedDuration,
                planningBucket: .thisWeek
            )
            let createdTask = try await withTimeout(seconds: commandTimeoutSeconds) {
                try await self.createTaskAsync(task)
            }
            taskMap[createdTask.id] = createdTask
            touchedTaskIDs.insert(createdTask.id)
            createdReferences.append(.init(kind: .task, recordID: createdTask.id, title: createdTask.title, occurredAt: createdTask.dateAdded))
            return .deleteTask(taskID: createdTask.id)

        case .updateTaskSchedule(let taskID, let scheduledStartAt, let scheduledEndAt, let estimatedDuration, let dueDate):
            guard var task = taskMap[taskID] else {
                throw NSError(domain: "AssistantActionPipelineUseCase", code: 404, userInfo: [NSLocalizedDescriptionKey: "Task not found: \(taskID)"])
            }
            let effectiveStart = scheduledStartAt ?? task.scheduledStartAt
            let effectiveEnd = scheduledEndAt ?? task.scheduledEndAt
            if let effectiveStart, let effectiveEnd, effectiveEnd <= effectiveStart {
                throw NSError(
                    domain: "AssistantActionPipelineUseCase",
                    code: 422,
                    userInfo: [NSLocalizedDescriptionKey: "Scheduled task end must be after start"]
                )
            }
            let inverse = AssistantCommand.restoreTaskSnapshot(snapshot: AssistantTaskSnapshot(task: task))
            task.scheduledStartAt = effectiveStart
            task.scheduledEndAt = effectiveEnd
            task.estimatedDuration = estimatedDuration ?? effectiveEnd.flatMap { end in
                effectiveStart.map { end.timeIntervalSince($0) }
            } ?? task.estimatedDuration
            task.dueDate = dueDate ?? effectiveStart ?? task.dueDate
            task.isAllDay = false
            task.replanCount = max(0, task.replanCount) + 1
            task.updatedAt = Date()
            let taskForUpdate = task
            let updated = try await withTimeout(seconds: commandTimeoutSeconds) {
                try await self.updateTaskAsync(taskForUpdate)
            }
            taskMap[taskID] = updated
            touchedTaskIDs.insert(taskID)
            return inverse

        case .updateTaskFields(
            let taskID,
            let title,
            let details,
            let priority,
            let energy,
            let category,
            let context,
            let lifeAreaID,
            let tagIDs
        ):
            guard var task = taskMap[taskID] else {
                throw NSError(domain: "AssistantActionPipelineUseCase", code: 404, userInfo: [NSLocalizedDescriptionKey: "Task not found: \(taskID)"])
            }
            let inverse = AssistantCommand.restoreTaskSnapshot(snapshot: AssistantTaskSnapshot(task: task))
            if case .set(let title) = title { task.title = title }
            switch details {
            case .set(let details): task.details = details
            case .clear: task.details = nil
            case .absent: break
            }
            if case .set(let priority) = priority { task.priority = priority }
            if case .set(let energy) = energy { task.energy = energy }
            if case .set(let category) = category { task.category = category }
            if case .set(let context) = context { task.context = context }
            switch lifeAreaID {
            case .set(let lifeAreaID): task.lifeAreaID = lifeAreaID
            case .clear: task.lifeAreaID = nil
            case .absent: break
            }
            switch tagIDs {
            case .set(let tagIDs): task.tagIDs = tagIDs
            case .clear: task.tagIDs = []
            case .absent: break
            }
            task.updatedAt = Date()
            let taskForUpdate = task
            let updated = try await withTimeout(seconds: commandTimeoutSeconds) {
                try await self.updateTaskAsync(taskForUpdate)
            }
            taskMap[taskID] = updated
            touchedTaskIDs.insert(taskID)
            return inverse

        case .deferTask(let taskID, let targetDate, _):
            guard var task = taskMap[taskID] else {
                throw NSError(domain: "AssistantActionPipelineUseCase", code: 404, userInfo: [NSLocalizedDescriptionKey: "Task not found: \(taskID)"])
            }
            let inverse = AssistantCommand.restoreTaskSnapshot(snapshot: AssistantTaskSnapshot(task: task))
            task.dueDate = targetDate
            task.scheduledStartAt = nil
            task.scheduledEndAt = nil
            task.isAllDay = true
            task.deferredCount = max(0, task.deferredCount) + 1
            task.replanCount = max(0, task.replanCount) + 1
            task.updatedAt = Date()
            let taskForUpdate = task
            let updated = try await withTimeout(seconds: commandTimeoutSeconds) {
                try await self.updateTaskAsync(taskForUpdate, plan: .move(targetDate))
            }
            taskMap[taskID] = updated
            touchedTaskIDs.insert(taskID)
            return inverse

        case .dropTaskFromToday(let taskID, let destination, _):
            guard var task = taskMap[taskID] else {
                throw NSError(domain: "AssistantActionPipelineUseCase", code: 404, userInfo: [NSLocalizedDescriptionKey: "Task not found: \(taskID)"])
            }
            let inverse = AssistantCommand.restoreTaskSnapshot(snapshot: AssistantTaskSnapshot(task: task))
            task.dueDate = nil
            task.scheduledStartAt = nil
            task.scheduledEndAt = nil
            task.isAllDay = false
            switch destination {
            case .inbox:
                task.projectID = ProjectConstants.inboxProjectID
                task.projectName = ProjectConstants.inboxProjectName
            case .later:
                task.planningBucket = .later
            case .someday:
                task.planningBucket = .someday
            }
            task.deferredCount = max(0, task.deferredCount) + 1
            task.replanCount = max(0, task.replanCount) + 1
            task.updatedAt = Date()
            let taskForUpdate = task
            let updated = try await withTimeout(seconds: commandTimeoutSeconds) {
                try await self.updateTaskAsync(taskForUpdate, plan: .move(nil))
            }
            taskMap[taskID] = updated
            touchedTaskIDs.insert(taskID)
            return inverse
        }
    }
}

extension AssistantActionPipelineUseCase {
    /// Executes validateUndoPlan.
    private func validateUndoPlan(forward: [AssistantCommand], inverse: [AssistantCommand]) -> Bool {
        guard inverse.isEmpty == false, inverse.count == forward.count else {
            return false
        }
        return isAllowlisted(commands: inverse)
    }

    /// Executes encodeTrace.
    private func encodeTrace(_ trace: AssistantExecutionTrace) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(trace)
    }

    private func withTimeout<T: Sendable>(
        seconds: TimeInterval,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            group.addTask {
                try await _Concurrency.Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw NSError(
                    domain: "AssistantActionPipelineUseCase",
                    code: 408,
                    userInfo: [NSLocalizedDescriptionKey: "Assistant command timed out"]
                )
            }
            let first = try await group.next()
            group.cancelAll()
            guard let first else {
                throw NSError(domain: "AssistantActionPipelineUseCase", code: 500)
            }
            return first
        }
    }

    /// Executes fetchAllTasksAsync.
    private func fetchAllTasksAsync() async throws -> [TaskDefinition] {
        try await withCheckedThrowingContinuation { continuation in
            taskRepository.fetchAll { result in
                continuation.resume(with: result)
            }
        }
    }

    /// Executes createTaskAsync.
    private func createTaskAsync(_ task: TaskDefinition) async throws -> TaskDefinition {
        try await withCheckedThrowingContinuation { continuation in
            taskRepository.create(task) { result in
                continuation.resume(with: result)
            }
        }
    }

    /// Executes updateTaskAsync.
    func updateTaskAsync(_ task: TaskDefinition) async throws -> TaskDefinition {
        try await withCheckedThrowingContinuation { continuation in
            taskRepository.update(task) { result in
                continuation.resume(with: result)
            }
        }
    }

    /// Executes deleteTaskAsync.
    private func deleteTaskAsync(id: UUID) async throws {
        try await withCheckedThrowingContinuation { continuation in
            taskRepository.delete(id: id) { result in
                continuation.resume(with: result)
            }
        }
    }

    /// Executes isAllowlisted.
    private func isAllowlisted(commands: [AssistantCommand]) -> Bool {
        for command in commands {
            switch command {
            case .createTask,
                 .restoreTask,
                 .restoreTaskSnapshot,
                 .deleteTask,
                 .updateTask,
                 .setTaskCompletion,
                 .completeTask,
                 .moveTask,
                 .createScheduledTask,
                 .createInboxTask,
                 .updateTaskSchedule,
                 .updateTaskFields,
                 .deferTask,
                 .dropTaskFromToday:
                continue
            }
        }
        return true
    }

}

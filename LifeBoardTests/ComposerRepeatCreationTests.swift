import XCTest
@testable import LifeBoard

/// A repeat typed in the composer has a planned day and no deadline.
@MainActor
final class ComposerRepeatCreationTests: XCTestCase {
    private let calendar = Calendar.current

    func testTypedRepeatCreatesASeries() throws {
        let repository = RecordingTaskRepository()
        try save("Water plants every day", in: repository)

        let requests = repository.requests.read()
        let root = try XCTUnwrap(requests.first)
        XCTAssertEqual(root.title, "Water plants")
        XCTAssertEqual(root.repeatPattern, .daily)
        XCTAssertEqual(root.plannedDate, calendar.startOfDay(for: Date()))

        let copies = requests.dropFirst()
        XCTAssertGreaterThan(copies.count, 40)
        XCTAssertTrue(copies.allSatisfy { $0.recurrenceSeriesID == root.recurrenceSeriesID && $0.repeatPattern == nil })
        XCTAssertTrue(requests.allSatisfy { $0.dueDate == nil && $0.isAllDay }, "A plan is not a deadline")
        XCTAssertEqual(Set(requests.compactMap(\.plannedDate)).count, requests.count)
    }

    func testTypedWeeklyRepeatLandsOnceAWeek() throws {
        let repository = RecordingTaskRepository()
        try save("Water plants every week", in: repository)
        try assertGaps(in: repository, days: 7)
    }

    func testTypedFortnightlyRepeatSkipsAWeek() throws {
        let repository = RecordingTaskRepository()
        try save("Payroll every 2 weeks", in: repository)
        try assertGaps(in: repository, days: 14)
    }

    /// The top-up goes by what was already filled, not by which days hold a
    /// copy, so a moved copy does not come back on its old day.
    func testTopUpRightAfterCreationAddsNothing() throws {
        let repository = RecordingTaskRepository()
        let useCase = try save("Water plants every day", in: repository)
        let done = expectation(description: "topped up")
        useCase.maintainRecurringSeries { result in
            XCTAssertEqual(try? result.get(), 0)
            done.fulfill()
        }
        wait(for: [done], timeout: 2)
    }

    func testTopUpAddsOnlyTheNewDays() throws {
        let now = Date()
        let dates = PlannedSeriesDates.missing(
            pattern: .daily,
            anchor: calendar.startOfDay(for: try XCTUnwrap(calendar.date(byAdding: .day, value: -10, to: now))),
            lastCopyCreatedAt: try XCTUnwrap(calendar.date(byAdding: .day, value: -3, to: now)),
            daysAhead: 45,
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(dates.count, 3)
    }

    func testOlderTasksAreLeftAlone() throws {
        let epoch = Date()
        let repository = try repositoryHoldingALoneTask(createdAt: epoch.addingTimeInterval(-60))
        XCTAssertEqual(try topUp(repository, epoch: epoch), 0)
    }

    func testNewTasksGetTheirSeries() throws {
        let epoch = Date().addingTimeInterval(-120)
        let repository = try repositoryHoldingALoneTask(createdAt: epoch.addingTimeInterval(60))
        let created = try topUp(repository, epoch: epoch)
        XCTAssertGreaterThan(created, 40)
        XCTAssertLessThanOrEqual(created, 46)
    }

    /// A reinstall writes a later epoch; a series already under way goes on.
    func testASeriesUnderWaySurvivesALaterEpoch() throws {
        let repository = try repositoryHoldingALoneTask(createdAt: try day(-20), copyCreatedAt: try day(-3))
        XCTAssertEqual(try topUp(repository, epoch: Date()), 3)
    }

    func testEpochIsWrittenOnce() throws {
        let name = "planned-series-epoch-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let first = Date(timeIntervalSince1970: 1_900_000_000)
        XCTAssertEqual(PlannedSeriesEpoch.resolve(defaults: defaults, now: first), first)
        XCTAssertEqual(PlannedSeriesEpoch.resolve(defaults: defaults, now: first.addingTimeInterval(500)), first)
    }

    /// Planned 5 days after it was created: later copies count from that day.
    func testFortnightlyTopUpCountsFromTheFirstPlannedDay() throws {
        let rootID = UUID()
        let repository = try repositoryHoldingALoneTask(
            id: rootID, createdAt: try day(-10), pattern: .biweekly(.allDays)
        )
        repository.storedDays.write([rootID: try day(-5)])
        _ = try topUp(repository, epoch: try day(-11))
        let planned = repository.requests.read().dropFirst().compactMap(\.plannedDate).sorted()
        XCTAssertEqual(planned, [try day(9), try day(23), try day(37)])
    }

    func testMovingTheFirstTaskDoesNotShiftTheSeries() throws {
        let members = [try day(1), try day(14), try day(28), try day(42)]
        XCTAssertEqual(
            PlannedSeriesDates.anchor(pattern: .biweekly(.allDays), members: members, calendar: calendar),
            try day(14)
        )
    }

    private func day(_ offset: Int) throws -> Date {
        try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: Date())))
    }

    private func repositoryHoldingALoneTask(
        id: UUID = UUID(),
        createdAt: Date,
        copyCreatedAt: Date? = nil,
        pattern: TaskRepeatPattern = .daily
    ) throws -> RecordingTaskRepository {
        let repository = RecordingTaskRepository()
        let seriesID = UUID()
        repository.create(request: CreateTaskDefinitionRequest(
            id: id, recurrenceSeriesID: seriesID, title: "Water plants", projectID: ProjectConstants.inboxProjectID,
            isAllDay: true, repeatPattern: pattern, createdAt: createdAt
        )) { _ in }
        if let copyCreatedAt {
            repository.create(request: CreateTaskDefinitionRequest(
                recurrenceSeriesID: seriesID, title: "Water plants", projectID: ProjectConstants.inboxProjectID,
                isAllDay: true, createdAt: copyCreatedAt
            )) { _ in }
        }
        return repository
    }

    private func topUp(_ repository: RecordingTaskRepository, epoch: Date) throws -> Int {
        let useCase = CreateTaskDefinitionUseCase(repository: repository, plannedSeriesEpoch: epoch)
        let created = LockedTestState<Int?>(nil)
        let done = expectation(description: "topped up")
        useCase.maintainRecurringSeries { result in
            created.write(try? result.get())
            done.fulfill()
        }
        wait(for: [done], timeout: 2)
        return try XCTUnwrap(created.read())
    }

    private func assertGaps(in repository: RecordingTaskRepository, days: Int) throws {
        let planned = repository.requests.read().compactMap(\.plannedDate).sorted()
        XCTAssertGreaterThan(planned.count, 2)
        for (day, next) in zip(planned, planned.dropFirst()) {
            XCTAssertEqual(calendar.dateComponents([.day], from: day, to: next).day, days)
        }
    }

    @discardableResult
    private func save(_ text: String, in repository: RecordingTaskRepository) throws -> CreateTaskDefinitionUseCase {
        let useCase = CreateTaskDefinitionUseCase(repository: repository)
        let viewModel = AddTaskViewModel(
            manageProjectsUseCase: ManageProjectsUseCase(
                projectRepository: CalendarProjectRepositoryStub(projects: [Project.createInbox()])
            ),
            createTaskDefinitionUseCase: useCase
        )
        viewModel.applyCaptureSeed(TaskCaptureParser.parse(text), rawText: text)
        let saved = expectation(description: "saved")
        viewModel.createTask { result in
            if case .failure(let error) = result { XCTFail("\(error)") }
            saved.fulfill()
        }
        wait(for: [saved], timeout: 2)
        return useCase
    }
}

/// `TaskDefinition` does not carry the planned day, so the requests are kept.
private final class RecordingTaskRepository: TaskDefinitionRepositoryProtocol, TaskPlannedDayReading {
    private let base = InMemoryTaskDefinitionRepositoryStub()
    let requests = LockedTestState<[CreateTaskDefinitionRequest]>([])
    let storedDays = LockedTestState<[UUID: Date]>([:])

    func plannedDays(taskIDs: Set<UUID>, completion: @escaping @Sendable (Result<[UUID: Date], Error>) -> Void) {
        completion(.success(storedDays.read().filter { taskIDs.contains($0.key) }))
    }

    func fetchAll(completion: @escaping @Sendable (Result<[TaskDefinition], Error>) -> Void) {
        base.fetchAll(completion: completion)
    }

    func fetchAll(query: TaskDefinitionQuery?, completion: @escaping @Sendable (Result<[TaskDefinition], Error>) -> Void) {
        base.fetchAll(query: query, completion: completion)
    }

    func fetchTaskDefinition(id: UUID, completion: @escaping @Sendable (Result<TaskDefinition?, Error>) -> Void) {
        base.fetchTaskDefinition(id: id, completion: completion)
    }

    func create(_ task: TaskDefinition, completion: @escaping @Sendable (Result<TaskDefinition, Error>) -> Void) {
        base.create(task, completion: completion)
    }

    func create(request: CreateTaskDefinitionRequest, completion: @escaping @Sendable (Result<TaskDefinition, Error>) -> Void) {
        requests.withValue { $0.append(request) }
        base.create(request: request, completion: completion)
    }

    func update(_ task: TaskDefinition, completion: @escaping @Sendable (Result<TaskDefinition, Error>) -> Void) {
        base.update(task, completion: completion)
    }

    func update(request: UpdateTaskDefinitionRequest, completion: @escaping @Sendable (Result<TaskDefinition, Error>) -> Void) {
        base.update(request: request, completion: completion)
    }

    func fetchChildren(parentTaskID: UUID, completion: @escaping @Sendable (Result<[TaskDefinition], Error>) -> Void) {
        base.fetchChildren(parentTaskID: parentTaskID, completion: completion)
    }

    func delete(id: UUID, completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        base.delete(id: id, completion: completion)
    }
}

import XCTest
@testable import LifeBoard

/// Several tasks from one text, added and taken back together.
@MainActor
final class CaptureSplitterTests: XCTestCase {
    func testSplitsOnlyOnSafeSeparators() {
        let three = ["Buy milk", "Call mom tomorrow", "Pay rent"]
        for text in ["Buy milk\nCall mom tomorrow\n\nPay rent", "- Buy milk\n- Call mom tomorrow\n- Pay rent",
                     "1. Buy milk\n2. Call mom tomorrow\n3. Pay rent", "- [ ] Buy milk\n- [x] Call mom tomorrow\n* Pay rent"] {
            XCTAssertEqual(CaptureSplitter.split(text), CaptureSplit(texts: three, isByLine: true), text)
        }
        for text in ["Buy milk; Call mom tomorrow; Pay rent", "Buy milk and then Call mom tomorrow and then Pay rent",
                     "1. Buy milk 2. Call mom tomorrow 3. Pay rent", "• Buy milk • Call mom tomorrow • Pay rent"] {
            XCTAssertEqual(CaptureSplitter.split(text), CaptureSplit(texts: three, isByLine: false), text)
        }
        for text in ["Buy bread and butter", "Dentist Fri, 3 Aug, 9am", "Buy milk, eggs, bread", "Meet at 10:30", "Fix a;b",
                     "Read \"One; Two and then Three\"", "Order 2. edition", "Buy milk", "", "What is due; what is late?",
                     "Plan my week:\ngym\nwork"] {
            XCTAssertNil(CaptureSplitter.split(text), text)
        }
    }

    func testRowsAreEditedAndRemoved() throws {
        let review = CaptureBatchReview(["Buy milk", "Call mom tomorrow"])
        XCTAssertEqual(review.entries.count, 2)
        XCTAssertNil(review.entries[0].parsed.dueDate)

        review.rows[0].text = "Buy milk tomorrow"
        XCTAssertNotNil(review.entries[0].parsed.dueDate)
        review.rows[0].text = "  "
        XCTAssertEqual(review.entries.map(\.rawText), ["Call mom tomorrow"], "A blank row adds nothing")

        review.remove(review.rows[1])
        XCTAssertTrue(review.entries.isEmpty)
    }

    func testBatchRetriesKeepIdentityWithoutCombiningMatchingTitles() throws {
        let review = CaptureBatchReview(["Review brief", "Review brief"])
        let first = review.entries.map { $0.request(projects: [], tagIDs: [:]).id }
        XCTAssertEqual(Set(first).count, 2)
        review.rows[1].text = "Review brief tomorrow"
        let second = review.entries.map { $0.request(projects: [], tagIDs: [:]) }
        XCTAssertEqual(second.map(\.id), first)
        XCTAssertNil(second[0].plannedDate)
        XCTAssertNotNil(second[1].plannedDate)
        XCTAssertNil(second[1].alertReminderTime)
    }

    func testARowBecomesTheTaskItSays() throws {
        let raw = "Pay rent by tomorrow #home +Nowhere"
        let tag = UUID()
        let request = CaptureBatchEntry(rawText: raw, parsed: TaskCaptureParser.parse(raw))
            .request(projects: [], tagIDs: ["home": tag])
        XCTAssertEqual(request.title, "Pay rent +Nowhere")
        XCTAssertEqual(request.tagIDs, [tag])
        XCTAssertNotNil(request.dueDate)
        XCTAssertNil(request.plannedDate)
    }

    func testReceiptCountsTheBusiestDay() throws {
        let tomorrow = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: Date()))
        let planned = (0..<3).map { _ in request("A", plannedDate: tomorrow) }
        XCTAssertEqual(
            CaptureBatchReceiptText.message(for: planned + [request("B"), request("C", plannedDate: Date())]),
            "Added 5 tasks · 3 tomorrow"
        )
        XCTAssertEqual(CaptureBatchReceiptText.message(for: [request("A"), request("B")]), "Added 2 tasks to Inbox")
    }

    func testBatchUndoDeletesEveryTask() async throws {
        let kept = TaskDefinition(title: "Already here")
        let repository = InMemoryTaskDefinitionRepositoryStub(seed: [kept])
        let useCase = CreateTaskDefinitionUseCase(repository: repository)

        let receipt = try await useCase.executeBatch([
            request("Buy milk"), request("Water plants", plannedDate: Date(), repeats: .daily), request("Pay rent")
        ])
        XCTAssertEqual(receipt.taskIDs.count, 3)
        XCTAssertGreaterThan(repository.byID.count, 40, "The repeat has its copies")

        try await CreateTaskDefinitionUseCase.undoBatch(receipt, using: DeleteTaskDefinitionUseCase(repository: repository))
        XCTAssertEqual(Array(repository.byID.keys), [kept.id])
    }

    func testBatchUndoReopensOnDiskAndRefusesANewerTaskRevision() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let workspace = UUID()
        let a = TaskDefinition(title: "Private brief")
        let b = TaskDefinition(title: "Private follow-up")
        let tasks = InMemoryTaskDefinitionRepositoryStub(seed: [a, b])
        let delete = DeleteTaskDefinitionUseCase(repository: tasks)
        let receipt = TaskBatchCreateReceipt(id: UUID(), taskIDs: [a.id, b.id])
        let remembered = await CaptureBatchUndo.remember(
            receipt, message: "Added 2 tasks", store: DurableReceiptStore(directory: folder),
            tasks: tasks, currentWorkspace: { workspace }
        )
        XCTAssertTrue(remembered)
        let reopened = DurableReceiptStore(directory: folder)
        XCTAssertEqual(reopened.latest(for: .tasks)?.id, receipt.id)
        XCTAssertFalse(try String(contentsOf: reopened.fileURL, encoding: .utf8).contains("Private"))
        tasks.byID[b.id]?.updatedAt = b.updatedAt.addingTimeInterval(1)
        do {
            try await CaptureBatchUndo.undo(receipt.id, store: reopened, tasks: tasks, delete: delete,
                                            currentWorkspace: { workspace })
            XCTFail("A newer version must block the entire batch")
        } catch {
            XCTAssertEqual(tasks.byID.count, 2)
        }
        tasks.byID[b.id] = b
        let child = TaskDefinition(parentTaskID: a.id, title: "New step")
        tasks.byID[child.id] = child
        do {
            try await CaptureBatchUndo.undo(receipt.id, store: reopened, tasks: tasks, delete: delete,
                                            currentWorkspace: { workspace })
            XCTFail("Child rows can change independently of the parent")
        } catch {
            XCTAssertEqual(tasks.byID.count, 3)
        }
        tasks.byID.removeValue(forKey: child.id)
        try await CaptureBatchUndo.undo(receipt.id, store: reopened, tasks: tasks, delete: delete,
                                        currentWorkspace: { workspace })
        XCTAssertTrue(tasks.byID.isEmpty)
        XCTAssertNil(DurableReceiptStore(directory: folder).latest(for: .tasks))
    }

    func testCaptureBatchRollsBackSecondInsertAndRetainsOriginalText() async throws {
        let calendar = Calendar.current
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 10)))
        let friday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 15)))
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 4)))
        let original = ["Call Mum Friday 3pm", "Submit report by Monday"]
        let entries = original.map { text in
            CaptureBatchEntry(rawText: text, parsed: TaskCaptureParser.parse(text, now: now, calendar: calendar))
        }
        let requests = entries.map { $0.request(projects: [], tagIDs: [:], now: now, calendar: calendar) }
        XCTAssertEqual(requests.map(\.scheduledStartAt), [friday, nil])
        XCTAssertEqual(requests.map(\.dueDate), [nil, monday])
        XCTAssertNil(requests[1].plannedDate)
        XCTAssertTrue(requests.allSatisfy { $0.alertReminderTime == nil })
        let failing = RejectingTaskRepository(rejectedTitle: requests[1].title)
        do {
            _ = try await CreateTaskDefinitionUseCase(repository: failing).executeBatch(requests)
            XCTFail("The second insert should fail")
        } catch {
            XCTAssertTrue(failing.base.byID.isEmpty)
            XCTAssertEqual(entries.map(\.rawText), original)
        }
        let tasks = InMemoryTaskDefinitionRepositoryStub()
        let receipt = try await CreateTaskDefinitionUseCase(repository: tasks).executeBatch(requests)
        XCTAssertEqual(receipt.taskIDs, entries.map(\.taskID))
        XCTAssertEqual(tasks.byID.count, 2)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let workspace = UUID()
        let stored = await CaptureBatchUndo.remember(
            receipt, message: "Added 2 tasks", store: DurableReceiptStore(directory: folder),
            tasks: tasks, currentWorkspace: { workspace }
        )
        XCTAssertTrue(stored)
        // Simulate termination between the two single-row deletions.
        tasks.byID.removeValue(forKey: requests[0].id)
        let relaunched = DurableReceiptStore(directory: folder)
        try await CaptureBatchUndo.undo(
            receipt.id, store: relaunched, tasks: tasks, delete: DeleteTaskDefinitionUseCase(repository: tasks),
            currentWorkspace: { workspace }
        )
        XCTAssertTrue(tasks.byID.isEmpty)
        XCTAssertNil(DurableReceiptStore(directory: folder).latest(for: .tasks))
    }

    func testBatchUndoCannotAdoptAnEditBetweenInsertAndReceipt() async throws {
        let tasks = InMemoryTaskDefinitionRepositoryStub()
        let receipt = try await CreateTaskDefinitionUseCase(repository: tasks).executeBatch([request("A"), request("B")])
        let id = try XCTUnwrap(receipt.taskIDs.first)
        let inserted = try XCTUnwrap(tasks.byID[id])
        tasks.byID[id]?.updatedAt = inserted.updatedAt.addingTimeInterval(10)
        let workspace = UUID()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let ledger = DurableReceiptStore(directory: directory)
        let stored = await CaptureBatchUndo.remember(
            receipt, message: "Added 2 tasks", store: ledger, tasks: tasks, currentWorkspace: { workspace }
        )
        XCTAssertFalse(stored)
        XCTAssertNil(ledger.latest(for: .tasks))
        XCTAssertEqual(tasks.byID.count, 2)
    }

    func testAFailedBatchAddsNothing() async {
        let repository = RejectingTaskRepository(rejectedTitle: "Pay rent")
        let useCase = CreateTaskDefinitionUseCase(repository: repository)
        do {
            _ = try await useCase.executeBatch([
                request("Buy milk"), request("Water plants", plannedDate: Date(), repeats: .daily), request("Pay rent")
            ])
            XCTFail("Expected an error")
        } catch {
            XCTAssertTrue(repository.base.byID.isEmpty)
        }
    }

    private func request(
        _ title: String,
        plannedDate: Date? = nil,
        repeats: TaskRepeatPattern? = nil
    ) -> CreateTaskDefinitionRequest {
        CreateTaskDefinitionRequest(
            title: title,
            projectID: ProjectConstants.inboxProjectID,
            plannedDate: plannedDate,
            isAllDay: plannedDate != nil,
            repeatPattern: repeats
        )
    }
}

/// Stores everything except one title.
private final class RejectingTaskRepository: TaskDefinitionRepositoryProtocol {
    private struct Rejected: Error {}

    let base = InMemoryTaskDefinitionRepositoryStub()
    private let rejectedTitle: String

    init(rejectedTitle: String) {
        self.rejectedTitle = rejectedTitle
    }

    func create(request: CreateTaskDefinitionRequest, completion: @escaping @Sendable (Result<TaskDefinition, Error>) -> Void) {
        guard request.title != rejectedTitle else { return completion(.failure(Rejected())) }
        base.create(request: request, completion: completion)
    }

    func create(_ task: TaskDefinition, completion: @escaping @Sendable (Result<TaskDefinition, Error>) -> Void) {
        base.create(task, completion: completion)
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

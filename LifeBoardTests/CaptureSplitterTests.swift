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

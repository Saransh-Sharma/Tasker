import LifeBoardContracts
import XCTest
@testable import LifeBoard

/// Add Task from Siri or Shortcuts saves in place, and its Undo takes back that
/// capture alone.
@MainActor
final class CaptureIntentUndoTests: XCTestCase {
    private let tasks = InMemoryTaskDefinitionRepositoryStub()
    private let queue = IntentCaptureQueueFake()

    private func makeCapture(dataIsOpen: Bool = true) -> IntentCapture {
        IntentCapture(
            store: dataIsOpen ? IntentCapture.Store(
                tasks: tasks,
                projects: CalendarProjectRepositoryStub(projects: [Project.createInbox()]),
                manageTags: ManageTagsUseCase(repository: IntentCaptureTagRepositoryFake()),
                createTask: CreateTaskDefinitionUseCase(repository: tasks),
                deleteTask: DeleteTaskDefinitionUseCase(repository: tasks)
            ) : nil,
            queue: queue.access
        )
    }

    private func planned(_ hour: Int) throws -> Date {
        let calendar = Calendar.current
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: Date()))
        return try XCTUnwrap(calendar.date(bySettingHour: hour, minute: 0, second: 0, of: tomorrow))
    }

    func testUndoRemovesOnlyThatCapture() async throws {
        let capture = makeCapture()
        let first = try await capture.save("Call mom tomorrow 3pm", details: nil)
        let second = try await capture.save("Call mom tomorrow 3pm", details: nil)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertEqual(tasks.byID.count, 2)

        try await capture.undo(second.id)

        guard case .task(let keptID) = first.id else { return XCTFail("Expected a saved task") }
        XCTAssertEqual(Array(tasks.byID.keys), [keptID])
        let isFirstThere = await capture.isStillSaved(first.id)
        let isSecondThere = await capture.isStillSaved(second.id)
        XCTAssertTrue(isFirstThere)
        XCTAssertFalse(isSecondThere)
    }

    func testReceiptNamesWhatWasSaved() async throws {
        let receipt = try await makeCapture().save("Call mom tomorrow 3pm", details: "Ask about Sunday")

        let start = try planned(15)
        XCTAssertEqual(receipt.message, QuickCaptureSavePolicy.receiptMessage(
            title: "Call mom", scheduledStartAt: start, dueDate: start
        ))
        let task = try XCTUnwrap(tasks.byID.values.first)
        XCTAssertEqual(task.title, "Call mom")
        XCTAssertEqual(task.details, "Ask about Sunday")
        XCTAssertEqual(task.scheduledStartAt, start)
        XCTAssertNil(task.dueDate, "A planned time is not a deadline")
        XCTAssertTrue(queue.captures.isEmpty)
    }

    func testUndoTakesARepeatingTaskWithItsCopies() async throws {
        let capture = makeCapture()
        let kept = try await capture.save("Buy milk", details: nil)
        let repeating = try await capture.save("Stretch every day", details: nil)
        XCTAssertGreaterThan(tasks.byID.count, 2)

        try await capture.undo(repeating.id)

        XCTAssertEqual(tasks.byID.values.map(\.title), ["Buy milk"])
        let isKept = await capture.isStillSaved(kept.id)
        XCTAssertTrue(isKept)
    }

    /// A repeat that was asked for and not read is not saved as a single task.
    func testUnreadRepeatWaitsInTheInbox() async throws {
        let text = "Tidy desk every"
        let capture = makeCapture()
        let other = PendingCapture(rawText: "Something else", source: "widget")
        try queue.access.restore([other])

        let receipt = try await capture.save(text, details: "Top drawer")

        XCTAssertTrue(tasks.byID.isEmpty)
        XCTAssertEqual(receipt.message, "Added “\(text)” to Inbox")
        XCTAssertEqual(queue.captures.last?.rawText, text)
        XCTAssertEqual(queue.captures.last?.taskNotes, "Top drawer")

        try await capture.undo(receipt.id)
        XCTAssertEqual(queue.captures, [other])
    }

    func testWordsAreKeptWhenTheDataIsClosed() async throws {
        let receipt = try await makeCapture(dataIsOpen: false).save("Call mom tomorrow 3pm", details: nil)

        guard case .pending(let id) = receipt.id else { return XCTFail("Expected a waiting capture") }
        XCTAssertEqual(queue.captures.map(\.id), [id])
        XCTAssertEqual(queue.captures.first?.rawText, "Call mom tomorrow 3pm")
    }

    func testCaptureIDSurvivesTheSystem() {
        for id in [IntentCaptureID.task(UUID()), .pending(UUID())] {
            XCTAssertEqual(IntentCaptureID(rawValue: id.rawValue), id)
        }
        XCTAssertNil(IntentCaptureID(rawValue: "task"))
        XCTAssertNil(IntentCaptureID(rawValue: "other:\(UUID().uuidString)"))
    }
}

private final class IntentCaptureQueueFake: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [PendingCapture] = []

    var captures: [PendingCapture] { lock.withLock { storage } }

    var access: InboxCaptureQueueAccess {
        InboxCaptureQueueAccess(
            read: { self.captures },
            remove: { ids in self.lock.withLock { self.storage.removeAll { ids.contains($0.id) } } },
            restore: { captures in self.lock.withLock { self.storage.append(contentsOf: captures) } }
        )
    }
}

private final class IntentCaptureTagRepositoryFake: TagRepositoryProtocol {
    func fetchAll(completion: @escaping @Sendable (Result<[TagDefinition], Error>) -> Void) { completion(.success([])) }
    func create(_ tag: TagDefinition, completion: @escaping @Sendable (Result<TagDefinition, Error>) -> Void) { completion(.success(tag)) }
    func delete(id: UUID, completion: @escaping @Sendable (Result<Void, Error>) -> Void) { completion(.success(())) }
}

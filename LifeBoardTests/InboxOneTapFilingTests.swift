import LifeBoardContracts
import XCTest
@testable import LifeBoard

/// One-tap File: a clear capture is filed as its chips read, an unclear one
/// goes to review, and the receipt outlives the screen.
@MainActor
extension InboxCommitCoordinatorTests {
    private func makeInbox(
        _ texts: [String],
        writer: OneTapTaskWriterFake = OneTapTaskWriterFake()
    ) async -> OneTapInbox {
        let inbox = OneTapInbox(texts, writer: writer)
        await inbox.store.load()
        return inbox
    }

    private func day(_ offset: Int) throws -> Date {
        let calendar = Calendar.current
        return try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: Date())))
    }

    func testClearCaptureFilesInOneTapAndUndoReturnsIt() async throws {
        let inbox = await makeInbox(["call mom tomorrow"])
        let original = inbox.queue.captures
        let item = try XCTUnwrap(inbox.store.items.first)

        let outcome = await inbox.store.fileInOneTap(item)

        XCTAssertEqual(outcome, .filed)
        XCTAssertEqual(inbox.store.lastSummary, "Filed · Tomorrow")
        XCTAssertTrue(inbox.queue.captures.isEmpty)
        let requests = await inbox.writer.requests
        XCTAssertEqual(requests.map(\.title), ["call mom"])
        XCTAssertEqual(requests.first?.plannedDate, try day(1))
        XCTAssertNil(requests.first?.dueDate, "A day is the planned day, not a deadline")

        await inbox.store.undoLast()

        XCTAssertEqual(inbox.queue.captures, original)
        let left = await inbox.writer.tasks
        XCTAssertTrue(left.isEmpty)
        XCTAssertNil(inbox.filed.latest())
    }

    func testOneTapKeepsAPlanAndADeadlineApart() async throws {
        let inbox = await makeInbox(["draft report today by tomorrow"])
        let item = try XCTUnwrap(inbox.store.items.first)

        let outcome = await inbox.store.fileInOneTap(item)

        XCTAssertEqual(outcome, .filed)
        let requests = await inbox.writer.requests
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.plannedDate, try day(0))
        XCTAssertNotNil(request.dueDate)
        XCTAssertNotEqual(request.plannedDate, request.dueDate)
    }

    func testUnclearCapturesOpenReview() async throws {
        let unclear = [
            "look into the noise complaint",      // no day
            "tidy desk tomorrow every",           // a repeat that was not read
            "call mom tomorrow\nbuy milk"         // more than one line
        ]
        for text in unclear {
            let inbox = await makeInbox([text])
            let item = try XCTUnwrap(inbox.store.items.first)
            XCTAssertFalse(inbox.store.canFileInOneTap(item), text)
            let outcome = await inbox.store.fileInOneTap(item)
            XCTAssertEqual(outcome, .needsReview, text)
            XCTAssertEqual(inbox.queue.captures.count, 1, text)
        }
    }

    func testPastDaysAndCopiesOpenReview() async throws {
        let inbox = await makeInbox(["call mom tomorrow", "call mom"])
        let copy = try XCTUnwrap(inbox.store.items.first { $0.title == "call mom tomorrow" })
        XCTAssertFalse(inbox.store.canFileInOneTap(copy), "Which copy to keep is a choice")

        let single = await makeInbox(["call mom tomorrow"])
        let item = try XCTUnwrap(single.store.items.first)
        XCTAssertTrue(single.store.canFileInOneTap(item))
        XCTAssertFalse(single.store.canFileInOneTap(item, now: try day(3)), "That day is over")
    }

    func testUnknownProjectOpensReview() async throws {
        let inbox = await makeInbox(["call mom tomorrow +Family"], writer: OneTapTaskWriterFake(projects: ["Work"]))
        let item = try XCTUnwrap(inbox.store.items.first)
        let outcome = await inbox.store.fileInOneTap(item)
        XCTAssertEqual(outcome, .needsReview)

        let known = await makeInbox(["call mom tomorrow +Work"], writer: OneTapTaskWriterFake(projects: ["Work"]))
        let knownItem = try XCTUnwrap(known.store.items.first)
        let knownOutcome = await known.store.fileInOneTap(knownItem)
        XCTAssertEqual(knownOutcome, .filed)
    }

    func testFiledReceiptSurvivesLeavingTheInbox() async throws {
        let inbox = await makeInbox(["call mom tomorrow"])
        let original = inbox.queue.captures
        let item = try XCTUnwrap(inbox.store.items.first)
        _ = await inbox.store.fileInOneTap(item)

        let relaunched = inbox.relaunched()
        relaunched.store.restoreFiledReceipt()
        XCTAssertEqual(relaunched.store.lastSummary, "Filed · Tomorrow")
        await relaunched.store.undoLast()

        XCTAssertEqual(inbox.queue.captures, original)
        let left = await inbox.writer.tasks
        XCTAssertTrue(left.isEmpty)
    }

    func testLateUndoLeavesACompletedTaskAlone() async throws {
        let inbox = await makeInbox(["call mom tomorrow"])
        let item = try XCTUnwrap(inbox.store.items.first)
        _ = await inbox.store.fileInOneTap(item)
        await inbox.writer.completeAll()

        let relaunched = inbox.relaunched()
        relaunched.store.restoreFiledReceipt()
        await relaunched.store.undoLast()

        let left = await inbox.writer.tasks
        XCTAssertEqual(left.count, 1)
        XCTAssertTrue(inbox.queue.captures.isEmpty)
        XCTAssertEqual(relaunched.store.mutationError, "Changed since")
        XCTAssertNil(relaunched.filed.latest())
    }

    func testDismissedReceiptTakesTheKeptWordsWithIt() async throws {
        let inbox = await makeInbox(["call mom tomorrow"])
        let item = try XCTUnwrap(inbox.store.items.first)
        _ = await inbox.store.fileInOneTap(item)
        XCTAssertTrue(FileManager.default.fileExists(atPath: inbox.filed.shelf.path))
        let onDisk = try String(contentsOf: inbox.filed.receipts.fileURL, encoding: .utf8)
        XCTAssertFalse(onDisk.contains("call mom"), "A receipt never holds what a person wrote")

        inbox.store.dismissReceipt()

        XCTAssertFalse(FileManager.default.fileExists(atPath: inbox.filed.shelf.path))
        XCTAssertNil(inbox.filed.latest())
    }

    func testPurgeRemovesAnExpiredFiling() async throws {
        let inbox = await makeInbox(["call mom tomorrow"])
        let item = try XCTUnwrap(inbox.store.items.first)
        _ = await inbox.store.fileInOneTap(item)
        let shelf = inbox.filed.shelf

        InboxFiledReceipts.purgeExpired(shelf: shelf, now: Date())
        XCTAssertTrue(FileManager.default.fileExists(atPath: shelf.path), "Undo is still on offer")

        InboxFiledReceipts.purgeExpired(shelf: shelf, now: Date().addingTimeInterval(DurableReceipt.defaultLifetime + 5))
        XCTAssertFalse(FileManager.default.fileExists(atPath: shelf.path))
        XCTAssertNil(inbox.filed.latest())
    }

    /// Notes are the only place a shared link is kept, so a merge keeps both.
    func testMergedCapturesKeepBothNotes() async throws {
        let first = PendingCapture(rawText: "Desk guide", source: "share-extension", notes: "https://a.example")
        let second = PendingCapture(rawText: "Desk guide", source: "share-extension", notes: "https://b.example")
        let queue = OneTapQueueFake([first, second])
        let writer = OneTapTaskWriterFake()
        _ = try await InboxCommitCoordinator(writer: writer, queue: queue.access).merge(
            InboxCaptureCommitRequest(captureID: first.id, title: "Desk guide", details: first.taskNotes),
            with: .pendingCapture(second.id)
        )
        let requests = await writer.requests
        XCTAssertEqual(requests.first?.details, "https://a.example\nhttps://b.example")
    }
}

@MainActor
private final class OneTapInbox {
    let queue: OneTapQueueFake
    let writer: OneTapTaskWriterFake
    let filed: InboxFiledReceipts
    let store: InboxStore
    private let directory: URL
    private let ownsDirectory: Bool

    convenience init(_ texts: [String], writer: OneTapTaskWriterFake) {
        self.init(
            queue: OneTapQueueFake(texts.map { PendingCapture(rawText: $0, createdAt: Date(), source: "widget") }),
            writer: writer,
            directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true),
            ownsDirectory: true
        )
    }

    private init(queue: OneTapQueueFake, writer: OneTapTaskWriterFake, directory: URL, ownsDirectory: Bool) {
        self.queue = queue
        self.writer = writer
        self.directory = directory
        self.ownsDirectory = ownsDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let filed = InboxFiledReceipts(
            receipts: DurableReceiptStore(directory: directory),
            shelf: directory.appendingPathComponent("FiledCaptures.json")
        )
        self.filed = filed
        let planning = OneTapPlanningFake()
        store = InboxStore(
            reader: InboxReader(openTasks: { [] }, pendingCaptures: { queue.captures }),
            planningRepository: planning,
            mutationRepository: planning,
            commitCoordinator: InboxCommitCoordinator(writer: writer, queue: queue.access),
            captureQueue: queue.access
        )
        store.filedReceipts = filed
    }

    deinit {
        if ownsDirectory { try? FileManager.default.removeItem(at: directory) }
    }

    /// The same files and tasks under a new screen.
    func relaunched() -> OneTapInbox {
        OneTapInbox(queue: queue, writer: writer, directory: directory, ownsDirectory: false)
    }
}

private final class OneTapQueueFake: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [PendingCapture]

    init(_ captures: [PendingCapture]) { storage = captures }

    var captures: [PendingCapture] { lock.withLock { storage } }

    var access: InboxCaptureQueueAccess {
        InboxCaptureQueueAccess(
            read: { self.captures },
            remove: { ids in self.lock.withLock { self.storage.removeAll { ids.contains($0.id) } } },
            restore: { captures in self.lock.withLock { self.storage.append(contentsOf: captures) } }
        )
    }
}

private actor OneTapTaskWriterFake: InboxTaskWriting {
    private(set) var tasks: [UUID: TaskDefinition] = [:]
    private(set) var requests: [InboxCaptureCommitRequest] = []
    private let projects: Set<String>

    init(projects: Set<String> = []) { self.projects = projects }

    func createTask(_ request: InboxCaptureCommitRequest) async throws -> UUID {
        requests.append(request)
        let task = TaskDefinition(title: request.title)
        tasks[task.id] = task
        return task.id
    }

    func completeAll() {
        for id in tasks.keys { tasks[id]?.isComplete = true }
    }

    func deleteTask(id: UUID) async throws { tasks[id] = nil }
    func moveTask(id: UUID, toProject projectID: UUID?) async throws {}
    func task(id: UUID) async throws -> TaskDefinition? { tasks[id] }
    func knowsProject(named name: String) async throws -> Bool { projects.contains(name) }
}

private struct OneTapPlanningFake: PlanningRepository, PlanningMutationRepository {
    private struct Unsupported: Error {}

    func fetchTaskMetadata(taskIDs: Set<UUID>?) async throws -> [PlanningTaskMetadata] { [] }
    func saveTaskMetadata(_ value: PlanningTaskMetadata) async throws {}
    func saveTaskMetadata(_ values: [PlanningTaskMetadata]) async throws {}
    func prepare(_ mutation: PlanMutation, source: String, summary: String) async throws -> PlanMutationReceipt {
        throw Unsupported()
    }
    func apply(receiptID: UUID) async throws {}
    func undo(receiptID: UUID) async throws {}
    func hasAppliedReceipt(source: String) async throws -> Bool { false }
    func fetchMutationReceipts(since: Date?) async throws -> [PlanningReceiptRecord] { [] }
}

import XCTest
@testable import LifeBoard
import LifeBoardContracts

/// Editing a capture files that capture, and filing means a planned day.
@MainActor
final class InboxEditCommitTests: XCTestCase {
    private func capture(_ text: String) -> PendingCapture {
        PendingCapture(rawText: text, createdAt: Date(), source: "widget")
    }

    private func makeStore(_ queue: InboxEditQueueFake, _ tasks: InboxEditTaskWriterFake) -> InboxStore {
        InboxStore(
            reader: InboxReader(openTasks: { [] }, pendingCaptures: { queue.captures }),
            planningRepository: InboxEditPlanningFake(),
            mutationRepository: InboxEditPlanningFake(),
            commitCoordinator: InboxCommitCoordinator(writer: tasks, queue: queue.access),
            captureQueue: queue.access
        )
    }

    private var tomorrow: Date {
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())) ?? Date()
    }

    func testEditConsumesTheCapture() async throws {
        let queue = InboxEditQueueFake([capture("call mom tomorrow")])
        let tasks = InboxEditTaskWriterFake()
        let store = makeStore(queue, tasks)
        await store.load()
        let item = try XCTUnwrap(store.items.first)

        // The editor saves its own task, then names it to the Inbox.
        let taskID = await tasks.saveFromEditor()
        let summary = InboxFilingReceipt.message(planned: tomorrow, due: nil)
        let consumed = await store.consumeCapture(item, intoTask: taskID, summary: summary)

        XCTAssertTrue(consumed)
        XCTAssertTrue(queue.captures.isEmpty)
        XCTAssertTrue(store.items.isEmpty)
        let saved = await tasks.taskIDs
        XCTAssertEqual(saved, [taskID], "One task, not a second copy")
        XCTAssertEqual(store.lastSummary, "Filed · Tomorrow")

        // "Add another" in the same sheet: the capture is already spent.
        let again = await store.consumeCapture(item, intoTask: UUID(), summary: "Filed")
        XCTAssertFalse(again)
        XCTAssertEqual(store.lastSummary, "Filed · Tomorrow")
    }

    func testUndoRestoresTheCapture() async throws {
        let original = capture("call mom tomorrow")
        let queue = InboxEditQueueFake([original])
        let tasks = InboxEditTaskWriterFake()
        let store = makeStore(queue, tasks)
        await store.load()
        let item = try XCTUnwrap(store.items.first)
        let taskID = await tasks.saveFromEditor()
        await store.consumeCapture(item, intoTask: taskID, summary: "Filed · Tomorrow")

        await store.undoLast()

        XCTAssertEqual(queue.captures, [original])
        let saved = await tasks.taskIDs
        XCTAssertTrue(saved.isEmpty)
        XCTAssertNil(store.lastSummary)
    }

    func testFiledDayIsPlannedNotDue() async throws {
        let queue = InboxEditQueueFake([capture("call mom tomorrow")])
        let tasks = InboxEditTaskWriterFake()
        let store = makeStore(queue, tasks)
        await store.load()
        let item = try XCTUnwrap(store.items.first)
        let draft = try XCTUnwrap(store.reviewDraft(for: item))

        let filed = await store.fileCapture(item, draft: draft)

        XCTAssertTrue(filed)
        XCTAssertEqual(store.lastSummary, "Filed · Tomorrow")
        let requests = await tasks.requests
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.plannedDate, tomorrow)
        XCTAssertNil(request.dueDate)

        let stored = CoreDataInboxTaskWriter.createRequest(for: request, projectID: UUID(), tagIDs: [], context: nil)
        XCTAssertEqual(stored.plannedDate, tomorrow)
        XCTAssertNil(stored.dueDate)
        XCTAssertNil(stored.scheduledStartAt)
        XCTAssertTrue(stored.isAllDay)
    }

    func testFiledTimeBecomesTheScheduledStart() throws {
        let threePM = try XCTUnwrap(Calendar.current.date(bySettingHour: 15, minute: 0, second: 0, of: tomorrow))
        let request = InboxCaptureCommitRequest(
            captureID: UUID(), title: "Email the studio", plannedDate: threePM, estimatedDuration: 45 * 60
        )
        let stored = CoreDataInboxTaskWriter.createRequest(for: request, projectID: UUID(), tagIDs: [], context: nil)
        XCTAssertEqual(stored.scheduledStartAt, threePM)
        XCTAssertEqual(stored.scheduledEndAt, threePM.addingTimeInterval(45 * 60))
        XCTAssertFalse(stored.isAllDay)
        XCTAssertNil(stored.dueDate)
    }

    func testOnlyByAndDueMakeADeadline() {
        for text in ["pay rent by friday", "pay rent by tomorrow", "pay rent due friday", "pay rent due by friday"] {
            let draft = InboxCaptureReviewDraft(
                captureID: UUID(), parsed: TaskCaptureParser.parse(text), fallbackTitle: text
            )
            XCTAssertNotNil(draft.dueDate, text)
            XCTAssertNil(draft.plannedDate, text)
            XCTAssertEqual(draft.title, "pay rent", text)
        }
        for text in ["pay rent friday", "pay rent on friday", "stand by the door tomorrow"] {
            let draft = InboxCaptureReviewDraft(
                captureID: UUID(), parsed: TaskCaptureParser.parse(text), fallbackTitle: text
            )
            XCTAssertNil(draft.dueDate, text)
            XCTAssertNotNil(draft.plannedDate, text)
        }
    }

    func testMergeKeepsADeadlineBesideAPlan() throws {
        let deadline = Date(timeIntervalSince1970: 1_800_000_000)
        let planned = deadline.addingTimeInterval(-2 * 24 * 60 * 60)
        let reviewed = InboxCaptureReviewDraft(captureID: UUID(), title: "Report", plannedDate: planned)
        let destination = InboxMergeDestinationSnapshot(title: "Report", dueDate: deadline, isAllDay: true)
        let resolution = DuplicateMergeResolution(finalTitle: "Report")

        XCTAssertTrue(resolution.conflicts(reviewed: reviewed, destination: destination).isEmpty)
        let request = try XCTUnwrap(resolution.commitRequest(reviewed: reviewed, destination: destination))
        XCTAssertEqual(request.plannedDate, planned)
        XCTAssertEqual(request.dueDate, deadline)
        XCTAssertFalse(request.isAllDay)
    }
}

private final class InboxEditQueueFake: @unchecked Sendable {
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

private actor InboxEditTaskWriterFake: InboxTaskWriting {
    private(set) var taskIDs: Set<UUID> = []
    private(set) var requests: [InboxCaptureCommitRequest] = []

    func saveFromEditor() -> UUID {
        let id = UUID()
        taskIDs.insert(id)
        return id
    }

    func createTask(_ request: InboxCaptureCommitRequest) async throws -> UUID {
        requests.append(request)
        return saveFromEditor()
    }

    func deleteTask(id: UUID) async throws { taskIDs.remove(id) }
    func moveTask(id: UUID, toProject projectID: UUID?) async throws {}
}

private struct InboxEditPlanningFake: PlanningRepository, PlanningMutationRepository {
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

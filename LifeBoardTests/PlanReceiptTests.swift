import XCTest
@testable import LifeBoard

/// A receipt's words and its Undo always belong to the same change.
@MainActor
final class PlanReceiptTests: XCTestCase {
    private let start = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: Date()) ?? Date()

    private func block(_ title: String = "Draft brief") -> InternalTimeBlock {
        InternalTimeBlock(title: title, startAt: start, endAt: start.addingTimeInterval(60 * 60))
    }

    private func makeStore(_ repository: PlanReceiptRepositoryFake) -> PlanStore {
        PlanStore(
            planningRepository: repository,
            blockRepository: repository,
            calendarRepository: repository
        )
    }

    func testUnnamedChangeReplacesEarlierReceipt() async throws {
        let original = block()
        let store = makeStore(PlanReceiptRepositoryFake(blocks: [original]))
        await store.moveBlock(original, minutesDelta: 30)
        let named = try XCTUnwrap(store.receipt)
        XCTAssertEqual(named.id, store.lastMutationReceiptID)

        // No receipt words: the earlier words must not stay above this change.
        await store.createBlock(title: "Focus", start: start.addingTimeInterval(4 * 60 * 60), duration: 60 * 60)

        XCTAssertNil(store.receipt)
        XCTAssertNotNil(store.lastMutationReceiptID)
        XCTAssertNotEqual(store.lastMutationReceiptID, named.id)
    }

    func testUndoReversesTheChangeItNames() async throws {
        let moved = block("Draft brief")
        let removed = block("Lunch")
        let repository = PlanReceiptRepositoryFake(blocks: [moved, removed])
        let store = makeStore(repository)
        await store.moveBlock(moved, minutesDelta: 30)
        await store.deleteBlock(removed)

        let receipt = try XCTUnwrap(store.receipt)
        XCTAssertEqual(receipt.message, "Block removed")
        XCTAssertEqual(receipt.detail, "Lunch")
        let didUndo = await store.undo(receipt)
        XCTAssertTrue(didUndo)

        let undone = await repository.undone
        XCTAssertEqual(undone, [receipt.id])
        let blocks = await repository.blocks
        XCTAssertNotNil(blocks[removed.id])
        XCTAssertEqual(blocks[moved.id]?.startAt, start.addingTimeInterval(30 * 60), "The other change stays")
        XCTAssertNil(store.receipt)
    }

    /// The open-time sheet closes on this answer, and shows the failure itself.
    func testOpenTimeSheetIsToldWhetherTheBlockWasSaved() async {
        let store = makeStore(PlanReceiptRepositoryFake(blocks: []))
        let saved = await store.addBlockInOpenTime("Write spec", start: start, duration: 45 * 60, taskID: nil)
        XCTAssertTrue(saved)
        XCTAssertEqual(store.receipt?.detail, "Write spec")

        let refusing = PlanReceiptRepositoryFake(blocks: [], refusesSaves: true)
        let other = makeStore(refusing)
        let refused = await other.addBlockInOpenTime("Write spec", start: start, duration: 45 * 60, taskID: nil)
        XCTAssertFalse(refused)
        XCTAssertNil(other.receipt)
        XCTAssertNil(other.errorMessage, "No alert behind the sheet")
        let blocks = await refusing.blocks
        XCTAssertTrue(blocks.isEmpty)
    }

    func testStaleReceiptDoesNothing() async throws {
        let original = block()
        let repository = PlanReceiptRepositoryFake(blocks: [original])
        let store = makeStore(repository)
        await store.moveBlock(original, minutesDelta: 30)
        let stale = try XCTUnwrap(store.receipt)
        await store.deleteBlock(original)
        let latest = try XCTUnwrap(store.receipt)

        let didUndo = await store.undo(stale)

        XCTAssertFalse(didUndo)
        let undone = await repository.undone
        XCTAssertTrue(undone.isEmpty)
        let blocks = await repository.blocks
        XCTAssertNil(blocks[original.id])
        XCTAssertEqual(store.receipt, latest, "The latest change keeps its own receipt")
    }

    func testTaskUpdatesAreNamed() {
        let before = PlanningTaskMetadata(taskID: UUID())
        var after = before
        after.planningDay = PlanningDay(date: Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date())
        XCTAssertEqual(PlanReceipt.Copy.taskUpdate("Call mom", before: before, after: after)?.message, "Moved to Tomorrow")
        XCTAssertEqual(PlanReceipt.Copy.taskUpdate("Call mom", before: after, after: before)?.message, "Task unscheduled")
        XCTAssertNil(PlanReceipt.Copy.taskUpdate("Call mom", before: before, after: before))
    }

    func testBulkUpdatesCountTheTasks() {
        func message(_ count: Int, _ disposition: UnscheduledDisposition) -> String? {
            PlanReceipt.Copy.bulkUpdate(
                count, movesDay: false, day: nil, context: nil, availability: nil, disposition: disposition
            )?.message
        }
        XCTAssertEqual(message(3, .someday), "3 tasks moved to Someday")
        XCTAssertEqual(message(1, .archived), "1 task archived")
    }
}

private actor PlanReceiptRepositoryFake: PlanningRepository, PlanningProjectionRepository,
    PlanningMutationRepository, FocusExecutionCoordinator, InternalTimeBlockRepository,
    PlanningCalendarContextRepository {
    private struct Unsupported: Error {}

    private(set) var blocks: [UUID: InternalTimeBlock]
    private(set) var undone: [UUID] = []
    private var mutations: [UUID: PlanMutation] = [:]

    private let refusesSaves: Bool

    init(blocks: [InternalTimeBlock], refusesSaves: Bool = false) {
        self.refusesSaves = refusesSaves
        self.blocks = Dictionary(uniqueKeysWithValues: blocks.map { ($0.id, $0) })
    }

    // MARK: Mutations

    func prepare(_ mutation: PlanMutation, source: String, summary: String) async throws -> PlanMutationReceipt {
        let receipt = PlanMutationReceipt(
            id: UUID(), source: source, summary: summary,
            forwardData: Data(), undoData: Data(), createdAt: Date()
        )
        mutations[receipt.id] = mutation
        return receipt
    }

    func apply(receiptID: UUID) async throws {
        guard refusesSaves == false, let mutation = mutations[receiptID] else { throw Unsupported() }
        switch mutation {
        case let .saveTimeBlock(_, after): blocks[after.id] = after
        case let .deleteTimeBlock(block): blocks[block.id] = nil
        default: break
        }
    }

    func undo(receiptID: UUID) async throws {
        guard let mutation = mutations[receiptID] else { throw Unsupported() }
        undone.append(receiptID)
        switch mutation {
        case let .saveTimeBlock(before, after): blocks[after.id] = before
        case let .deleteTimeBlock(block): blocks[block.id] = block
        default: break
        }
    }

    func hasAppliedReceipt(source: String) async throws -> Bool { false }
    func fetchMutationReceipts(since: Date?) async throws -> [PlanningReceiptRecord] { [] }

    // MARK: Reads

    func fetchTaskMetadata(taskIDs: Set<UUID>?) async throws -> [PlanningTaskMetadata] { [] }
    func saveTaskMetadata(_ value: PlanningTaskMetadata) async throws {}
    func saveTaskMetadata(_ values: [PlanningTaskMetadata]) async throws {}
    func fetchOpenPlanningTasks() async throws -> [PlanningTaskSummary] { [] }
    func fetchPlanningProjects() async throws -> [PlanningProjectSummary] { [] }

    func fetchTimeBlocks(from: Date, to: Date) async throws -> [InternalTimeBlock] { Array(blocks.values) }
    func saveTimeBlock(_ value: InternalTimeBlock) async throws { blocks[value.id] = value }
    func deleteTimeBlock(id: UUID) async throws { blocks[id] = nil }
    func fetchWorkingHoursProfiles() async throws -> [WorkingHoursProfile] { [] }
    func saveWorkingHoursProfile(_ value: WorkingHoursProfile) async throws {}

    func authorization() async -> PlanningCalendarAuthorization { .notDetermined }
    func requestAccess() async -> PlanningCalendarAuthorization { .notDetermined }
    func fetchCommitments(from: Date, to: Date) async throws -> PlanningCalendarContext {
        PlanningCalendarContext(authorization: .notDetermined)
    }

    // MARK: Focus

    func activeSession() async throws -> FocusSessionV2? { nil }
    func session(id: UUID) async throws -> FocusSessionV2? { nil }
    func sessions(since: Date?) async throws -> [FocusSessionV2] { [] }
    func commandReceipts(since: Date?) async throws -> [FocusCommandReceipt] { [] }
    func start(taskID: UUID?, timeBlockID: UUID?, targetDuration: TimeInterval, at: Date) async throws -> FocusSessionV2 {
        throw Unsupported()
    }
    func handle(_ command: FocusSessionCommand) async throws -> FocusSessionV2 { throw Unsupported() }
    func updateReflection(sessionID: UUID, energyAfter: Int?, reflection: String?) async throws -> FocusSessionV2 {
        throw Unsupported()
    }
}

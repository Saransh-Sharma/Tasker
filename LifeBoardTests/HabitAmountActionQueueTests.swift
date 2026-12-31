import LifeBoardContracts
import XCTest
@testable import LifeBoard

@MainActor
final class HabitAmountActionQueueTests: XCTestCase {
    private let habit = UUID()

    func testEveryTapIsKeptInOrder() throws {
        let url = try temporaryFile()
        for delta in 1...3 { HabitAmountActionQueue.append(tap(delta: Double(delta)), at: url) }

        XCTAssertEqual(HabitAmountActionQueue.read(from: url).map(\.delta), [1, 2, 3])
    }

    func testTapStillCountsHoursLaterOnTheDayItWasMade() async throws {
        let lateLastNight = Date().addingTimeInterval(-10 * 60 * 60)
        let (queue, days) = try await drain([tap(at: lateLastNight)])

        XCTAssertEqual(days, [lateLastNight])
        XCTAssertTrue(queue.isEmpty)
    }

    func testReplayedTapIsAppliedOnce() async throws {
        let command = tap()
        let defaults = try testDefaults()
        for expected in [1, 0] {
            var queue = [command]
            let count = await HabitAmountActionDrain(
                read: { queue }, remove: { ids in queue.removeAll { ids.contains($0.commandID) } },
                defaults: defaults, apply: { _ in .applied }
            ).run()
            XCTAssertEqual(count, expected)
            XCTAssertTrue(queue.isEmpty)
        }
    }

    func testFailedTapWaitsAndDoesNotBlockTheOthers() async throws {
        let failing = tap(delta: 1), fine = tap(delta: 2)
        let (queue, _) = try await drain([failing, fine]) { $0.delta == 1 ? .retryLater : .applied }
        XCTAssertEqual(queue, [failing])
    }

    func testUndoWaitsForItsFailedTapButUnrelatedWorkStillSaves() async throws {
        let original = tap()
        let inverse = HabitWidgetUndo(tap: original).inverse(at: Date())
        let other = HabitAmountActionCommand(habitID: UUID(), kind: .complete)
        var queue = [original, inverse, other]
        var attempts: [UUID] = []
        let drain = HabitAmountActionDrain(
            read: { queue }, remove: { ids in queue.removeAll { ids.contains($0.commandID) } },
            defaults: try testDefaults()
        ) { command in
            attempts.append(command.commandID)
            return attempts.count == 1 ? .retryLater : .applied
        }

        let first = await drain.run()
        XCTAssertEqual(first, 1)
        XCTAssertEqual(attempts, [original.commandID, other.commandID])
        XCTAssertEqual(queue, [original, inverse])

        let second = await drain.run()
        XCTAssertEqual(second, 2)
        XCTAssertEqual(Array(attempts.suffix(2)), [original.commandID, inverse.commandID])
        XCTAssertTrue(queue.isEmpty)
    }

    func testAnOldWidgetCannotUndoTheNewerTap() throws {
        let url = try temporaryFile()
        let undoURL = url.deletingLastPathComponent().appendingPathComponent("undo.json")
        let now = Date()
        let first = tap(at: now.addingTimeInterval(-10))
        let latest = tap(at: now.addingTimeInterval(-5))
        HabitAmountActionQueue.tap(first, queueURL: url, undoURL: undoURL)
        HabitAmountActionQueue.tap(latest, queueURL: url, undoURL: undoURL)

        // Both the older button and legacy entries without an ID are stale.
        HabitAmountActionQueue.undoLastTap(now: now, matching: first.commandID, queueURL: url, undoURL: undoURL)
        HabitAmountActionQueue.undoLastTap(now: now, matching: nil, queueURL: url, undoURL: undoURL)
        XCTAssertEqual(HabitAmountActionQueue.read(from: url), [first, latest])
        XCTAssertEqual(HabitWidgetUndo.load(from: undoURL)?.tap, latest)

        for _ in 0..<2 {
            HabitAmountActionQueue.undoLastTap(now: now, matching: latest.commandID, queueURL: url, undoURL: undoURL)
        }
        let queue = HabitAmountActionQueue.read(from: url)
        XCTAssertEqual(queue.count, 3)
        XCTAssertEqual(queue.last?.undoes, latest.commandID)
        XCTAssertNil(HabitWidgetUndo.load(from: undoURL))
    }

    func testUnreadableQueueAndPendingUndoSurviveEveryMutation() throws {
        let url = try temporaryFile()
        let undoURL = url.deletingLastPathComponent().appendingPathComponent("undo.json")
        let original = tap()
        let pending = HabitWidgetUndo(tap: original)
        pending.save(to: undoURL)
        let bytes = Data(#"[{"kind":"futureCommand"}]"#.utf8)
        try bytes.write(to: url)

        XCTAssertFalse(HabitAmountActionQueue.append(tap(), at: url))
        XCTAssertFalse(HabitAmountActionQueue.remove(ids: [original.commandID], at: url))
        HabitAmountActionQueue.tap(tap(), queueURL: url, undoURL: undoURL)
        HabitAmountActionQueue.undoLastTap(matching: original.commandID, queueURL: url, undoURL: undoURL)
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        XCTAssertEqual(HabitWidgetUndo.load(from: undoURL), pending)
    }

    func testTapForADeletedHabitIsDropped() async throws {
        let (queue, _) = try await drain([tap()]) { _ in .impossible }
        XCTAssertTrue(queue.isEmpty)
    }

    func testWidgetShowsWaitingTapsAtOnce() {
        let now = Date()
        let water = TaskListWidgetHabitPrimary(habitID: habit, title: "Water", currentAmount: 6, targetValue: 8)
        let snapshot = TaskListWidgetHabitSnapshot(date: now, updatedAt: now.addingTimeInterval(-60), today: [water])

        XCTAssertEqual(snapshot.applying([tap(delta: 1)]).today?.first?.currentAmount, 7)
        XCTAssertEqual(snapshot.applying([tap(delta: 1)]).today?.first?.todayState, .empty)
        XCTAssertEqual(snapshot.applying([tap(delta: 1), tap(delta: 1)]).today?.first?.todayState, .completedToday)
        let alreadyCounted = tap(at: now.addingTimeInterval(-120))
        XCTAssertEqual(snapshot.applying([alreadyCounted]).today?.first?.currentAmount, 6)
    }

    func testAResetTapShowsNotDone() {
        let now = Date()
        let today = TaskListWidgetHabitDay(date: now, dayKey: "today", state: .success, mark: .done)
        let read = TaskListWidgetHabitPrimary(habitID: habit, title: "Read", todayState: .completedToday, week: [today])
        let snapshot = TaskListWidgetHabitSnapshot(
            date: now, updatedAt: now.addingTimeInterval(-60), dueCount: 2, completedTodayCount: 3, today: [read]
        )
        let reset = HabitAmountActionCommand(habitID: habit, kind: .reset, createdAt: now)

        let shown = snapshot.applying([reset])
        XCTAssertEqual(shown.today?.first?.todayState, .due)
        XCTAssertEqual(shown.today?.first?.week.last?.mark, .openToday)
        XCTAssertEqual([shown.completedTodayCount, shown.dueCount], [2, 3], "The count moves with the ring")

        let undone = snapshot.applying([reset, HabitWidgetUndo(tap: reset).inverse(at: now)])
        XCTAssertEqual(undone, snapshot, "Undo puts the ring back")
    }

    private func tap(delta: Double = 1, at date: Date = Date()) -> HabitAmountActionCommand {
        HabitAmountActionCommand(habitID: habit, kind: .step, delta: delta, createdAt: date)
    }

    private func drain(
        _ commands: [HabitAmountActionCommand],
        outcome: @escaping (HabitAmountActionCommand) -> HabitAmountActionDrain.Outcome = { _ in .applied }
    ) async throws -> (queue: [HabitAmountActionCommand], days: [Date]) {
        var queue = commands
        var days: [Date] = []
        await HabitAmountActionDrain(
            read: { queue }, remove: { ids in queue.removeAll { ids.contains($0.commandID) } },
            defaults: try testDefaults(),
            apply: { days.append($0.createdAt); return outcome($0) }
        ).run()
        return (queue, days)
    }

    private func testDefaults() throws -> UserDefaults {
        let suite = "HabitAmountActionQueueTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    private func temporaryFile() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("queue.json")
    }

    /// A widget that shows the stored number after a tap invites a second one.
    func testEveryWidgetWithAHabitButtonShowsWaitingTaps() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for file in ["LifeBoardWidgetBundle.swift", "StreakResilienceWidget.swift", "HabitsTodayWidget.swift"] {
            let source = try String(contentsOf: root.appendingPathComponent("LifeBoardWidgets/\(file)"), encoding: .utf8)
            XCTAssertTrue(source.contains("loadWithWaitingTaps()"), file)
            XCTAssertFalse(source.contains("snapshot: .load()"), file)
        }
    }
}

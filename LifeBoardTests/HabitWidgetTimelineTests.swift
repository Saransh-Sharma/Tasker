import LifeBoardContracts
import LifeBoardDomain
import XCTest
@testable import LifeBoard

@MainActor
final class HabitWidgetTimelineTests: XCTestCase {
    private let now = Date()

    func testHabitKeyRequiresAnExplicitEligibleCheckInToday() {
        let id = UUID()
        var item = TaskListWidgetHabitPrimary(habitID: id, title: "Walk", todayState: .due, isQuitHabit: false)
        var snapshot = TaskListWidgetHabitSnapshot(date: now, updatedAt: now, today: [item])
        XCTAssertEqual(snapshot.keyChoices(at: now).map(\.id), [id])
        XCTAssertNil(snapshot.keyAction(for: UUID(), undo: nil, at: now))
        XCTAssertTrue(snapshot.keyChoices(at: now.addingTimeInterval(90_000)).isEmpty)
        item.isQuitHabit = true
        snapshot.today = [item]
        XCTAssertTrue(snapshot.keyChoices(at: now).isEmpty)
        item.isQuitHabit = nil
        snapshot.today = [item]
        XCTAssertTrue(snapshot.keyChoices(at: now).isEmpty)
        item.isQuitHabit = false
        item.targetValue = 8
        snapshot.today = [item]
        XCTAssertTrue(snapshot.keyChoices(at: now).isEmpty)
    }

    func testHabitKeyCannotLogTwiceOrUndoADifferentTap() {
        let id = UUID()
        let item = TaskListWidgetHabitPrimary(habitID: id, title: "Walk", todayState: .due, isQuitHabit: false)
        let stamp = Calendar.current.startOfDay(for: now).addingTimeInterval(3_600)
        let snapshot = TaskListWidgetHabitSnapshot(date: stamp, updatedAt: stamp, today: [item])
        let tap = tap(.complete, habitID: id, at: stamp.addingTimeInterval(1))
        let displayed = snapshot.applying([tap])
        let time = stamp.addingTimeInterval(2)
        let undo = HabitWidgetUndo(tap: tap)
        XCTAssertEqual(snapshot.keyAction(for: id, undo: nil, at: time), .log(stamp))
        XCTAssertEqual(displayed.keyAction(for: id, undo: undo, at: time), .undo(tap.commandID))
        XCTAssertNil(displayed.keyAction(for: id, undo: nil, at: time))
        XCTAssertNil(displayed.keyAction(for: id, undo: undo, at: undo.expiresAt))
        let other = HabitWidgetUndo(tap: self.tap(.complete, habitID: UUID(), at: time))
        XCTAssertNil(displayed.keyAction(for: id, undo: other, at: time))
    }

    func testUndoEntryExpiresAfterFiveMinutes() {
        let undo = HabitWidgetUndo(tap: tap(.complete, habitID: UUID(), at: now))

        let moments = HabitWidgetTimeline.moments(now: now, undo: undo)
        XCTAssertEqual(moments.map(\.date), [now, now.addingTimeInterval(5 * 60)])
        XCTAssertEqual(moments.map(\.undo), [undo, nil])

        let later = now.addingTimeInterval(5 * 60)
        XCTAssertEqual(HabitWidgetTimeline.moments(now: later, undo: undo).map(\.undo), [nil])
        XCTAssertEqual(HabitWidgetTimeline.moments(now: now, undo: nil).count, 1)
    }

    func testUndoSurvivesInItsFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        let undo = HabitWidgetUndo(tap: tap(.step, delta: 2, habitID: UUID(), at: now))
        undo.save(to: url)
        XCTAssertEqual(HabitWidgetUndo.load(from: url)?.tap.commandID, undo.tap.commandID)
        HabitWidgetUndo.clear(at: url)
        XCTAssertNil(HabitWidgetUndo.load(from: url))
    }

    func testEveryAppMarkHasAWidgetMark() throws {
        for kind in HabitDayMarkKind.allCases {
            XCTAssertNotNil(TaskListWidgetHabitDayMark(rawValue: kind.rawValue), "\(kind)")
        }
        XCTAssertEqual(TaskListWidgetHabitDayMark.allCases.count, HabitDayMarkKind.allCases.count)

        let saved = #"{"date":0,"dayKey":"2026-12-28","state":"failure"}"#
        let old = try JSONDecoder().decode(TaskListWidgetHabitDay.self, from: Data(saved.utf8))
        XCTAssertNil(old.mark)
        XCTAssertEqual(old.shownMark(isToday: false), .notLogged)
    }

    func testAQuitHabitHasNoLockScreenName() {
        let quit = TaskListWidgetHabitPrimary(habitID: UUID(), title: "No smoking", isQuitHabit: true)
        XCTAssertNil(quit.lockScreenName)
        XCTAssertEqual(TaskListWidgetHabitPrimary(habitID: UUID(), title: "Read").lockScreenName, "Read")
    }

    func testNewIntentsNeverOpenTheApp() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appendingPathComponent("LifeBoardWidgets/HabitWidgetIntents.swift"), encoding: .utf8
        )
        XCTAssertEqual(source.components(separatedBy: ": AppIntent {").count, 3)
        XCTAssertEqual(source.components(separatedBy: "openAppWhenRun = false").count, 3)
        XCTAssertFalse(source.contains("OpenURLIntent"))
    }

    func testAWidgetTapLeavesOneReceiptAndItsUndoRestoresTheDay() async throws {
        let (habit, fixture) = makeHabit()
        let done = tap(.complete, habitID: habit.id, at: now)
        let taps = try makeTaps([done])

        let count = await taps.apply(with: fixture.logger)
        XCTAssertEqual(count, 1)
        XCTAssertEqual(fixture.occurrences.all.first?.state, .completed)
        let receipt = try XCTUnwrap(taps.takeReceipt())
        XCTAssertEqual(receipt.message, "Logged from widget")
        XCTAssertNil(taps.takeReceipt())

        let undo = try XCTUnwrap(receipt.undo)
        let undone = await undo()
        XCTAssertTrue(undone)
        XCTAssertNotEqual(fixture.occurrences.all.first?.state, .completed)
    }

    func testATapUndoneOnTheWidgetLeavesNoReceipt() async throws {
        let (habit, fixture) = makeHabit()
        let done = tap(.complete, habitID: habit.id, at: now)
        let taps = try makeTaps([done, HabitWidgetUndo(tap: done).inverse(at: now)])

        await taps.apply(with: fixture.logger)
        XCTAssertNotEqual(fixture.occurrences.all.first?.state, .completed)
        XCTAssertNil(taps.takeReceipt())
    }

    func testUndoOfARedundantCheckInKeepsTheExistingLog() async throws {
        let (habit, fixture) = makeHabit()
        let first = tap(.complete, habitID: habit.id, at: now)
        let stale = tap(.complete, habitID: habit.id, at: now)
        let taps = try makeTaps([first, stale, HabitWidgetUndo(tap: stale).inverse(at: now)])

        let count = await taps.apply(with: fixture.logger)
        XCTAssertEqual(count, 1)
        XCTAssertEqual(fixture.occurrences.all.first?.state, .completed)
        XCTAssertEqual(taps.logged.map(\.commandID), [first.commandID])
    }

    func testUndoAfterMidnightOnlyClearsTheOriginalDay() async throws {
        let midnight = Calendar.current.startOfDay(for: now)
        let before = midnight.addingTimeInterval(-60)
        let after = midnight.addingTimeInterval(60)
        let habit = HabitLoggingFixture.habit(createdAt: before.addingTimeInterval(-86_400))
        let yesterday = HabitLoggingFixture.occurrence(of: habit, on: before, .pending)
        let today = HabitLoggingFixture.occurrence(of: habit, on: midnight, .completed)
        let fixture = HabitLoggingFixture(habits: [habit], occurrences: [yesterday, today])

        let done = tap(.complete, habitID: habit.id, at: before)
        let undo = HabitWidgetUndo(tap: done)
        XCTAssertTrue(undo.isOffered(at: after))
        let data = try JSONEncoder().encode(undo.inverse(at: after))
        let command = try JSONDecoder().decode(HabitAmountActionCommand.self, from: data)
        XCTAssertEqual(command.createdAt, after)
        XCTAssertEqual(command.logDate, before)
        XCTAssertEqual(command.undoes, done.commandID)

        // A fresh snapshot can already include the tap but not its Undo.
        let ring = TaskListWidgetHabitPrimary(habitID: habit.id, title: habit.title, todayState: .completedToday)
        let old = TaskListWidgetHabitSnapshot(date: before, updatedAt: midnight, today: [ring])
        let current = TaskListWidgetHabitSnapshot(date: after, updatedAt: midnight, today: [ring])
        XCTAssertEqual(old.applying([command]).today?.first?.todayState, .due)
        XCTAssertEqual(current.applying([command]).today?.first?.todayState, .completedToday)

        let defaults = try makeDefaults()
        let saved = try makeTaps([done], defaults: defaults)
        let count = await saved.apply(with: fixture.logger)
        XCTAssertEqual(count, 1)
        let taps = try makeTaps([command], defaults: defaults)
        let applied = await taps.apply(with: fixture.logger)
        XCTAssertEqual(applied, 1)
        let previous = try XCTUnwrap(fixture.occurrences.all.first { $0.id == yesterday.id })
        XCTAssertEqual(previous.state, .pending)
        XCTAssertEqual(fixture.occurrences.all.first { $0.id == today.id }?.state, .completed)
    }

    func testLegacyQueuedTapUsesItsCreationDate() throws {
        let legacy = """
        {"commandID":"FE80721E-D14D-4FDC-BA4C-303D872B0A59","habitID":"8C60256B-73FB-459F-A213-731F26DA4D39",
         "kind":"complete","delta":0,"createdAt":100,"expiresAt":1000}
        """
        let command = try JSONDecoder().decode(HabitAmountActionCommand.self, from: Data(legacy.utf8))
        XCTAssertEqual(command.logDate, Date(timeIntervalSinceReferenceDate: 100))
    }

    private func makeHabit() -> (HabitDefinitionRecord, HabitLoggingFixture) {
        let habit = HabitLoggingFixture.habit(createdAt: now.addingTimeInterval(-86_400))
        let today = HabitLoggingFixture.occurrence(of: habit, on: now, .pending)
        return (habit, HabitLoggingFixture(habits: [habit], occurrences: [today]))
    }

    private func makeDefaults() throws -> UserDefaults {
        let suite = "HabitWidgetTimelineTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    private func makeTaps(_ commands: [HabitAmountActionCommand], defaults: UserDefaults? = nil) throws -> HabitWidgetTaps {
        var queue = commands
        return HabitWidgetTaps(
            read: { queue }, remove: { ids in queue.removeAll { ids.contains($0.commandID) } },
            defaults: try defaults ?? makeDefaults()
        )
    }

    private func tap(
        _ kind: HabitAmountActionCommand.Kind, delta: Double = 0, habitID: UUID, at date: Date
    ) -> HabitAmountActionCommand {
        HabitAmountActionCommand(habitID: habitID, kind: kind, delta: delta, createdAt: date)
    }
}

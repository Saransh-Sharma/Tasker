import XCTest
@testable import LifeBoard

@MainActor
final class GoalProgressTests: XCTestCase {
    private func makeStore() async throws -> TrackFoundationStore {
        let container = try await TrackTestRepository.makeContainer()
        return TrackFoundationStore(
            repository: CoreDataTrackFoundationRepository(container: container),
            phaseIIRepository: CoreDataLifeBoardPhaseIIRepository(container: container),
            goalSampleProvider: CoreDataGoalSampleRepository(container: container),
            correctionReceiptRepository: TrackTestRepository.makeReceipts()
        )
    }

    private func addGoal(_ form: GoalForm, to store: TrackFoundationStore) async throws -> GoalDefinition {
        await store.saveGoal(draft: form.draft)
        return try XCTUnwrap(store.definitions.first { $0.title == form.title })
    }

    private func form(_ title: String, target: String = "", unit: String = "") -> GoalForm {
        var form = GoalForm()
        form.title = title
        form.target = target
        form.unit = unit
        return form
    }

    private func line(_ goal: GoalDefinition, in store: TrackFoundationStore) -> String {
        GoalFact.line(goal, links: store.goalLinks, progress: store.goalProgress(goal))
    }

    func testPlusOneAdvancesACountGoal() async throws {
        let store = try await makeStore()
        let goal = try await addGoal(form("Read", target: "12", unit: "books"), to: store)
        XCTAssertEqual(goal.type, .count)

        await store.addOne(to: goal)
        await store.addOne(to: goal)
        XCTAssertEqual(line(goal, in: store), "2 of 12 books")
        XCTAssertEqual(store.goalProgress(goal)?.missingLinkCount, 0)

        // `ReceiptBar` hides itself before its Undo runs.
        UndoReceipts.track.hide()
        await UndoReceipts.track.undo()
        XCTAssertEqual(line(goal, in: store), "1 of 12 books")
    }

    func testNoProgressSaysNothingPlanned() async throws {
        let store = try await makeStore()
        for form in [form("Read", target: "12"), form("Move house")] {
            let goal = try await addGoal(form, to: store)
            XCTAssertEqual(line(goal, in: store), "Nothing planned")
            XCTAssertTrue(GoalFact.isUnplanned(goal, links: store.goalLinks, progress: store.goalProgress(goal)))
        }
    }

    func testUndoingTheOnlyStepLeavesNothingRecorded() async throws {
        let store = try await makeStore()
        let goal = try await addGoal(form("Read", target: "12"), to: store)
        await store.addOne(to: goal)
        await UndoReceipts.track.undo()
        XCTAssertNil(store.goalProgress(goal)?.progressFraction)
        XCTAssertEqual(line(goal, in: store), "Nothing planned")
    }

    func testAMeasuredGoalTakesItsCurrentValue() async throws {
        let store = try await makeStore()
        var weight = form("Lose weight", target: "70", unit: "kg")
        weight.measure = .quantity
        weight.start = "80"
        let goal = try await addGoal(weight, to: store)

        await store.setProgress(78, for: goal)
        await store.setProgress(75, for: goal)
        XCTAssertEqual(line(goal, in: store), "75 kg · target 70 kg")
        XCTAssertEqual(try XCTUnwrap(store.goalProgress(goal)?.progressFraction), 0.5, accuracy: 0.001)
    }

    func testTypedProgressIsNotATrackerLog() async throws {
        let store = try await makeStore()
        let goal = try await addGoal(form("Read", target: "12"), to: store)
        await store.addOne(to: goal)
        XCTAssertFalse(store.snapshot.normalizedEvents.contains { $0.domain == "tracker" })

        let entries = try await store.phaseIIRepository.fetchTrackerEntries(trackerID: goal.id)
        XCTAssertEqual(entries.count, 1)
        let days = TrackTimeline.days(TrackTimelineSources(trackerEntries: entries), filter: .all, since: .distantPast)
        XCTAssertTrue(days.isEmpty)

        await store.deleteGoal(goal)
        let left = try await store.phaseIIRepository.fetchTrackerEntries(trackerID: goal.id)
        XCTAssertTrue(left.isEmpty)
    }

    func testHomeSaysWhatTrackSays() {
        let goal = GoalDefinition(title: "Read", type: .count, targetValue: 12, unitLabel: "books")
        func progress(_ value: Double?) -> GoalProgressSnapshot {
            GoalProgressSnapshot(
                goalID: goal.id, currentValue: value, targetValue: 12, progressFraction: value.map { $0 / 12 },
                trend: nil, confidence: 0, missingLinkCount: 0, nextUsefulAction: ""
            )
        }
        let line = GoalFact.line(goal, links: [], progress: progress(5))
        XCTAssertEqual(GoalFact.homeLine(goal, links: [], progress: progress(5)), "Read · \(line)")
        XCTAssertEqual(GoalFact.homeLine(goal, links: [], progress: progress(nil)), "Read · target 12 books")
        let plain = GoalDefinition(title: "Move house", type: .completion)
        XCTAssertEqual(GoalFact.homeLine(plain, links: [], progress: nil), "Move house")

        XCTAssertEqual(GoalFact.homePayload(progress(nil)), .none, "Never 0%")
        XCTAssertEqual(GoalFact.homePayload(progress(3)), .progress(fraction: 0.25, label: "3 of 12"))
    }

    func testTheFormReadsTheTypeFromWhatWasEntered() {
        XCTAssertFalse(GoalForm().canCommit)
        XCTAssertEqual(form("Move house").type, .completion)
        XCTAssertNil(form("Move house").draft.targetValue)

        var run = form("Run", target: "0")
        XCTAssertFalse(run.canCommit)
        run.target = "90"
        run.measure = .duration
        run.hasDate = true
        XCTAssertTrue(run.canCommit)
        XCTAssertEqual(run.draft.targetValue, 5_400)
        XCTAssertNotNil(run.draft.targetDate, "Any goal can have a date")

        let saved = GoalDefinition(title: "Run", type: .duration, targetValue: 5_400, unitLabel: "seconds")
        XCTAssertEqual(GoalForm(existing: saved).target, "90")
        XCTAssertEqual(GoalForm(existing: saved).draft.unitLabel, "seconds")
    }

    func testOnlyOneNewTaskIsLinked() {
        let old = UUID(), new = UUID()
        XCTAssertEqual(GoalManualProgress.plannedTask(before: [old], after: [old, new]), new)
        XCTAssertNil(GoalManualProgress.plannedTask(before: [old], after: [old]))
        XCTAssertNil(GoalManualProgress.plannedTask(before: [old], after: [old, new, UUID()]))
    }
}

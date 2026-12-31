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

    func testGoalRepairRejectsMissingSourceAndPreservesConvertedTotal() async throws {
        let container = try await TrackTestRepository.makeContainer()
        let goals = CoreDataTrackFoundationRepository(container: container)
        let events = CoreDataLifeBoardPhaseIIRepository(container: container)
        let samples = CoreDataGoalSampleRepository(container: container)
        let cutoff = Date(timeIntervalSince1970: 1_700_000_000)
        let old = TrackerDefinitionValue(title: "Old walks", kind: .quantity, unitLabel: "km")
        let walking = GoalDefinition(title: "Walk farther", type: .quantity, targetValue: 10, unitLabel: "km",
                                     createdAt: cutoff.addingTimeInterval(-86_400), baselineValue: 1)
        let other = GoalDefinition(title: "Read", type: .count, targetValue: 12)
        let link = GoalLink(goalID: walking.id, source: .trackerMeasure, sourceID: old.id, createdAt: walking.createdAt)
        try await goals.saveGoal(walking)
        try await goals.saveGoal(other)
        try await goals.saveGoalLink(link)
        try await events.saveTracker(old)
        try await events.saveTrackerEntry(.init(trackerID: old.id, timestamp: cutoff.addingTimeInterval(-60), numericValue: 4))
        let before = try await goals.fetchGoals()
        try await events.deleteTracker(id: old.id)
        let historical = try await samples.samples(for: [link], asOf: cutoff)
        XCTAssertEqual(historical.first?.value, 4)

        let removed = TrackerDefinitionValue(title: "Removed", kind: .quantity, unitLabel: "m")
        try await events.saveTracker(removed)
        let missing = TypedSourcePickerItem(id: removed.id, kind: .trackerMeasure, title: removed.title, subtitle: "m")
        let obsolete = try await goals.previewGoalRepair(link, with: missing, effective: cutoff)
        try await events.deleteTracker(id: removed.id)
        do {
            try await goals.commitGoalRepair(obsolete)
            XCTFail("A tracker deleted after preview must not replace the source")
        } catch CoreDataTrackFoundationRepository.RepairError.unavailable {}
        let unchanged = try await goals.fetchGoalLinks(goalID: walking.id)
        XCTAssertEqual(unchanged, [link])
        let saved = try await goals.fetchGoals()
        XCTAssertEqual(saved, before)

        let next = TrackerDefinitionValue(title: "Walking", kind: .quantity, unitLabel: "m")
        try await events.saveTracker(next)
        try await events.saveTrackerEntry(.init(trackerID: next.id, timestamp: cutoff.addingTimeInterval(-1), numericValue: 75))
        let candidate = TypedSourcePickerItem(id: next.id, kind: .trackerMeasure, title: next.title, subtitle: "m")
        let review = try await goals.previewGoalRepair(link, with: candidate, effective: cutoff)
        XCTAssertEqual(review.previous, 4)
        XCTAssertEqual(review.projected, 4_000)
        try await goals.commitGoalRepair(review)
        do {
            try await goals.commitGoalRepair(review)
            XCTFail("An obsolete preview must not scale the same goal twice")
        } catch CoreDataTrackFoundationRepository.RepairError.changed {}
        let reloaded = try await goals.fetchGoals()
        let converted = try XCTUnwrap(reloaded.first { $0.id == walking.id })
        XCTAssertEqual(converted.targetValue, 10_000)
        XCTAssertEqual(converted.baselineValue, 1_000)
        XCTAssertEqual(converted.unitLabel, "m")
        XCTAssertEqual(reloaded.first { $0.id == other.id }, before.first { $0.id == other.id })
        let links = try await goals.fetchGoalLinks(goalID: walking.id)
        XCTAssertEqual(links.map(\.id), [link.id])
        XCTAssertEqual(links.map(\.sourceID), [next.id])
        let past = try await samples.samples(for: links, asOf: cutoff.addingTimeInterval(-1))
        XCTAssertEqual(past.first?.value, 4_000)
        try await events.saveTrackerEntry(.init(trackerID: next.id, timestamp: cutoff, numericValue: 250))
        let after = try await samples.samples(for: links, asOf: cutoff)
        XCTAssertEqual(after.first?.value, 4_250)
        let readings = try await events.fetchTrackerEntries(trackerID: nil)
        XCTAssertEqual(readings.count, 2, "Goal history must stay out of daily tracker logs")
    }

    func testGoalRepairRejectsIncompatibleUnitsAndAnEditAfterPreview() async throws {
        let pair = try await TrackTestRepository.makePair()
        let goal = GoalDefinition(title: "Walk", type: .quantity, targetValue: 10, unitLabel: "km")
        let link = GoalLink(goalID: goal.id, source: .trackerMeasure, sourceID: UUID())
        try await pair.track.saveGoal(goal)
        try await pair.track.saveGoalLink(link)
        let mass = TrackerDefinitionValue(title: "Weight", kind: .quantity, unitLabel: "kg")
        try await pair.phaseII.saveTracker(mass)
        let wrong = TypedSourcePickerItem(id: mass.id, kind: .trackerMeasure, title: mass.title, subtitle: "kg")
        do {
            _ = try await pair.track.previewGoalRepair(link, with: wrong, effective: Date())
            XCTFail("Mass cannot become a distance")
        } catch CoreDataTrackFoundationRepository.RepairError.units {}
        let distance = TrackerDefinitionValue(title: "Distance", kind: .quantity, unitLabel: "m")
        try await pair.phaseII.saveTracker(distance)
        let valid = TypedSourcePickerItem(id: distance.id, kind: .trackerMeasure, title: distance.title, subtitle: "m")
        let review = try await pair.track.previewGoalRepair(link, with: valid, effective: Date())
        var changed = goal
        changed.targetValue = 15
        try await pair.track.saveGoal(changed)
        do {
            try await pair.track.commitGoalRepair(review)
            XCTFail("An edit after the preview must survive")
        } catch CoreDataTrackFoundationRepository.RepairError.changed {}
        let remaining = try await pair.track.fetchGoals()
        XCTAssertEqual(remaining.first?.targetValue, 15)
        let links = try await pair.track.fetchGoalLinks(goalID: goal.id)
        XCTAssertEqual(links, [link])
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

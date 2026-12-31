import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// The habit editor: one answer to "How often", saved and read back.
@MainActor
final class HabitFrequencyTests: XCTestCase {
    func testThreeAWeekRoundTrips() async throws {
        let fixture = HabitEditorFixture()
        let composer = fixture.composer()
        composer.habitName = "Walk"
        composer.draft.amountChoice = .time
        composer.draft.hasSmallVersion = true
        composer.draft.frequency = .timesAWeek(3)
        composer.draft.hasReminder = true

        let read = try fixture.savedDraft(of: await create(composer))

        XCTAssertEqual(read.frequency, .timesAWeek(3))
        XCTAssertEqual(read.targetConfig.dayAmount, HabitDayAmount(target: .timed(seconds: 600), small: .timed(seconds: 300)))
        XCTAssertTrue(read.hasReminder)
        XCTAssertEqual(read.reminderWindowStart, "07:00")
        XCTAssertEqual(read.reminderWindowEnd, "", "One time, no window")
    }

    func testReplayOfDoneCreatesOneWeeklyHabitAndOneReminder() async throws {
        let fixture = HabitEditorFixture()
        let composer = fixture.composer()
        composer.habitName = "Climb"
        composer.draft.amountChoice = .amount
        composer.draft.targetConfig.dayAmount = composer.draft.targetConfig.dayAmount?.resized(to: 8).renamed(unit: "flights")
        composer.draft.frequency = .timesAWeek(3)
        composer.draft.hasReminder = true
        let first = try await create(composer)
        let original = try XCTUnwrap(fixture.schedules.template(for: first.id))
        let replay = try await create(composer)
        XCTAssertEqual(first.id, replay.id)
        XCTAssertEqual(fixture.habits.all.map(\.id), [first.id])
        let templates: [ScheduleTemplateDefinition] = try await withCheckedThrowingContinuation { callback in
            fixture.schedules.fetchTemplates { callback.resume(with: $0) }
        }
        XCTAssertEqual(templates.filter { $0.sourceID == first.id }.map(\.id), [original.id])
        let read = try fixture.savedDraft(of: replay)
        XCTAssertEqual(read.frequency, .timesAWeek(3))
        XCTAssertEqual(read.targetConfig.dayAmount?.target, .quantitative(value: 8, unit: "flights"))
        XCTAssertEqual(read.reminderWindowStart, "07:00")
        XCTAssertEqual(read.reminderWindowEnd, "")
        composer.resetForm()
        composer.habitName = "Floss"
        let second = try await create(composer)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertEqual(fixture.habits.all.count, 2)
    }

    func testEveryChoiceReadsBackAsItself() {
        let choices: [HabitFrequency] = [
            .everyDay, .someDays([2, 4]), .timesAWeek(5), .timesAMonth(12), .everyFewDays(4),
        ]
        for from in choices {
            for to in choices {
                var draft = HabitEditorDraft()
                draft.amountChoice = .time
                draft.cadence = draft.cadence.at(hour: 8, minute: 30)
                draft.frequency = from
                draft.frequency = to
                XCTAssertEqual(draft.frequency, to)
                XCTAssertEqual(draft.targetConfig.dayAmount?.target, .timed(seconds: 600), "\(from) to \(to) keeps the amount")
                XCTAssertEqual(draft.cadence.time.hour, 8)
                XCTAssertNil(HabitTargetValidator.validate(draft.targetConfig))
            }
        }
    }

    func testEveryFewDaysKeepsItsAnchor() async throws {
        let fixture = HabitEditorFixture()
        let composer = fixture.composer()
        composer.habitName = "Water plants"
        composer.draft.frequency = .everyFewDays(3)
        let habit = try await create(composer)
        let anchor = try XCTUnwrap(fixture.schedules.template(for: habit.id)?.anchorAt)

        var draft = try fixture.savedDraft(of: habit)
        draft.frequency = .everyFewDays(4)
        _ = try await fixture.save(UpdateHabitRequest(
            id: habit.id, targetConfig: draft.targetConfigToSave, cadence: draft.cadence,
            updatedAt: Date().addingTimeInterval(5 * 86_400)
        ))

        XCTAssertEqual(fixture.schedules.template(for: habit.id)?.anchorAt, anchor)
        XCTAssertEqual(try fixture.savedDraft(of: habit).frequency, .everyFewDays(4))
    }

    /// Type a name, tap Done, even before the life areas have loaded.
    func testNamedHabitSavesInTwoTaps() async throws {
        let fixture = HabitEditorFixture()
        let composer = fixture.composer()
        XCTAssertFalse(composer.canSubmit)

        composer.habitName = "Floss"
        XCTAssertTrue(composer.canSubmit)
        let habit = try await create(composer)

        XCTAssertEqual(habit.title, "Floss")
        XCTAssertEqual(habit.lifeAreaID, fixture.area.id)
        XCTAssertEqual(try fixture.savedDraft(of: habit).frequency, .everyDay)
        XCTAssertEqual(habit.targetConfig?.effectiveTarget, .binary)
    }

    /// Walk, Small, Reminder, Done.
    func testATemplateFillsTheWholeForm() throws {
        let composer = HabitEditorFixture().composer()
        let walk = try XCTUnwrap(HabitTemplateCatalog.template(id: "walk"))
        composer.applyPrefill(HabitTemplateCatalog.prefill(for: walk, lifeAreaID: nil, projectID: nil))
        composer.draft.hasSmallVersion = true
        composer.draft.hasReminder = true

        XCTAssertTrue(composer.canSubmit)
        XCTAssertEqual(walk.targetSummary, "3 a week")
        XCTAssertEqual(composer.draft.frequency, .timesAWeek(3))
        XCTAssertEqual(composer.targetConfig.minimumTarget, .timed(seconds: 600))
        XCTAssertEqual(composer.reminderWindowStart, "07:00")
    }

    func testTurningTheReminderOffIsSaved() async throws {
        let fixture = HabitEditorFixture()
        let composer = fixture.composer()
        composer.habitName = "Stretch"
        composer.draft.hasReminder = true
        let habit = try await create(composer)
        XCTAssertEqual(fixture.schedules.template(for: habit.id)?.windowStart, "07:00")

        // Another edit that says nothing about the reminder leaves it on.
        _ = try await fixture.save(UpdateHabitRequest(id: habit.id, title: "Stretch more", cadence: .daily()))
        XCTAssertEqual(fixture.schedules.template(for: habit.id)?.windowStart, "07:00")

        _ = try await fixture.save(UpdateHabitRequest(
            id: habit.id, cadence: .daily(), reminderWindowStart: "", reminderWindowEnd: ""
        ))
        XCTAssertNil(fixture.schedules.template(for: habit.id)?.windowStart)
    }

    func testQuitHabitsHaveNoSmallVersionOrWeeklyGoal() {
        var draft = HabitEditorDraft()
        draft.amountChoice = .time
        draft.hasSmallVersion = true
        draft.frequency = .timesAWeek(3)
        draft.setKind(.negative)

        XCTAssertFalse(draft.offersSmallVersion)
        XCTAssertEqual(draft.targetConfig, HabitTargetConfig(target: .avoidance))
        XCTAssertEqual(draft.frequencyChoices, [.everyDay, .someDays, .everyFewDays])
        draft.frequency = .someDays([7, 1])
        XCTAssertEqual(draft.targetConfig.effectiveTarget, .avoidance)
    }

    func testAnAmountKeepsItsUnitAndASmallVersionThatFits() {
        var draft = HabitEditorDraft()
        draft.amountChoice = .amount
        XCTAssertEqual(draft.targetConfig.target, .quota(count: 2, period: .day))
        draft.targetConfig.dayAmount = draft.targetConfig.dayAmount?.resized(to: 8).renamed(unit: "glasses")
        XCTAssertEqual(draft.targetConfig.target, .quantitative(value: 8, unit: "glasses"))
        draft.hasSmallVersion = true
        XCTAssertEqual(draft.targetConfig.minimumTarget, .quantitative(value: 4, unit: "glasses"))
        draft.targetConfig.dayAmount = draft.targetConfig.dayAmount?.resized(to: 4)
        XCTAssertEqual(draft.targetConfig.minimumTarget, .quantitative(value: 2, unit: "glasses"))

        // A cleared unit counts times rather than refusing to save.
        draft.targetConfig.dayAmount = draft.targetConfig.dayAmount?.renamed(unit: " ")
        XCTAssertEqual(draft.targetConfigToSave.target, .quota(count: 4, period: .day))
        XCTAssertNil(HabitTargetValidator.validate(draft.targetConfigToSave))
    }

    func testAChangedGoalOrDayAmountIsAutosaved() {
        let saved = HabitEditorDraft()
        var weekly = saved
        weekly.frequency = .timesAWeek(3)
        XCTAssertEqual(weekly.autosaveDebounce(since: saved), true)

        // The day's amount hides the goal, so the goal is compared on its own.
        weekly.amountChoice = .time
        var fewer = weekly
        fewer.frequency = .timesAWeek(2)
        XCTAssertEqual(fewer.autosaveDebounce(since: weekly), true)
    }

    private func create(_ composer: AddHabitViewModel) async throws -> HabitDefinitionRecord {
        try await withCheckedThrowingContinuation { continuation in
            composer.createHabit { continuation.resume(with: $0) }
        }
    }
}

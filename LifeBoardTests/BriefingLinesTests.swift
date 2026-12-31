import LifeBoardContracts
import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// What each briefing says, and what none of them can.
final class BriefingLinesTests: XCTestCase {
    private let calendar = BriefingFixture.calendar

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 30) -> Date { BriefingFixture.at(hour, minute, day: day) }

    /// With the formatter's narrow space made plain.
    private func texts(_ briefing: Briefing) -> [String] {
        briefing.lines.map { $0.text.replacingOccurrences(of: "\u{202F}", with: " ") }
    }

    private func task(
        _ title: String, due: Date? = nil, minutes: Double? = nil, start: Date? = nil, plannedFor: Date? = nil
    ) -> PlanningTaskSummary {
        let id = UUID()
        return PlanningTaskSummary(
            id: id, title: title, dueDate: due, estimatedDuration: minutes.map { $0 * 60 },
            metadata: PlanningTaskMetadata(
                taskID: id,
                planningDay: plannedFor.map { PlanningDay(date: $0, timeZone: calendar.timeZone, calendar: calendar) }
            ),
            scheduledStartAt: start
        )
    }

    private func event(
        _ title: String, at start: Date, allDay: Bool = false, participation: CalendarParticipation? = nil
    ) -> CalendarCommitment {
        CalendarCommitment(
            id: title, calendarID: "work", title: title, startAt: start,
            endAt: start.addingTimeInterval(1_800), isAllDay: allDay, participation: participation
        )
    }

    private func habit(_ title: String, _ kind: HabitKind = .positive, streak: Int) -> HabitOccurrenceSummary {
        HabitOccurrenceSummary(
            habitID: UUID(), occurrenceID: UUID(), title: title, kind: kind, trackingMode: .dailyCheckIn,
            lifeAreaID: UUID(), lifeAreaName: "Life", dueAt: at(12), currentStreak: streak
        )
    }

    private func emptyDefaults() throws -> UserDefaults {
        let suite = "BriefingLinesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return defaults
    }

    // MARK: Privacy

    func testNoLineCarriesJournalOrMedicineText() throws {
        let secrets = ["Slept badly", "Lisinopril", "Felt low", "No alcohol", "Rest more", "Tired"]

        var session = FocusSessionV2(targetDuration: 25 * 60, startedAt: at(14))
        session.reflection = "Felt low"
        var focusNow = NowBriefingInput(
            now: at(14, 5), choice: .focusRunning(.init(sessionID: session.id, taskID: nil, hasEnded: false))
        )
        focusNow.focus = NowBriefingInput.FocusProgress(session, hasEnded: false, now: at(14, 5))

        let dose = MedicationEventValue(medicationID: UUID(), scheduledAt: at(21), status: .unresolved, note: "Lisinopril")
        let doseNow = NowBriefingInput(now: at(21), choice: .dose(.init(id: dose.id, scheduledAt: dose.scheduledAt)))

        var facts = WeeklyReviewFacts()
        facts.records.moods = [.init(id: UUID(), day: at(9), mood: .tired)]
        facts.records.habits = [.init(id: UUID(), title: "No alcohol", daysDone: 7)]
        facts.focus = "Rest more"
        facts.notes = [ReflectionNote(noteText: "Slept badly")]
        let week = WeekBriefingInput(
            facts: facts, goals: [:], movedToNextWeek: 1, weekStart: at(0, day: 22), calendar: calendar
        )

        let morning = MorningBriefingInput(
            tasks: [], events: [], habits: [habit("No alcohol", .negative, streak: 40), habit("Read", streak: 3)],
            now: at(8), calendar: calendar, defaults: try emptyDefaults()
        )

        let doseBriefing = BriefingBuilder.now(doseNow, calendar: calendar)
        let habitBriefing = BriefingBuilder.morning(morning, calendar: calendar)
        XCTAssertEqual(texts(doseBriefing), ["1 dose at 9:00 PM"])
        XCTAssertEqual(texts(habitBriefing), ["Tue, Dec 30", "Habits · 1 today · Read on 3"])

        let briefings = BriefingFixture.all + [
            doseBriefing, habitBriefing,
            BriefingBuilder.now(focusNow, calendar: calendar), BriefingBuilder.week(week, calendar: calendar)
        ]
        let voice = SpokenText(calendar: calendar, locale: Locale(identifier: "en_US"), timeZone: .gmt, language: "en")
        let words = briefings.flatMap { texts($0) + voice.sentences(for: $0).map(\.text) }
        for secret in secrets {
            XCTAssertFalse(words.contains { $0.localizedCaseInsensitiveContains(secret) }, secret)
        }
    }

    /// A field that could hold one of these is where a leak would start.
    func testNoInputHasAFieldForThem() {
        let inputs: [Any] = [
            BriefingFixture.morning, BriefingFixture.night, BriefingFixture.now, BriefingFixture.week, BriefingFixture.catchUp
        ]
        let banned = ["journal", "note", "medic", "tracker", "reflection", "mood"]
        let names = inputs.flatMap { fieldNames(of: $0) }
        XCTAssertTrue(names.contains("agenda") && names.contains("title"))
        for name in names {
            XCTAssertFalse(banned.contains { name.lowercased().contains($0) }, name)
        }
    }

    private func fieldNames(of value: Any, depth: Int = 0) -> [String] {
        // Where a line leads is a route, not words.
        if depth == 8 || value is ResolvedRecordRoute { return [] }
        return Mirror(reflecting: value).children.flatMap { child in
            [child.label].compactMap { $0 } + fieldNames(of: child.value, depth: depth + 1)
        }
    }

    // MARK: Each kind

    func testMorning() {
        let input = BriefingFixture.morning
        let briefing = BriefingBuilder.morning(input, calendar: calendar)
        XCTAssertEqual(texts(briefing), [
            "Tue, Dec 30 · 4 planned · 5h 20m",
            "First · Write proposal · 9:00 AM",
            "Then · Design review · 10:30 AM",
            "Habits · 3 today · Read on 12",
            "From earlier · 2"
        ])
        XCTAssertEqual(briefing.lines[0].label, "Tue, Dec 30")
        XCTAssertEqual(briefing.lines[0].facts, ["4 planned", "5h 20m"])
        XCTAssertEqual(briefing.lines[1].opens, input.agenda[0].opens)
        XCTAssertEqual(briefing.lines[2...].map { $0.opens?.route }, [.planDay, .habitBoard, .backlog])
        XCTAssertTrue(briefing.isSpeakable)
    }

    func testNight() {
        let briefing = BriefingBuilder.night(BriefingFixture.night, calendar: calendar)
        XCTAssertEqual(texts(briefing), [
            "5 done · 2 left",
            "Focus · 1h 40m",
            "Habits · 2 of 3",
            "Moved · 2 to Tomorrow",
            "Tomorrow · first at 9:00 AM"
        ])
        XCTAssertEqual(briefing.lines[0].opens?.route, .dayClose(at(0)))
        XCTAssertEqual(briefing.lines[1].opens?.route, .focusHistory)

        var several = BriefingFixture.night
        several.tasks.moved = 3
        XCTAssertEqual(texts(BriefingBuilder.night(several, calendar: calendar))[3], "Moved · 3")
    }

    func testNow() {
        XCTAssertEqual(texts(BriefingBuilder.now(BriefingFixture.now, calendar: calendar)), [
            "Now · Draft update · 25 min",
            "Next · Dentist · 3:00 PM · in 40 min",
            "Free until 2:50 PM"
        ])
        // The next start already says when free time ends.
        var same = BriefingFixture.now
        same.freeUntil = at(15)
        XCTAssertEqual(BriefingBuilder.now(same, calendar: calendar).lines.count, 2)
    }

    func testNowFollowsTheNowCard() {
        func lines(_ choice: NowSelector.Choice, _ change: (inout NowBriefingInput) -> Void = { _ in }) -> [String] {
            var input = NowBriefingInput(now: at(14, 20), choice: choice)
            change(&input)
            return texts(BriefingBuilder.now(input, calendar: calendar))
        }
        let session = NowSelector.Focus(sessionID: UUID(), taskID: UUID(), hasEnded: false)
        let running = lines(.focusRunning(session)) { input in
            input.focusTitle = "Draft update"
            input.focus = .minutesLeft(12)
        }
        XCTAssertEqual(running, ["Now · Draft update · 12 min left"])
        let ended = lines(.focusEnded(session)) { input in input.focus = .ended("30 min") }
        XCTAssertEqual(ended, ["Focus done · 30 min"])

        // On today's agenda too, and said once.
        let onAgenda = BriefingFixture.item(.event, "Dentist", at: at(14, 40))
        let dentist = NowSelector.Event(id: "d", title: "Dentist", startAt: at(14, 40), endAt: at(15))
        let soon = lines(.event(dentist)) { input in input.agenda = [onAgenda] }
        XCTAssertEqual(soon, ["Next · Dentist · 2:40 PM · in 20 min"])
        let review = NowSelector.Event(id: "r", title: "Design review", startAt: at(14), endAt: at(15))
        XCTAssertEqual(lines(.event(review)), ["Now · Design review · Until 3:00 PM"])

        let doses = lines(.dose(.init(id: UUID(), scheduledAt: at(14)))) { input in input.doseCount = 2 }
        XCTAssertEqual(doses, ["2 doses at 2:00 PM"])
        XCTAssertEqual(lines(.allDone(finishedCount: 3)), ["All done · 3 of 3 today"])
        XCTAssertEqual(lines(.nothingPlanned(inboxCount: 4)), ["Nothing planned"])
    }

    func testWeek() {
        XCTAssertEqual(texts(BriefingBuilder.week(BriefingFixture.week, calendar: calendar)), [
            "14 done · 6 open",
            "Focus · 9 hr, 20 min",
            "Habits · Read 5 of 7 · Walk 2 of 3",
            "Moved to next week · 4"
        ])
    }

    func testCatchUp() {
        XCTAssertEqual(texts(BriefingBuilder.catchUp(BriefingFixture.catchUp, calendar: calendar)), [
            "Away 5 days",
            "4 from earlier · oldest 9 days",
            "Read · 2 days in a row reconnects 14",
            "Today · 2 planned"
        ])
        // A weekend is not an absence.
        var weekend = BriefingFixture.catchUp
        weekend.daysAway = 2
        XCTAssertEqual(texts(BriefingBuilder.catchUp(weekend, calendar: calendar)).first, "4 from earlier · oldest 9 days")
    }

    // MARK: Rules for all

    func testZeroPartsAreOmitted() {
        var morning = MorningBriefingInput(now: at(8), plannedCount: 1)
        XCTAssertEqual(texts(BriefingBuilder.morning(morning, calendar: calendar)), ["Tue, Dec 30 · 1 planned"])
        morning.lead = BriefingFixture.item(.task, "Pack", at: nil)
        XCTAssertEqual(texts(BriefingBuilder.morning(morning, calendar: calendar)), ["Tue, Dec 30 · 1 planned", "First · Pack"])

        let night = NightBriefingInput(
            day: at(0), tasks: DayCloseTaskFacts(done: nil, left: 2), focusMinutes: 0, habits: DayHabitTally(kept: 0, due: 0)
        )
        XCTAssertEqual(texts(BriefingBuilder.night(night, calendar: calendar)), ["2 left"])

        let week = WeekBriefingInput(
            weekStart: at(0, day: 22), openCount: 6, habits: [.init(name: BriefingFixture.habit("Read"), daysDone: 0, goal: 7)]
        )
        XCTAssertEqual(texts(BriefingBuilder.week(week, calendar: calendar)), ["6 open"])
        let back = CatchUpBriefingInput(now: at(8), olderCount: 1, oldestDays: 0)
        XCTAssertEqual(texts(BriefingBuilder.catchUp(back, calendar: calendar)), ["1 from earlier"])
    }

    func testAtMostSixLines() {
        for briefing in BriefingFixture.all {
            XCTAssertTrue((1...Briefing.mostLines).contains(briefing.lines.count), briefing.kind.rawValue)
        }
        let line = BriefingLine(.fromEarlier(1), opens: nil, calendar: calendar)
        let long = Briefing(kind: .morning, date: at(8), lines: Array(repeating: line, count: 9), calendar: calendar)
        XCTAssertEqual(long.lines.count, 6)
    }

    func testNothingToSayIsOneLineWithoutAPlayButton() {
        let empty = [
            BriefingBuilder.morning(MorningBriefingInput(now: at(8)), calendar: calendar),
            BriefingBuilder.night(NightBriefingInput(day: at(0)), calendar: calendar),
            BriefingBuilder.now(
                NowBriefingInput(now: at(8), choice: .nothingPlanned(inboxCount: 0), freeUntil: at(9)), calendar: calendar
            ),
            BriefingBuilder.week(WeekBriefingInput(weekStart: at(0)), calendar: calendar),
            BriefingBuilder.catchUp(CatchUpBriefingInput(now: at(8)), calendar: calendar)
        ]
        for briefing in empty {
            XCTAssertEqual(texts(briefing), ["Nothing planned"], briefing.kind.rawValue)
            XCTAssertFalse(briefing.isSpeakable)
        }
    }

    // MARK: From the stores' values

    /// The card and the notification count one day one way.
    func testMorningAgreesWithTheNotification() throws {
        let tasks = [
            task("Write proposal", due: at(18), minutes: 180, start: at(9)),
            task("Call bank", due: at(18), minutes: 140),
            // A start at midnight is a day, not a time.
            task("Pack", due: at(0), start: at(0)),
            task("Old report", due: at(18, day: 27)),
            task("Book flight", due: at(18, day: 31), start: at(9, day: 31))
        ]
        let events = [
            event("Design review", at: at(10, 30)), event("Early call", at: at(7)),
            event("Holiday", at: at(0), allDay: true), event("Lunch", at: at(12), participation: .declined)
        ]
        let input = MorningBriefingInput(
            tasks: tasks, events: events, habits: [], now: at(8), calendar: calendar, defaults: try emptyDefaults()
        )
        XCTAssertEqual(texts(BriefingBuilder.morning(input, calendar: calendar)), [
            "Tue, Dec 30 · 3 planned · 5h 20m",
            "First · Write proposal · 9:00 AM",
            "Then · Design review · 10:30 AM",
            "From earlier · 1"
        ])
        let plan = MorningPlan(openTasks: tasks, eventStarts: MorningPlanReader.starts(of: events), calendar: calendar)
        let notification = plan.body(on: at(0), readAt: at(8))?.replacingOccurrences(of: "\u{202F}", with: " ")
        XCTAssertEqual(notification, "3 planned · 5h 20m · first at 9:00 AM")
    }

    func testTheWeekIsTheReviewsOwnLines() {
        let read = UUID(), walk = UUID(), quit = UUID()
        let day = at(9, day: 23)
        var facts = WeeklyReviewFacts()
        facts.records.finished = (0..<14).map { .init(taskID: UUID(), title: "Task \($0)", at: day) }
        facts.records.habits = [
            .init(id: walk, title: "Walk", daysDone: 2), .init(id: read, title: "Read", daysDone: 5),
            .init(id: quit, title: "No alcohol", daysDone: 7)
        ]
        facts.records.focus = [
            .init(id: UUID(), at: day, duration: 9 * 3_600), .init(id: UUID(), at: day, duration: 20 * 60)
        ]
        facts.records.moods = [.init(id: UUID(), day: day, mood: .tired)]
        facts.unfinished = (0..<6).map { task("Open \($0)") }
        let input = WeekBriefingInput(
            facts: facts, goals: [read: 7, walk: 3], movedToNextWeek: 4, weekStart: at(0, day: 22), calendar: calendar
        )
        XCTAssertEqual(
            texts(BriefingBuilder.week(input, calendar: calendar)),
            texts(BriefingBuilder.week(BriefingFixture.week, calendar: calendar))
        )
    }

    func testAWeekAsksForItsGoalOrItsScheduledDays() {
        func goal(_ cadence: HabitCadenceDraft, _ target: HabitTarget? = nil) -> Int? {
            WeekBriefingInput.goal(of: HabitLibraryRow(
                habitID: UUID(), title: "Walk", kind: .positive, trackingMode: .dailyCheckIn, cadence: cadence,
                lifeAreaID: nil, lifeAreaName: "Life", isPaused: false, isArchived: false, currentStreak: 0, bestStreak: 0,
                targetConfig: target.map { HabitTargetConfig(target: $0) }
            ))
        }
        XCTAssertEqual(goal(.daily()), 7)
        XCTAssertEqual(goal(.weekly(daysOfWeek: [2, 4, 6])), 3)
        XCTAssertNil(goal(.interval(days: 3)))
        XCTAssertEqual(goal(.daily(), .quota(count: 3, period: .week)), 3)
        XCTAssertNil(goal(.daily(), .quota(count: 10, period: .month)))
    }

    func testCatchUpNamesTheHabitTheCardNames() {
        let long = HabitStreakFixture.reading(count: 24, missed: [1, 2, 3])
        let short = HabitStreakFixture.reading(count: 15, missed: [1, 2, 3])
        let input = CatchUpBriefingInput(
            tasks: [task("Old report", plannedFor: at(0, day: 21)), task("Pay rent", due: at(18))],
            streaks: [short, long], daysAway: 7, now: at(8), calendar: calendar
        )
        XCTAssertEqual(input.olderCount, 1)
        XCTAssertEqual(input.oldestDays, 9)
        XCTAssertEqual(input.plannedToday, 1)
        XCTAssertEqual(input.reconnect?.habitID, long.habitID)
        XCTAssertEqual(input.reconnect?.offer, long.reconnectOffer)
    }

    func testFreeTimeEndsAtSomethingBooked() {
        func plan(until end: Date) -> PlanDaySnapshot {
            PlanDaySnapshot(
                workingIntervals: [DateInterval(start: at(9), end: at(17))],
                day: PlanningDay(date: at(0), timeZone: calendar.timeZone, calendar: calendar),
                capacity: CapacityBudgetService.calculate(
                    workingIntervals: [], fixedCalendarCommitments: [], internalFixedBlocks: [], userBuffer: 0, plannedEstimates: []
                ),
                commitments: [], freeWindows: [FreeWindow(startAt: at(13), endAt: end)],
                blocks: [], plannedTasks: [], unscheduledTasks: [], generatedAt: at(14)
            )
        }
        XCTAssertEqual(BriefingSource.freeUntil(in: plan(until: at(15)), now: at(14)), at(15))
        XCTAssertNil(BriefingSource.freeUntil(in: plan(until: at(17)), now: at(14)), "The working day’s end is not booked")
        XCTAssertNil(BriefingSource.freeUntil(in: plan(until: at(15)), now: at(16)))
    }
}

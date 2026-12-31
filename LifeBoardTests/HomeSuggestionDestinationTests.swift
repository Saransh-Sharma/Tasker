import XCTest
@testable import LifeBoard

/// Every suggestion Home can make, with the screen a tap must land on. A
/// candidate missing its route, or still pointing at an old root, fails here.
@MainActor
final class HomeSuggestionDestinationTests: XCTestCase {
    private struct Expected {
        let candidate: HomeContextCandidate?
        let destination: Destination
        let route: AppRoute?
    }

    func testEachSuggestionOpensItsOwnScreen() async throws {
        let (track, phaseII) = try await TrackTestRepository.makePair()
        let calendar = Calendar.current
        let week = try XCTUnwrap(calendar.dateInterval(of: .weekOfYear, for: Date()))
        // The last evening of the week: every time-gated suggestion is due.
        let now = try XCTUnwrap(calendar.date(byAdding: .hour, value: -6, to: week.end))
        let context = HomeContextCandidateContext(date: now, refreshBoundary: .explicitRefresh)

        let lastYear = try XCTUnwrap(calendar.date(byAdding: .year, value: -1, to: now))
        let earlierThisWeek = try XCTUnwrap(calendar.date(byAdding: .day, value: -2, to: now))
        let memoryID = UUID()
        try await phaseII.saveJournalDay(.init(id: memoryID, day: lastYear))
        try await phaseII.saveJournalDay(.init(day: earlierThisWeek))
        try await phaseII.saveFastingSession(.init(startedAt: now.addingTimeInterval(-3_600)))

        let goal = GoalDefinition(title: "Read more", type: .count, targetDate: now)
        try await track.saveGoal(goal)
        let routine = RoutineDefinition(title: "Evening reset", steps: [])
        try await track.saveRoutine(routine)
        try await track.saveRoutineSchedule(.init(routineID: routine.id, weekdays: Set(1...7)))
        let moment = try LifeMoment(
            title: "Trip", kind: .countdown, eventDate: now.addingTimeInterval(86_400), permitsHomeDisplay: true
        )

        let journal = await JournalHomeContextCandidateSource(repository: phaseII).candidates(context: context)
        let reflection = await WeeklyReflectionHomeContextCandidateSource(repository: phaseII).candidates(context: context)
        let memory = await JournalMemoryHomeContextCandidateSource(repository: phaseII).candidates(context: context)
        let fast = await FastingHomeContextCandidateSource(
            repository: FastingRepositoryAdapter(repository: phaseII)
        ).candidates(context: context)
        let goals = await GoalHomeContextCandidateSource(repository: track).candidates(context: context)
        let routines = await RoutineHomeContextCandidateSource(repository: track).candidates(context: context)
        let moments = await LifeMomentContextCandidateSource(
            repository: InMemoryLifeMomentRepository(values: [moment])
        ).candidates(context: context)

        let task = PlanningTaskSummary(id: UUID(), title: "Write spec", metadata: .init(taskID: UUID()))
        let event = CalendarCommitment(
            id: "event-1", calendarID: "work", title: "Review", startAt: now, endAt: now.addingTimeInterval(3_600), isAllDay: false
        )
        typealias Planning = PlanningHomeContextCandidateSource

        try assertOpens([
            "evening journal": Expected(candidate: journal.first, destination: .journal, route: nil),
            "weekly reflection": Expected(candidate: reflection.first, destination: .journal, route: .weeklyReflection(week.start)),
            "journal memory": Expected(candidate: memory.first, destination: .journal, route: .journalDay(memoryID)),
            "active fast": Expected(candidate: fast.first, destination: .track, route: .fasting),
            "goal": Expected(candidate: goals.first, destination: .track, route: .goal(goal.id)),
            "routine": Expected(candidate: routines.first, destination: .track, route: .routine(routine.id)),
            "life moment": Expected(candidate: moments.first, destination: .track, route: .lifeMoments(.moment(moment.id))),
            "next event": Expected(candidate: Planning.commitmentCandidate(event, now: now), destination: .plan, route: .planDay),
            "carried task": Expected(candidate: Planning.carryCandidate(task, now: now), destination: .plan, route: .taskDetail(task.id)),
            "earlier tasks": Expected(
                candidate: Planning.earlierTasksCandidate(count: 3, now: now),
                destination: .plan, route: .weeklyPlanningWorkspace(.overdue)
            )
        ])
    }

    /// The hero travels as a candidate for a dose, and for anything in Low Energy.
    func testHeroSuggestionsOpenWhatTheHeroNames() throws {
        let id = UUID()
        try assertOpens([
            "dose": hero(.safetySensitiveCare, id, .track, .careLibrary),
            "routine": hero(.timedRoutine, id, .track, .routine(id)),
            "focus session": hero(.activeFocus, id, .plan, .focusSession(id)),
            "event": hero(.fixedCommitment, nil, .plan, .planDay),
            "must do": hero(.urgentPlannedWork, id, .plan, .taskDetail(id)),
            "task": hero(.generalFocus, id, .plan, .taskDetail(id)),
            "nothing picked": hero(.generalFocus, nil, .plan, nil)
        ])
    }

    func testLowEnergyStepKeepsItsSourceRoute() throws {
        let id = UUID()
        let source = try XCTUnwrap(hero(.generalFocus, id, .plan, .taskDetail(id)).candidate)
        let reduced = HomeContextCandidateDerivation.lowEnergyCandidates(from: [source], now: Date())
        try assertOpens([
            "small step": Expected(candidate: reduced.first, destination: .plan, route: .taskDetail(id)),
            // Water, food and medication share Track's root, not one screen.
            "care check-in": Expected(candidate: reduced.last, destination: .track, route: nil)
        ])
    }

    private func hero(
        _ priority: AdaptiveHeroPriority, _ sourceID: UUID?, _ destination: Destination, _ route: AppRoute?
    ) -> Expected {
        let store = HomeLifeOSProjectionStore(planningRepository: nil, trackRepository: nil, phaseIIRepository: nil)
        store.heroSnapshot = AdaptiveHeroSnapshot(
            id: "hero", priority: priority, title: "Hero", primaryActionTitle: "Open", sourceID: sourceID
        )
        let candidates = HomeContextCandidateDerivation.homeContextCandidates(
            lifeOSStore: store, lowEnergy: true, now: Date()
        )
        return Expected(candidate: candidates.first, destination: destination, route: route)
    }

    private func assertOpens(_ table: [String: Expected], line: UInt = #line) throws {
        for (name, expected) in table {
            let candidate = try XCTUnwrap(expected.candidate, "\(name) was not suggested", line: line)
            XCTAssertEqual(candidate.route, expected.route, name, line: line)

            let suite = "HomeSuggestionDestinationTests.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let router = AppRouter(defaults: defaults)
            HomeSuggestionOpener.open(candidate: candidate, router: router)
            XCTAssertEqual(router.selectedDestination, expected.destination, name, line: line)
        }
    }
}

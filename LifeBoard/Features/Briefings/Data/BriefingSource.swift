import Foundation
import LifeBoardContracts
import LifeBoardDomain

/// Gathers what a briefing says from the readers its screens already use. It
/// counts nothing itself.
///
/// A plan that cannot be read throws, so a briefing never says "Nothing
/// planned" for a day it could not see. A smaller part that cannot be read
/// only leaves its line out.
struct BriefingSource: Sendable {
    struct Unreadable: Error {}

    let planning: CoreDataPlanningRepository
    let completions: any DayCloseCompletionReading
    let habits: any HabitRuntimeReadRepositoryProtocol
    let streaks: HabitRunReader
    let week: any WeeklyFlowRepository
    /// The day as Home reads it: plan, focus, due doses and routines.
    let home: HomeProjectionReader
    /// The store behind Close the day, for the evening's counts.
    let closeStore: @MainActor @Sendable (PlanningDay) -> DayCloseStore
    /// Whether Home may show this dose now. Off unless the shell says so.
    var showsDose: @Sendable (UUID) -> Bool = { _ in false }
    /// Days without the app before this visit; `nil` when nobody noted them.
    var daysAway: @Sendable () -> Int? = { nil }
    var weekStartsOn: @Sendable () -> Weekday = { WorkspacePreferencesStore.shared.load().weekStartsOn }
    var calendar: Calendar = .current

    func briefing(_ kind: BriefingKind, now: Date = Date()) async throws -> Briefing {
        switch kind {
        case .morning: BriefingBuilder.morning(try await morning(now: now), calendar: calendar)
        case .night: BriefingBuilder.night(try await night(now: now), calendar: calendar)
        case .now: BriefingBuilder.now(try await current(now: now), calendar: calendar)
        case .week: BriefingBuilder.week(try await weekInput(now: now), calendar: calendar)
        case .catchUp: BriefingBuilder.catchUp(try await catchUp(now: now), calendar: calendar)
        }
    }

    // MARK: Morning

    private func morning(now: Date) async throws -> MorningBriefingInput {
        let tasks = try await planning.fetchOpenPlanningTasks()
        return MorningBriefingInput(
            tasks: tasks,
            events: await events(on: now),
            habits: await habitsDue(on: now),
            now: now,
            calendar: calendar
        )
    }

    // MARK: Night

    /// Closing at 1 AM is about the day that just ended.
    @MainActor
    private func night(now: Date) async throws -> NightBriefingInput {
        let day = calendar.startOfDay(for: RitualWindow.day(for: now, calendar: calendar))
        let store = closeStore(PlanningDay(date: day, timeZone: calendar.timeZone, calendar: calendar))
        await store.load()
        if case .failed = store.loadState { throw Unreadable() }

        let tasks = try await planning.fetchOpenPlanningTasks()
        var input = NightBriefingInput(day: day)
        input.tasks = store.taskFacts
        input.focusMinutes = store.ribbon?.summary.focusedMinutes
        input.habits = await DayHabitTallyReader(repository: habits).tally(on: day, calendar: calendar)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: day) else { return input }
        input.movedToTomorrow = movedToTomorrow(in: store, tasks: tasks, tomorrow: tomorrow)
        input.tomorrowStartsAt = BriefingAgenda.timed(
            tasks: tasks, events: await events(on: tomorrow), on: tomorrow, from: tomorrow, calendar: calendar
        ).first?.startAt
        return input
    }

    /// Of the tasks the header counts as moved, the ones now on tomorrow's
    /// list, with tonight's choices that are not saved yet.
    @MainActor
    private func movedToTomorrow(in store: DayCloseStore, tasks: [PlanningTaskSummary], tomorrow: Date) -> Int {
        let listed = Set(TodaysOpenTasks.all(in: tasks, on: tomorrow, calendar: calendar).map(\.id))
        let saved = store.evening.movedEarlier.union(store.appliedReceipt?.movedTaskIDs ?? [])
        let chosen = store.appliedReceipt == nil ? store.decisions.filter { $0.value == .tomorrow }.map(\.key) : []
        return saved.intersection(listed).union(chosen).count
    }

    // MARK: Now

    private func current(now: Date) async throws -> NowBriefingInput {
        let read = await home.read(now: now)
        guard read.planFailed == false, let tasks = read.tasks else { throw Unreadable() }
        let session = read.focus.flatMap { $0.state == .ended ? nil : $0 }
        let timeUp = await isTimeUp(of: session)
        let pool = NowTaskPool.today(in: tasks, now: now, calendar: calendar)
        let finished = await finishedCount(on: now)
        let doses = (read.track?.unresolvedMedicationEvents ?? [])
            .filter { ($0.status == .unresolved || $0.scheduledAt <= now) && showsDose($0.id) }
            .map { NowSelector.Dose(id: $0.id, scheduledAt: $0.scheduledAt) }

        // The same input Home's Now card is chosen from.
        let choice = NowSelector.select(
            .init(
                focus: session.map { .init(sessionID: $0.id, taskID: $0.taskID, hasEnded: timeUp) },
                events: (read.plan?.commitments ?? []).map {
                    .init(id: $0.id, title: $0.title, startAt: $0.startAt, endAt: $0.endAt)
                },
                doses: doses,
                permitsSensitiveContent: doses.isEmpty == false,
                tasks: pool.ready,
                routines: (read.track?.dueRoutines ?? []).map { .init(id: $0.id, title: $0.title) },
                heldTaskCount: pool.heldCount,
                finishedCount: finished,
                inboxCount: read.plan?.unscheduledTasks.count ?? 0
            ),
            now: now,
            calendar: calendar
        )

        var input = NowBriefingInput(now: now, choice: choice)
        input.focusTitle = session.flatMap { session in tasks.first { $0.id == session.taskID }?.title }
        input.focus = session.map { NowBriefingInput.FocusProgress($0, hasEnded: timeUp, now: now) }
        if case .task(let task) = choice {
            input.taskMinutes = tasks.first { $0.id == task.id }?.estimatedDuration.map { Int(($0 / 60).rounded()) }
        }
        if case .dose(let dose) = choice {
            input.doseCount = doses.filter { $0.scheduledAt == dose.scheduledAt }.count
        }
        input.agenda = BriefingAgenda.timed(
            tasks: tasks, events: await events(on: now), on: now, from: now, calendar: calendar
        ).filter { $0.startAt != now }
        input.freeUntil = read.plan.flatMap { Self.freeUntil(in: $0, now: now) }
        return input
    }

    /// The end of the open time Plan draws around now. Where the working day
    /// ends nothing is booked, so that end is not one.
    static func freeUntil(in plan: PlanDaySnapshot, now: Date) -> Date? {
        guard let window = plan.freeWindows.first(where: { $0.startAt <= now && $0.endAt > now }),
              plan.workingIntervals.contains(where: { $0.end == window.endAt }) == false else { return nil }
        return window.endAt
    }

    /// Only the companion can tell a finished session from a Pomodoro break.
    private func isTimeUp(of session: FocusSessionV2?) async -> Bool {
        guard let session, session.isTimeUp else { return false }
        let companion = try? await FocusSessionCompanionStore.shared.companion(sessionID: session.id)
        return session.isTimeUp(companion: companion)
    }

    private func finishedCount(on now: Date) async -> Int {
        guard let day = calendar.dateInterval(of: .day, for: now) else { return 0 }
        return (try? await completions.completions(on: day))?.count ?? 0
    }

    // MARK: Week

    private func weekInput(now: Date) async throws -> WeekBriefingInput {
        let weeks = WeeklyFlowWeeks.resolve(now: now, weekStartsOn: weekStartsOn(), calendar: calendar)
        let facts = try await week.facts(for: weeks)
        return WeekBriefingInput(
            facts: facts,
            goals: await weeklyGoals(),
            movedToNextWeek: try await movedToNextWeek(weeks),
            weekStart: weeks.reviewed.start,
            calendar: calendar
        )
    }

    /// Only habits to build. The name of a habit being quit is not read out.
    private func weeklyGoals() async -> [UUID: Int?] {
        let repository = habits
        let rows: [HabitLibraryRow] = (try? await withCheckedThrowingContinuation { continuation in
            repository.fetchHabitLibrary(includeArchived: false) { continuation.resume(with: $0) }
        }) ?? []
        let named = rows.filter { $0.kind == .positive }
        return Dictionary(named.map { ($0.habitID, WeekBriefingInput.goal(of: $0)) }, uniquingKeysWith: { first, _ in first })
    }

    /// Tasks that left a day of the week and are on a day of the next one, by
    /// the rule Close the day counts its moves with.
    private func movedToNextWeek(_ weeks: WeeklyFlowWeeks) async throws -> Int {
        let tasks = try await planning.fetchOpenPlanningTasks()
        let planned = Set(tasks.filter { task in
            let day = PlanDayProjectionInputs.effectivePlanningDay(for: task, calendar: calendar)?.startDate(calendar: calendar)
            return day.map { $0 >= weeks.planned.start && $0 < weeks.planned.end } == true
        }.map(\.id))
        guard planned.isEmpty == false else { return 0 }
        let days = (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: weeks.reviewed.start).map {
                PlanningDay(date: $0, timeZone: calendar.timeZone, calendar: calendar)
            }
        }
        let records = (try? await planning.fetchMutationReceipts(since: weeks.reviewed.start)) ?? []
        var moved: Set<UUID> = []
        for record in records where record.state == .applied {
            for day in days { moved.formUnion(record.receipt.taskIDsMoved(off: day, calendar: calendar)) }
        }
        return moved.intersection(planned).count
    }

    // MARK: Catch-up

    private func catchUp(now: Date) async throws -> CatchUpBriefingInput {
        let tasks = try await planning.fetchOpenPlanningTasks()
        return CatchUpBriefingInput(
            tasks: tasks, streaks: await activeStreaks(now: now), daysAway: daysAway(), now: now, calendar: calendar
        )
    }

    private func activeStreaks(now: Date) async -> [HabitStreakReading] {
        let repository = streaks.habitRepository
        let stored: [HabitDefinitionRecord] = (try? await withCheckedThrowingContinuation { continuation in
            repository.fetchAll { continuation.resume(with: $0) }
        }) ?? []
        let active = stored.filter { $0.isPaused == false && $0.archivedAt == nil }.map(\.id)
        guard active.isEmpty == false, let readings = try? await streaks.readings(for: active, now: now) else { return [] }
        return Array(readings.values)
    }

    // MARK: Shared

    private func events(on day: Date) async -> [CalendarCommitment] {
        guard let bounds = calendar.dateInterval(of: .day, for: day) else { return [] }
        return (try? await planning.fetchCommitments(from: bounds.start, to: bounds.end))?.commitments ?? []
    }

    private func habitsDue(on day: Date) async -> [HabitOccurrenceSummary] {
        let repository = habits
        return (try? await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<[HabitOccurrenceSummary], Error>) in
            repository.fetchAgendaHabits(for: day) { continuation.resume(with: $0) }
        }) ?? []
    }
}

extension BriefingSource {
    /// The app's own stores.
    init(
        coordinator: UseCaseCoordinator,
        planning: CoreDataPlanningRepository,
        moods: any PhaseIIRepository,
        friction: (any FrictionFindingRepositoryProtocol)?
    ) {
        let completions = TaskCompletionDayReader(tasks: coordinator.taskDefinitionRepository)
        self.init(
            planning: planning,
            completions: completions,
            habits: CoreDataHabitRuntimeReadRepository(container: planning.container),
            streaks: coordinator.recomputeHabitStreaks.runReader,
            week: StoredWeeklyFlowRepository(
                coordinator: coordinator, planning: planning, moods: moods, friction: friction
            ),
            home: HomeProjectionReader(
                planning: planning, track: CoreDataTrackFoundationRepository(container: planning.container),
                phaseII: moods, goalSamples: nil
            ),
            closeStore: { day in
                DayCloseStore(
                    reader: planning, completions: completions, calendarContext: planning,
                    scenarios: DefaultPlanningScenarioCoordinator(planning: planning, mutations: planning), day: day
                )
            }
        )
    }
}

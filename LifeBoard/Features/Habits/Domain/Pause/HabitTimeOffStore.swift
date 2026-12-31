import Foundation
import LifeBoardDomain

/// Which habits a pause or a day off is for.
enum HabitTimeOffScope: Hashable, Sendable {
    case habit(UUID)
    case all
}

/// What the time-off controls show.
struct HabitTimeOffStatus: Equatable, Sendable {
    /// For every habit: only the days all of them have off.
    var daysOff: Set<PlanningDay> = []
    /// For every habit: paused only when all of them are.
    var pause: HabitPauseState = .active
    /// The stored policy, when this is about one habit.
    var policy: HabitResiliencePolicy?
}

/// How many habits there are and how much time off they have, for one line.
struct HabitTimeOffSummary: Equatable, Sendable {
    var habits = 0
    var paused = 0
    /// Dates from today on that at least one habit has off.
    var daysOff = 0
}

/// A pause or a resume that was saved, and how to take it back.
struct HabitPauseReceipt: Identifiable, Equatable, Sendable {
    struct Change: Equatable, Sendable {
        let habitID: UUID
        /// As they were before.
        let isPaused: Bool
        let vacations: [HabitVacationRange]
        var expectedPaused: Bool?
        var expectedVacations: [HabitVacationRange]?
    }

    let id: UUID
    let message: String
    let changes: [Change]

    init(id: UUID = UUID(), message: String, changes: [Change]) {
        self.id = id
        self.message = message
        self.changes = changes
    }
}

extension HabitDaysOffWriter {
    /// Adds and takes away days for habits that are already saved. Days are
    /// matched by date, so one picked in another time zone goes too.
    func change(adding added: Set<PlanningDay>, removing removed: Set<PlanningDay>, for habitIDs: [UUID]) async throws {
        guard added.isEmpty == false || removed.isEmpty == false else { return }
        let stored = try await storedPolicies()
        for habitID in habitIDs {
            var policy = stored[habitID] ?? HabitResiliencePolicy(habitID: habitID)
            let dates = Set(removed.map(HabitCalendarDate.init)).union(added.map(HabitCalendarDate.init))
            policy.offDays = policy.offDays.filter { dates.contains(HabitCalendarDate($0)) == false }.union(added)
            policy.updatedAt = Date()
            try await repository.saveHabitResiliencePolicy(policy)
        }
    }

    /// The newest policy of each habit: two devices can each have made one.
    func storedPolicies() async throws -> [UUID: HabitResiliencePolicy] {
        Dictionary(try await repository.fetchHabitResiliencePolicies().map { ($0.habitID, $0) }) { old, new in
            old.updatedAt > new.updatedAt ? old : new
        }
    }
}

/// A day without the time zone it was picked in.
struct HabitCalendarDate: Hashable, Sendable {
    let year: Int, month: Int, day: Int

    init(_ day: PlanningDay) {
        year = day.year
        month = day.month
        self.day = day.day
    }

    func start(in calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: day))
    }
}

/// Pauses and days off for one habit or all of them. A pause with an end is a
/// vacation, one without is the habit's own paused flag; nothing new is stored.
struct HabitTimeOffStore: Sendable {
    let habits: HabitRepositoryProtocol
    let daysOff: HabitDaysOffWriter
    let pauseHabit: PauseHabitUseCase
    let recount: RecomputeHabitStreaksUseCase

    private struct Habit {
        let id: UUID
        let title: String
        let isPaused: Bool
        let policy: HabitResiliencePolicy?
        let state: HabitPauseState
    }

    func status(of scope: HabitTimeOffScope, now: Date = Date(), calendar: Calendar = .current) async throws -> HabitTimeOffStatus {
        let found = try await load(scope, now: now, calendar: calendar)
        guard let first = found.first else { return HabitTimeOffStatus() }
        let shared = found.dropFirst().reduce(into: first.policy?.offDays ?? []) { days, habit in
            let dates = Set((habit.policy?.offDays ?? []).map(HabitCalendarDate.init))
            days = days.filter { dates.contains(HabitCalendarDate($0)) }
        }
        let allPaused = found.allSatisfy { $0.state != .active }
        return HabitTimeOffStatus(
            daysOff: shared, pause: allPaused ? first.state : .active, policy: scope == .all ? nil : first.policy
        )
    }

    /// Every habit's pause, for lists.
    func pauses(now: Date = Date(), calendar: Calendar = .current) async throws -> [UUID: HabitPauseState] {
        Dictionary(try await load(.all, now: now, calendar: calendar).map { ($0.id, $0.state) }) { first, _ in first }
    }

    func summary(now: Date = Date(), calendar: Calendar = .current) async throws -> HabitTimeOffSummary {
        let habits = try await load(.all, now: now, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        let ahead = Set(habits.flatMap { $0.policy?.offDays ?? [] }.map(HabitCalendarDate.init)).filter { day in
            day.start(in: calendar).map { $0 >= today } ?? false
        }
        return HabitTimeOffSummary(
            habits: habits.count, paused: habits.filter { $0.state != .active }.count, daysOff: ahead.count
        )
    }

    func changeDaysOff(adding added: Set<PlanningDay>, removing removed: Set<PlanningDay>, for scope: HabitTimeOffScope) async throws {
        let ids = try await load(scope, now: Date(), calendar: .current).map(\.id)
        try await daysOff.change(adding: added, removing: removed, for: ids)
        await finish(ids)
    }

    /// Nil when nothing in `scope` was active, or the length has no day left.
    func pause(
        _ scope: HabitTimeOffScope, for length: HabitPauseLength, now: Date = Date(), calendar: Calendar = .current
    ) async throws -> HabitPauseReceipt? {
        let vacation = length.vacation(from: now, calendar: calendar)
        guard length == .untilResumed || vacation != nil else { return nil }
        let active = try await load(scope, now: now, calendar: calendar).filter { $0.state == .active }
        let changes = try await apply(to: active) { habit in
            guard let vacation else {
                try await setPaused(habit.id, true)
                return (true, habit.policy?.vacationRanges ?? [])
            }
            var policy = habit.policy ?? HabitResiliencePolicy(habitID: habit.id)
            // Its own identity on every habit.
            policy.vacationRanges.append(HabitVacationRange(
                startDay: vacation.startDay, endDay: vacation.endDay, label: vacation.label
            ))
            try await save(policy)
            return (habit.isPaused, policy.vacationRanges)
        }
        guard changes.isEmpty == false else { return nil }
        let name = Self.name(active)
        let day = length.resumeDate(from: now, calendar: calendar).map { HabitPauseState.day($0, calendar: calendar) }
        return HabitPauseReceipt(
            message: day.map { String(localized: "\(name) paused until \($0)") } ?? String(localized: "\(name) paused"),
            changes: changes
        )
    }

    /// Nil when nothing in `scope` was paused.
    func resume(
        _ scope: HabitTimeOffScope, now: Date = Date(), calendar: Calendar = .current
    ) async throws -> HabitPauseReceipt? {
        let paused = try await load(scope, now: now, calendar: calendar).filter { $0.state != .active }
        let changes = try await apply(to: paused) { habit in
            var ranges = habit.policy?.vacationRanges ?? []
            if var policy = habit.policy, policy.resumeDate(after: now, calendar: calendar) != nil {
                policy.endVacation(on: now, calendar: calendar)
                ranges = policy.vacationRanges
                try await save(policy)
            }
            if habit.isPaused { try await setPaused(habit.id, false) }
            return (false, ranges)
        }
        guard changes.isEmpty == false else { return nil }
        return HabitPauseReceipt(message: String(localized: "\(Self.name(paused)) resumed"), changes: changes)
    }

    /// Puts every habit back as it was.
    func undo(_ receipt: HabitPauseReceipt) async throws {
        let restored = try await restore(receipt.changes, checkingReceipt: true)
        await finish(restored)
    }

    // MARK: Steps

    /// All or nothing: when one habit does not save, the earlier ones go back.
    private func apply(to habits: [Habit], _ change: (Habit) async throws -> (Bool, [HabitVacationRange])) async throws -> [HabitPauseReceipt.Change] {
        var done: [HabitPauseReceipt.Change] = []
        for habit in habits {
            done.append(.init(habitID: habit.id, isPaused: habit.isPaused, vacations: habit.policy?.vacationRanges ?? []))
            do {
                let after = try await change(habit)
                let index = done.count - 1
                done[index].expectedPaused = after.0
                done[index].expectedVacations = after.1
            } catch {
                _ = try? await restore(done)
                throw error
            }
        }
        await finish(done.map(\.habitID))
        return done
    }

    private func restore(_ changes: [HabitPauseReceipt.Change], checkingReceipt: Bool = false) async throws -> [UUID] {
        var restored: [UUID] = []
        let policies = try await daysOff.storedPolicies()
        let paused = Dictionary(try await all().map { ($0.id, $0.isPaused) }) { first, _ in first }
        for change in changes {
            if checkingReceipt {
                // A later pause or resume owns this habit now. Preserve that
                // change, while still allowing independent edits to days off.
                guard let current = paused[change.habitID],
                      change.expectedPaused.map({ $0 == current }) ?? true,
                      change.expectedVacations.map({ $0 == (policies[change.habitID]?.vacationRanges ?? []) }) ?? true
                else { continue }
            }
            restored.append(change.habitID)
            if var policy = policies[change.habitID], policy.vacationRanges != change.vacations {
                policy.vacationRanges = change.vacations
                try await save(policy)
            }
            if let isPaused = paused[change.habitID], isPaused != change.isPaused {
                try await setPaused(change.habitID, change.isPaused)
            }
        }
        return restored
    }

    private func save(_ policy: HabitResiliencePolicy) async throws {
        var policy = policy
        policy.updatedAt = Date()
        try await daysOff.repository.saveHabitResiliencePolicy(policy)
    }

    /// Days off are part of the streak rule, so it is counted again. The change
    /// itself is saved by now: a failed recount is caught up by the next one.
    /// The notification also schedules the reminders again.
    private func finish(_ habitIDs: [UUID]) async {
        guard habitIDs.isEmpty == false else { return }
        _ = try? await value { recount.execute(habitIDs: habitIDs, completion: $0) }
        TaskNotificationDispatcher.postOnMain(name: .homeHabitMutation, object: nil)
    }

    private func setPaused(_ habitID: UUID, _ isPaused: Bool) async throws {
        _ = try await value { pauseHabit.execute(id: habitID, isPaused: isPaused, completion: $0) }
    }

    private func all() async throws -> [HabitDefinitionRecord] {
        try await value { habits.fetchAll(completion: $0) }.filter { $0.isArchived == false }
    }

    private func load(_ scope: HabitTimeOffScope, now: Date, calendar: Calendar) async throws -> [Habit] {
        let policies = try await daysOff.storedPolicies()
        return try await all()
            .filter { habit in
                switch scope {
                case .habit(let id): habit.id == id
                case .all: true
                }
            }
            .map { habit in
                let policy = policies[habit.id]
                return Habit(
                    id: habit.id, title: habit.title, isPaused: habit.isPaused, policy: policy,
                    state: HabitPauseState(isPaused: habit.isPaused, policy: policy, now: now, calendar: calendar)
                )
            }
    }

    private static func name(_ habits: [Habit]) -> String {
        habits.count == 1 ? habits[0].title : String(localized: "\(habits.count) habits")
    }

    private func value<T: Sendable>(
        _ start: (@escaping @Sendable (Result<T, Error>) -> Void) -> Void
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            start { continuation.resume(with: $0) }
        }
    }
}

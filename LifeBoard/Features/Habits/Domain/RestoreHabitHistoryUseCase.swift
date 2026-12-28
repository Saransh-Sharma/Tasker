import Foundation
import LifeBoardDomain

/// Works out which deleted habit days can be put back.
///
/// Upkeep deleted resolved habit days after 90 days. Each completion also left
/// a line in this device's check-in log, which upkeep never touched, so the
/// days can be rebuilt from it. Nothing already stored is changed.
enum HabitHistoryRecovery {
    /// Days with more completions than undos, as "yyyy-MM-dd".
    static func completedDays(keys: [String], habitID: UUID) -> Set<String> {
        var net: [String: Int] = [:]
        for key in keys {
            let parts = key.split(separator: ":")
            guard parts.count >= 3, parts[1] == habitID.uuidString else { continue }
            switch parts[0] {
            case "habit_positive_complete", "habit_negative_success": net[String(parts[2]), default: 0] += 1
            case "habit_positive_complete_undo", "habit_negative_success_undo": net[String(parts[2]), default: 0] -= 1
            default: continue
            }
        }
        return Set(net.filter { $0.value > 0 }.keys)
    }

    /// The days to add for one habit, oldest first.
    ///
    /// A scheduled day between restored ones with no completion comes back as
    /// not done. Leaving it out would join two runs and claim days nobody did.
    static func occurrences(
        for habit: HabitDefinitionRecord,
        template: ScheduleTemplateDefinition,
        rules: [ScheduleRuleDefinition],
        completedDays: Set<String>,
        existing: [OccurrenceDefinition],
        now: Date,
        calendar baseCalendar: Calendar = .current
    ) -> [OccurrenceDefinition] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = template.timezoneID.flatMap(TimeZone.init(identifier:)) ?? baseCalendar.timeZone
        let today = calendar.startOfDay(for: now)
        let done = Set(completedDays.compactMap { date(from: $0, calendar: calendar) }).filter { $0 < today }
        guard let first = done.min(), let last = done.max() else { return [] }
        let kept = Set(existing.map { calendar.startOfDay(for: HabitRuntimeSupport.occurrenceDate($0)) })
        let cadence = HabitRuntimeSupport.cadence(from: template, rules: rules)
        let restoresGaps = marksGaps(for: habit, cadence: cadence)
        let gapEnd = min(last, kept.min() ?? last)

        var restored: [OccurrenceDefinition] = []
        var day = first
        while day <= last {
            defer { day = calendar.date(byAdding: .day, value: 1, to: day) ?? .distantFuture }
            guard kept.contains(day) == false else { continue }
            let isDone = done.contains(day)
            let isGap = restoresGaps && day < gapEnd
                && HabitBoardPresentationBuilder.shouldOccur(on: day, cadence: cadence, calendar: calendar)
            guard isDone || isGap else { continue }
            restored.append(occurrence(for: habit, template: template, rules: rules, day: day, state: isDone ? .completed : .missed, now: now))
        }
        return restored
    }

    /// Weekly goals have no missed days, and an every-few-days schedule cannot
    /// be replayed reliably, so only their completions come back.
    private static func marksGaps(for habit: HabitDefinitionRecord, cadence: HabitCadenceDraft) -> Bool {
        if case let .quota(_, period) = habit.targetConfig?.effectiveTarget, period != .day { return false }
        if case .interval = cadence { return false }
        return true
    }

    private static func occurrence(
        for habit: HabitDefinitionRecord,
        template: ScheduleTemplateDefinition,
        rules: [ScheduleRuleDefinition],
        day: Date,
        state: OccurrenceState,
        now: Date
    ) -> OccurrenceDefinition {
        let made = ResolveHabitOccurrenceUseCase.makeMaterializedOccurrence(
            habitID: habit.id, template: template, rules: rules, date: day
        )
        return OccurrenceDefinition(
            // The same day restored on two devices is one record, not two.
            id: UUIDGenerator().generateDeterministic(from: made.occurrenceKey),
            occurrenceKey: made.occurrenceKey,
            scheduleTemplateID: made.scheduleTemplateID,
            sourceType: .habit,
            sourceID: habit.id,
            scheduledAt: made.scheduledAt,
            dueAt: made.dueAt,
            state: state,
            isGenerated: true,
            generationWindow: "restored_history",
            createdAt: now,
            updatedAt: now
        )
    }

    private static func date(from key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
            .map(calendar.startOfDay(for:))
    }
}

/// Puts back habit days that upkeep deleted. Safe to run again: days that are
/// already stored are skipped.
public final class RestoreHabitHistoryUseCase: @unchecked Sendable {
    private let habitRepository: HabitRepositoryProtocol
    private let scheduleRepository: ScheduleRepositoryProtocol
    private let occurrenceRepository: OccurrenceRepositoryProtocol
    private let checkInLog: GamificationRepositoryProtocol

    public init(
        habitRepository: HabitRepositoryProtocol,
        scheduleRepository: ScheduleRepositoryProtocol,
        occurrenceRepository: OccurrenceRepositoryProtocol,
        checkInLog: GamificationRepositoryProtocol
    ) {
        self.habitRepository = habitRepository
        self.scheduleRepository = scheduleRepository
        self.occurrenceRepository = occurrenceRepository
        self.checkInLog = checkInLog
    }

    /// - Returns: how many days were put back.
    @discardableResult
    public func execute(now: Date = Date()) async throws -> Int {
        let habits = try await value { habitRepository.fetchAll(completion: $0) }
        let templates = try await value { scheduleRepository.fetchTemplates(completion: $0) }
        let keys = try await value { (done: @escaping @Sendable (Result<[XPEventDefinition], Error>) -> Void) in
            checkInLog.fetchXPEvents(completion: done)
        }.map(\.idempotencyKey).filter { $0.hasPrefix("habit_") }
        guard keys.isEmpty == false else { return 0 }
        let stored = try await value { occurrenceRepository.fetchInRange(start: .distantPast, end: now, completion: $0) }
        let byHabit = Dictionary(grouping: stored.filter { $0.sourceType == .habit }, by: \.sourceID)

        var restored: [OccurrenceDefinition] = []
        for habit in habits {
            guard let template = templates.first(where: { $0.sourceType == .habit && $0.sourceID == habit.id }) else { continue }
            let days = HabitHistoryRecovery.completedDays(keys: keys, habitID: habit.id)
            guard days.isEmpty == false else { continue }
            restored += HabitHistoryRecovery.occurrences(
                for: habit,
                template: template,
                rules: try await value { scheduleRepository.fetchRules(templateID: template.id, completion: $0) },
                completedDays: days,
                existing: byHabit[habit.id] ?? [],
                now: now
            )
        }
        guard restored.isEmpty == false else { return 0 }
        let additions = restored
        try await value { occurrenceRepository.saveOccurrences(additions, completion: $0) }
        return additions.count
    }

    private func value<T: Sendable>(
        _ start: (@escaping @Sendable (Result<T, Error>) -> Void) -> Void
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            start { continuation.resume(with: $0) }
        }
    }
}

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

    /// The days to add for one habit, oldest first: completions only.
    ///
    /// A day without one may have been missed, paused, or done on another
    /// device whose log this one cannot see, so nothing is written for it. The
    /// restored day notes how many scheduled days beside it are unaccounted
    /// for, and the streak rule reads those as not done unless another
    /// device fills them in.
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
        let kept = Set(existing.map { calendar.startOfDay(for: HabitRuntimeSupport.occurrenceDate($0)) })
        let days = Set(completedDays.compactMap { date(from: $0, calendar: calendar) })
            .filter { $0 < today && kept.contains($0) == false }
            .sorted()
        let cadence = HabitRuntimeSupport.cadence(from: template, rules: rules)
        let notesGaps = marksGaps(for: habit, cadence: cadence)
        func unaccounted(from start: Date, to end: Date) -> Int {
            guard notesGaps else { return 0 }
            var count = 0
            var day = calendar.date(byAdding: .day, value: 1, to: start) ?? end
            while day < end {
                if kept.contains(day) == false, HabitBoardPresentationBuilder.shouldOccur(on: day, cadence: cadence, calendar: calendar) { count += 1 }
                day = calendar.date(byAdding: .day, value: 1, to: day) ?? end
            }
            return count
        }
        let known = kept.union(days).sorted()
        return days.map { day in
            let index = known.firstIndex(of: day) ?? 0
            let before = index > 0 ? unaccounted(from: known[index - 1], to: day) : 0
            // Only a stored neighbour needs this side noted; a restored one notes its own.
            let next = index + 1 < known.count ? known[index + 1] : nil
            let after = next.map { kept.contains($0) ? unaccounted(from: day, to: $0) : 0 } ?? 0
            return occurrence(for: habit, template: template, rules: rules, day: day, gap: .init(before: before, after: after), now: now)
        }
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
        gap: RestoredHabitGap,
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
            state: .completed,
            isGenerated: true,
            generationWindow: gap.stored,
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

/// How many scheduled days beside a restored one have no record.
struct RestoredHabitGap: Equatable {
    var before = 0
    var after = 0

    private static let prefix = "restored_history"

    init(before: Int = 0, after: Int = 0) {
        self.before = before
        self.after = after
    }

    /// Nil for days that were not restored.
    init?(stored: String?) {
        guard let parts = stored?.split(separator: "|"), parts.first == Self.prefix[...] else { return nil }
        before = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
        after = parts.count > 2 ? Int(parts[2]) ?? 0 : 0
    }

    var stored: String { "\(Self.prefix)|\(before)|\(after)" }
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

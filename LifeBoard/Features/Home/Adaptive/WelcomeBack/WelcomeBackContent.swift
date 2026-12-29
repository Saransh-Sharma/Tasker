import Foundation
import LifeBoardDomain

/// What the welcome-back card has to say. `nil` means there is no card.
struct WelcomeBackContent: Equatable {
    var count = 0
    var oldestDays: Int?
    var easing: EasingBack?

    /// Nothing before the first load: the card used to be drawn as soon as the
    /// visit was noted, with a title and no count or buttons, and stayed that
    /// way when the load failed.
    static func make(
        hasLoadedTasks: Bool,
        isReturnDay: Bool,
        tasks: [PlanningTaskSummary],
        easing: EasingBack?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> WelcomeBackContent? {
        guard hasLoadedTasks else { return nil }
        let older = isReturnDay ? WelcomeBackPolicy.olderTasks(in: tasks, now: now, calendar: calendar) : []
        guard older.isEmpty == false || easing != nil else { return nil }
        return WelcomeBackContent(
            count: older.count,
            oldestDays: WelcomeBackPolicy.oldestDays(in: older, now: now, calendar: calendar),
            easing: easing
        )
    }

    var title: String? {
        guard count > 0 else { return nil }
        return count == 1 ? String(localized: "1 task from earlier") : String(localized: "\(count) tasks from earlier")
    }

    var fact: String? {
        guard count > 0, let days = oldestDays, days > 0 else { return nil }
        let age = days == 1 ? String(localized: "1 day old") : String(localized: "\(days) days old")
        return count == 1 ? age : String(localized: "Oldest is \(age)")
    }

    static func receipt(count: Int) -> String {
        count == 1 ? String(localized: "Moved to Someday") : String(localized: "Moved \(count) to Someday")
    }
}

/// "Read · 2 days in a row reconnects 14": the one habit line on the card, and
/// only when a streak can be had back.
enum WelcomeBackHabitLine {
    /// The longest streak on offer speaks for all of them.
    static func text(in readings: [HabitStreakReading]) -> String? {
        let offers = readings.compactMap { reading in
            reading.reconnectOffer.map { (reading: reading, streak: $0.previousStreak) }
        }
        let best = offers.min { lhs, rhs in
            lhs.streak == rhs.streak ? lhs.reading.title < rhs.reading.title : lhs.streak > rhs.streak
        }
        guard let reading = best?.reading,
              let fact = HabitFact.line(reading: reading, streak: reading.run.current) else { return nil }
        return "\(reading.title) · \(fact)"
    }

    static func load(from reader: HabitRunReader, now: Date = Date()) async throws -> String? {
        let habits: [HabitDefinitionRecord] = try await withCheckedThrowingContinuation { continuation in
            reader.habitRepository.fetchAll { continuation.resume(with: $0) }
        }
        let active = habits.filter { $0.isPaused == false && $0.archivedAt == nil }.map(\.id)
        guard active.isEmpty == false else { return nil }
        return text(in: Array(try await reader.readings(for: active, now: now).values))
    }
}

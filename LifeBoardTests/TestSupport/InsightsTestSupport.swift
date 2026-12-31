import Foundation
@testable import LifeBoard

/// Dated records around one fixed noon, for the Insights tests.
enum InsightsTestSupport {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata") ?? .current
        return calendar
    }

    static let locale = Locale(identifier: "en_US")

    /// Tuesday, December 29, 2026, noon.
    static var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12)) ?? Date()
    }

    /// The start of the day `daysAgo` days before `now`.
    static func day(_ daysAgo: Int) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: -daysAgo, to: now) ?? now)
    }

    static func event(
        _ domain: String,
        daysAgo: Int,
        sourceID: UUID = UUID(),
        display: String = "Record",
        hour: Double = 9
    ) -> NormalizedLifeEvent {
        NormalizedLifeEventProjector(timeZone: calendar.timeZone).event(
            sourceID: sourceID,
            domain: domain,
            kind: "done",
            occurredAt: day(daysAgo).addingTimeInterval(hour * 3_600),
            provenance: "Test",
            evidenceDisplay: display,
            now: now
        )
    }

    /// Habits on 6 of the last 7 days and 3 of the 7 before, beside steady water.
    static func twoWeeks() -> [NormalizedLifeEvent] {
        [0, 1, 2, 4, 5, 6, 7, 9, 13].map { event("habit", daysAgo: $0) }
            + [0, 3, 8, 10].map { event("hydration", daysAgo: $0) }
    }
}

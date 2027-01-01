import SwiftUI

struct InsightsRenderSnapshot: Equatable {
    struct Period: Identifiable, Equatable {
        let days: [Date]
        let missing: [Date]
        var id: Date? { days.first }
        var count: Int { days.count - missing.count }
    }

    var coverage: [Period] {
        guard let window else { return [] }
        return [window.days, window.comparisonDays].filter { !$0.isEmpty }.map { range in
            Period(days: range, missing: range.filter { !window.countedDays.contains($0) })
        }
    }

    struct SourceCount: Equatable {
        let domain: String
        let count: Int
    }

    var events: [NormalizedLifeEvent] = []
    var authorizedEvidence: [NormalizedLifeEvent] = []
    /// Overview's claim and the days and records behind it.
    var window: InsightWindow?
    /// The widest gap first; the section shows the first one not hidden.
    var habitComparisons: [InsightHabitComparison] = []
    var completenessDescription = String(localized: "No data yet")
    var confidence: Double?
    var missingDomains: [String] = []
    var sourceCounts: [SourceCount] = []
    var hasRecordsToday = false

    static func build(
        authorizedEvents: [NormalizedLifeEvent],
        lens: InsightsLens,
        trendsDays: Int = InsightsRange.week.days,
        habitSpans: [UUID: InsightHabitSpan] = [:],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> InsightsRenderSnapshot {
        let startToday = calendar.startOfDay(for: now)
        let window = lens == .overview
            ? InsightWindow.make(events: authorizedEvents, now: now, calendar: calendar)
            : nil
        let filtered: [NormalizedLifeEvent]
        switch lens {
        case .overview:
            // Details lists what the claim counted, not today alone.
            filtered = window?.records ?? []
        case .trends:
            // The window follows the chosen range, so a quiet week no longer
            // shows "nothing recorded" over a month or year that has records.
            let start = calendar.date(byAdding: .day, value: -(max(1, trendsDays) - 1), to: startToday) ?? startToday
            filtered = authorizedEvents.filter { $0.occurredAt >= start }
        case .review:
            filtered = authorizedEvents
        case .experience:
            filtered = []
        }
        // A record from last week is still complete, so age does not count here.
        let complete = filtered.lazy.filter { $0.completeness == .complete }.count
        let confidence = filtered.isEmpty ? nil : Double(complete) / Double(filtered.count)
        let present = Set(filtered.map(\.domain))
        let sourceCounts = Dictionary(grouping: filtered, by: \.domain)
            .map { SourceCount(domain: $0.key, count: $0.value.count) }
            .sorted { $0.domain < $1.domain }
        return InsightsRenderSnapshot(
            events: filtered,
            authorizedEvidence: authorizedEvents,
            window: window,
            habitComparisons: window?.stage == .claim
                ? InsightHabitComparison.ranked(
                    events: authorizedEvents, spans: habitSpans, now: now, calendar: calendar
                )
                : [],
            completenessDescription: filtered.isEmpty
                ? String(localized: "No data yet")
                : complete == filtered.count
                    ? String(localized: "All records complete")
                    : String(localized: "\(complete) of \(filtered.count) records complete"),
            confidence: confidence,
            missingDomains: ["hydration", "habit", "tracker", "routine", "goal", "plan"]
                .filter { present.contains($0) == false },
            sourceCounts: sourceCounts,
            hasRecordsToday: authorizedEvents.contains { $0.occurredAt >= startToday }
        )
    }
}

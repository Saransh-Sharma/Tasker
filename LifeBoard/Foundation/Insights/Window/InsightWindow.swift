import Foundation

/// The one dataset behind Overview: the claim, the exact days it reads, the
/// days it is compared with, and the records that count.
///
/// The hero, "Why?", Details, the Eva hand-off and Hide each used to work out
/// their own day range, so the same card could count two weeks, list today and
/// hide a third set. They all read this value now.
struct InsightWindow: Equatable, Sendable {
    /// Two full weeks: one for the claim and one to compare it with.
    static let daysNeeded = 14
    static let weekLength = 7
    /// A smaller move is not chosen over a more regular area.
    static let notableChange = 2

    enum Stage: Equatable, Sendable {
        /// Fewer than `daysNeeded` days since the first record.
        case early(day: Int)
        case claim
    }

    enum Direction: Equatable, Sendable {
        case up, down, same
    }

    let stage: Stage
    /// The one area the claim is about, as a life-event domain key.
    let domain: String
    /// The days the claim reads, oldest first, each at its start.
    let days: [Date]
    /// The week before; empty while early.
    let comparisonDays: [Date]
    /// The days in either range with at least one record of `domain`.
    let countedDays: Set<Date>
    /// Every record behind the counted days, newest first.
    let records: [NormalizedLifeEvent]
    /// Which area the claim is about, and in which days. New records in the
    /// same days keep it, so a hidden insight stays hidden until the days move.
    let id: String

    var isEarly: Bool { stage != .claim }

    var recordIDs: [UUID] {
        var seen = Set<UUID>()
        return records.map(\.sourceID).filter { seen.insert($0).inserted }
    }

    var count: Int { days.filter(countedDays.contains).count }
    var comparisonCount: Int { comparisonDays.filter(countedDays.contains).count }

    var direction: Direction {
        if count == comparisonCount { return .same }
        return count > comparisonCount ? .up : .down
    }

    // MARK: Words

    private var title: String { InsightsDomainCopy.title(for: domain) }

    /// A count and its comparison. Never a cause.
    var claim: String {
        switch stage {
        case .early(let day):
            let total = Self.daysNeeded
            return day == 1
                ? String(localized: "Day 1 of \(total) · \(title) on \(count) of 1 day")
                : String(localized: "Day \(day) of \(total) · \(title) on \(count) of \(day) days")
        case .claim:
            let total = days.count
            return switch direction {
            case .up: String(localized: "\(title) on \(count) of \(total) days, up from \(comparisonCount)")
            case .down: String(localized: "\(title) on \(count) of \(total) days, down from \(comparisonCount)")
            case .same: String(localized: "\(title) on \(count) of \(total) days, same as the week before")
            }
        }
    }

    /// "Based on 14 days · 9 with habits"
    var basis: String {
        String(localized: "Based on \(days.count + comparisonDays.count) days · \(countedDays.count) with \(title.localizedLowercase)")
    }

    // MARK: Why?

    struct WhyRow: Equatable, Identifiable, Sendable {
        struct Mark: Equatable, Identifiable, Sendable {
            let day: Date
            let isCounted: Bool
            var id: Date { day }
        }
        let title: String
        let marks: [Mark]
        var id: String { title }
    }

    /// The claim's days, then the days it is compared with.
    func whyRows(now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> [WhyRow] {
        [days, comparisonDays].filter { $0.isEmpty == false }.map { range in
            WhyRow(
                title: Self.rangeTitle(range, now: now, calendar: calendar, locale: locale),
                marks: range.map { .init(day: $0, isCounted: countedDays.contains($0)) }
            )
        }
    }

    private static func rangeTitle(_ range: [Date], now: Date, calendar: Calendar, locale: Locale) -> String {
        guard let first = range.first, let last = range.last else { return "" }
        return HabitBoardRangeTitle.text(from: first, to: last, now: now, calendar: calendar, locale: locale)
    }

    // MARK: Eva

    /// What "Ask Eva" sends: the claim, its dates, and its record ids.
    func evaRequest(
        now: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> (context: EvaLaunchContext, prompt: String) {
        let ranges = whyRows(now: now, calendar: calendar, locale: locale).map(\.title)
        let sentences = [
            "\(claim).",
            "Days: \(ranges.joined(separator: ", compared with ")).",
            "Use only the \(recordIDs.count) records from those days.",
            "What is one next step?"
        ]
        return (
            EvaLaunchContext(kind: .insight, recordIDs: recordIDs, summary: claim),
            sentences.joined(separator: " ")
        )
    }

    // MARK: Building

    /// `nil` when no record falls in the days it would read.
    static func make(
        events: [NormalizedLifeEvent],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> InsightWindow? {
        let today = calendar.startOfDay(for: now)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) else { return nil }
        let past = events.filter { $0.occurredAt < tomorrow }
        guard let firstRecord = past.map(\.occurredAt).min() else { return nil }
        let firstDay = calendar.startOfDay(for: firstRecord)
        let age = (calendar.dateComponents([.day], from: firstDay, to: today).day ?? 0) + 1

        // Offsets back from today, oldest first.
        func range(_ offsets: ClosedRange<Int>) -> [Date] {
            offsets.reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        }
        let isEarly = age < daysNeeded
        let days = range(0...(isEarly ? age - 1 : weekLength - 1))
        let comparisonDays = isEarly ? [] : range(weekLength...(daysNeeded - 1))
        guard let start = (comparisonDays.first ?? days.first) else { return nil }

        let inRange = past.filter { $0.occurredAt >= start }
        let recordsByDomain = Dictionary(grouping: inRange, by: \.domain)
        let daysByDomain = recordsByDomain.mapValues { Set($0.map { calendar.startOfDay(for: $0.occurredAt) }) }

        func present(_ domain: String, in range: [Date]) -> Int {
            range.filter { daysByDomain[domain]?.contains($0) == true }.count
        }
        // The largest move first, then the most regular area; the name last, so
        // the same records always give the same claim.
        let ranked = daysByDomain.keys.sorted { lhs, rhs in
            let counts = (present(lhs, in: days), present(rhs, in: days))
            if isEarly == false {
                let moves = (
                    abs(counts.0 - present(lhs, in: comparisonDays)),
                    abs(counts.1 - present(rhs, in: comparisonDays))
                )
                let notable = (
                    moves.0 >= notableChange ? moves.0 : 0,
                    moves.1 >= notableChange ? moves.1 : 0
                )
                if notable.0 != notable.1 { return notable.0 > notable.1 }
            }
            return counts.0 != counts.1 ? counts.0 > counts.1 : lhs < rhs
        }
        guard let domain = ranked.first else { return nil }

        return InsightWindow(
            stage: isEarly ? .early(day: age) : .claim,
            domain: domain,
            days: days,
            comparisonDays: comparisonDays,
            countedDays: daysByDomain[domain] ?? [],
            records: (recordsByDomain[domain] ?? []).sorted {
                $0.occurredAt != $1.occurredAt ? $0.occurredAt > $1.occurredAt : $0.id < $1.id
            },
            id: [
                "insights.overview",
                domain,
                dayKey(start, calendar: calendar),
                dayKey(today, calendar: calendar)
            ].joined(separator: ".")
        )
    }

    private static func dayKey(_ day: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }
}

import Foundation

/// The Health section of Eva's cloud context: one row per day, totals only.
///
/// Settings promises "Daily summaries only." Single records, their times,
/// their names and any note text stay on the device. So does every number the
/// evidence policy withholds: a total is still that number.
enum EvaHealthDailySummary {
    static let maxDays = 14

    static func section(
        from events: [NormalizedLifeEvent],
        leftOut: [NormalizedLifeEvent] = [],
        excludedEvidence: Set<String> = Set(EvaEvidenceExclusionStore.all().map(\.id)),
        excludedContext: EvaContextExclusionStore = .load()
    ) -> EvaCloudContextSection? {
        let permitted = events.filter { event in
            guard event.authorization == .authorized,
                  event.allowedDestinations.contains(.eva),
                  event.redaction != .fullyRedacted else { return false }
            let kind = (event.evidence.first?.kind ?? event.kind).lowercased()
            // Records someone left out one by one, before rows became days,
            // stay out of the totals.
            return excludedEvidence.contains("\(kind):\(event.sourceID.uuidString)") == false
                && excludedContext.contains(
                    category: EvaCloudContextSection.Category.health.rawValue,
                    sourceID: "LB-\(event.sourceID.uuidString.prefix(8))"
                ) == false
        }
        let days = Dictionary(grouping: permitted) { DayKey($0.localDay) }
        let cutDays = Set(leftOut.map { DayKey($0.localDay) })
        let rows = days.keys.sorted(by: >).prefix(maxDays).compactMap { day in
            row(for: day, events: days[day] ?? [], isCut: cutDays.contains(day))
        }
        return EvaContextSectionFactory.evidence(category: .health, events: rows)
    }

    private static func row(for day: DayKey, events: [NormalizedLifeEvent], isCut: Bool) -> EvaEvidenceEventPayload? {
        let totals = summary(of: events)
        guard totals.isEmpty == false, let marker = day.marker else { return nil }
        return EvaEvidenceEventPayload(
            // Names the day, so leaving it out of a receipt keeps holding
            // however many records the day gains.
            reference: "DAY-\(day.text)",
            domain: "health",
            kind: "dailySummary",
            occurredAt: marker,
            // A day with records over the cap says so instead of posing as a full total.
            freshness: isCut ? EventFreshness.partial.rawValue : (events.max { $0.occurredAt < $1.occurredAt }?.freshness ?? .partial).rawValue,
            source: totals,
            value: nil
        )
    }

    /// Plain English for the model, never shown on screen.
    private static func summary(of events: [NormalizedLifeEvent]) -> String {
        let byDomain = Dictionary(grouping: events) { $0.domain.lowercased() }
        func total(_ domain: String) -> Double? {
            let values = (byDomain[domain] ?? []).compactMap(sendableValue)
            return values.isEmpty ? nil : values.reduce(0, +)
        }
        var parts: [String] = []

        if let steps = total("movement") { parts.append("Steps \(whole(steps))") }
        if let workouts = byDomain["workout"] {
            let minutes = total("workout").map { ", \(whole($0 / 60)) min total" } ?? ""
            parts.append("Workouts \(workouts.count)\(minutes)")
        }
        if byDomain["sleep"] != nil {
            parts.append(total("sleep").map { "Sleep \(whole($0 / 60)) min" } ?? "Sleep logged")
        }
        if let water = total("hydration") { parts.append("Water \(whole(water)) ml") }
        parts += bodyAverages(byDomain["body"] ?? [])
        if let moods = byDomain["mood"] {
            parts.append("Mood check-ins: \(counts(moods) { $0 == "none" ? "neutral" : $0 })")
        }
        if let doses = byDomain["medication"] { parts.append("Doses: \(counts(doses) { $0 })") }
        if let care = byDomain["care"] { parts.append("Care logs \(care.count)") }
        return parts.joined(separator: " · ")
    }

    /// `EvidenceAuthorizationPolicy.redaction` marks sensitive records
    /// `.sensitiveSummary` for Eva, and their values have never been sent.
    private static func sendableValue(_ event: NormalizedLifeEvent) -> Double? {
        event.redaction == .none && event.sensitivity != .privateSensitive ? event.numericValue : nil
    }

    private static func bodyAverages(_ events: [NormalizedLifeEvent]) -> [String] {
        BodyMetricKind.allCases.compactMap { kind in
            let values = events.filter { $0.kind == kind.rawValue }.compactMap(sendableValue)
            guard values.isEmpty == false else { return nil }
            let average = values.reduce(0, +) / Double(values.count)
            return "\(kind.title) average \(String(format: "%.1f", average)) \(kind.canonicalUnit.symbol)"
        }
    }

    private static func counts(_ events: [NormalizedLifeEvent], name: (String) -> String) -> String {
        let grouped: [String: [NormalizedLifeEvent]] = Dictionary(grouping: events, by: \.kind)
        var rows: [(name: String, count: Int)] = grouped.map { (name: name($0.key), count: $0.value.count) }
        rows.sort { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.name < rhs.name
        }
        let parts: [String] = rows.map { "\($0.name) \($0.count)" }
        return parts.joined(separator: ", ")
    }

    private static func whole(_ value: Double) -> Int { Int(value.rounded()) }

    /// A calendar day without the time zone it was captured in, so one day
    /// abroad is still one row.
    private struct DayKey: Hashable, Comparable {
        let year: Int
        let month: Int
        let day: Int

        init(_ value: PlanningDay) {
            year = value.year
            month = value.month
            day = value.day
        }

        var text: String { String(format: "%04d-%02d-%02d", year, month, day) }

        /// Midnight UTC on that date: the contract needs a timestamp, and this
        /// one reads as the right day while carrying no time.
        var marker: Date? {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            return calendar.date(from: DateComponents(year: year, month: month, day: day))
        }

        static func < (lhs: Self, rhs: Self) -> Bool {
            (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
        }
    }
}

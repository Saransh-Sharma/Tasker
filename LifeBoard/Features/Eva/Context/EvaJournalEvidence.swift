import Foundation

/// A journal day an answer may cite. An identity and a date, never any text.
struct EvaJournalCitationDay: Codable, Equatable, Sendable {
    let dayID: UUID
    let date: Date
}

/// Journal matches as Eva sees them, and the way back from a citation.
enum EvaJournalEvidence {
    struct Match: Equatable, Sendable {
        let dayID: UUID
        let date: Date
        let snippet: String
        let score: Double
    }

    /// The id `EvaAuthorizedEvidenceContext.citations(in:)` resolves: `LB-` and
    /// the first eight characters of the source's own id.
    static func reference(for dayID: UUID) -> String {
        "LB-\(dayID.uuidString.prefix(8).uppercased())"
    }

    /// Drops days the person told Eva not to use. Choices made while these
    /// matches were still sent as `J-…` keep counting.
    static func permitted(_ matches: [Match], exclusions: EvaContextExclusionStore) -> [Match] {
        let category = EvaCloudContextSection.Category.journal.rawValue
        return matches.filter { match in
            let legacyReference = "J-\(match.dayID.uuidString.prefix(8).uppercased())"
            return exclusions.contains(category: category, sourceID: reference(for: match.dayID)) == false
                && exclusions.contains(category: category, sourceID: legacyReference) == false
        }
    }

    static func section(for matches: [Match]) -> EvaCloudContextSection? {
        EvaContextSectionFactory.evidence(
            category: .journal,
            events: matches.map { match in
                EvaEvidenceEventPayload(
                    reference: reference(for: match.dayID),
                    domain: "journal",
                    kind: "semantic_match",
                    occurredAt: match.date,
                    freshness: EventFreshness.complete.rawValue,
                    source: String(match.snippet.prefix(500)),
                    value: match.score
                )
            }
        )
    }

    /// One entry per day, in match order.
    static func citationDays(for matches: [Match]) -> [EvaJournalCitationDay] {
        var seen = Set<UUID>()
        return matches.compactMap { match in
            guard seen.insert(match.dayID).inserted else { return nil }
            return EvaJournalCitationDay(dayID: match.dayID, date: match.date)
        }
    }

    /// Adds the days an answer was given, so a cited older day resolves even
    /// when the current evidence no longer lists it. For resolving citations
    /// only: the days were authorized when they were sent.
    static func merging(
        _ days: [EvaJournalCitationDay],
        into evidence: EvaAuthorizedEvidenceContext
    ) -> EvaAuthorizedEvidenceContext {
        guard days.isEmpty == false else { return evidence }
        let current = evidence.availability == .ready ? evidence.events : []
        let known = Set(current.filter { $0.domain == "journal" }.map(\.sourceID))
        let added = days.filter { known.contains($0.dayID) == false }.map(event(for:))
        return EvaAuthorizedEvidenceContext(
            availability: .ready,
            events: current + added,
            withheldDomains: evidence.withheldDomains,
            failureMessage: evidence.failureMessage
        )
    }

    private static func event(for day: EvaJournalCitationDay) -> NormalizedLifeEvent {
        var event = NormalizedLifeEventProjector().event(
            sourceID: day.dayID,
            domain: "journal",
            kind: "semantic_match",
            occurredAt: day.date,
            sensitivity: .privateSensitive,
            provenance: "Journal",
            evidenceDisplay: "Journal entry"
        )
        event.allowedDestinations.insert(.eva)
        event.redaction = .sensitiveSummary
        return event
    }
}

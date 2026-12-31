import Foundation
import LifeBoardDomain

/// A proposal's rows as a day timeline reads them.
enum EvaProposalDayChanges {
    /// The checked rows, as the apply would write them.
    static func changes(
        in cards: [EvaProposalCard],
        selected: Set<UUID>,
        overrides: [UUID: EvaProposalCardOverride] = [:],
        calendar: Calendar = .current
    ) -> [ProposalDayChange] {
        cards.filter { selected.contains($0.id) }.map { change(for: $0, override: overrides[$0.id], calendar: calendar) }
    }

    /// What Eva left out, each with its reason.
    static func notPlaced(in cards: [EvaProposalCard]) -> [ProposalNotPlaced] {
        EvaProposalSelection.leftovers(in: cards)
            .filter(\.commandIndexes.isEmpty)
            .map { ProposalNotPlaced(id: $0.id, title: $0.title, reason: $0.subtitle) }
    }

    static func change(
        for card: EvaProposalCard,
        override: EvaProposalCardOverride? = nil,
        calendar: Calendar = .current
    ) -> ProposalDayChange {
        ProposalDayChange(
            id: card.id,
            taskID: card.after?.taskID ?? card.before?.taskID,
            title: override?.title.flatMap { $0.isEmpty ? nil : $0 } ?? card.title,
            before: card.before.map(place),
            target: target(of: card, override: override, calendar: calendar)
        )
    }

    private static func place(_ snapshot: EvaTaskCardSnapshot) -> ProposalDayChange.Place {
        ProposalDayChange.Place(
            dueDate: snapshot.dueDate, start: snapshot.scheduledStartAt,
            end: snapshot.scheduledEndAt, estimate: snapshot.estimatedDuration
        )
    }

    private static func target(
        of card: EvaProposalCard,
        override: EvaProposalCardOverride?,
        calendar: Calendar
    ) -> ProposalDayChange.Target {
        guard let after = card.after else { return .none }
        // Only a row that sets a time takes an edited one; the others are
        // written without it (`EvaProposalCardOverride.apply`).
        let edit = after.placement == "Timeline" ? override : nil
        let start = edit?.scheduledStartAt ?? after.scheduledStartAt
        if let start, TaskScheduleNormalizer.isDateOnly(start, calendar: calendar) == false {
            let length = [
                edit?.estimatedDuration, after.estimatedDuration, place(after).length, card.before.map(place)?.length
            ].compactMap { $0 }.first { $0 > 0 }
            return .timed(DateInterval(start: start, duration: length ?? ProposalDayPreview.unknownLength))
        }
        guard let day = start ?? after.dueDate else { return .none }
        return .day(day, keepsClock: card.kind == .deferred)
    }
}

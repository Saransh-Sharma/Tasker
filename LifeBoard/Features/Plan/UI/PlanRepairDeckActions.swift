import Foundation

extension PlanRepairDeck {
    /// Five moves and the exit: two short rows on a phone.
    nonisolated static let visibleActionLimit = 6

    /// The choices the deck shows, each once, with "Keep as is" always last.
    ///
    /// The deck used to show the first five, and a time block that has passed
    /// offers seven, so the one choice that changes nothing was cut.
    /// "Later today" is left out when today has no room left for the block.
    nonisolated static func visibleActions(
        for proposal: PlanRepairProposal?,
        laterTodayFits: Bool = true
    ) -> [PlanRepairAction] {
        guard let proposal else { return [] }
        var moves: [PlanRepairAction] = []
        for action in proposal.actions where action != .leaveUnchanged && moves.contains(action) == false {
            if action == .moveLaterToday, laterTodayFits == false { continue }
            moves.append(action)
        }
        return Array(moves.prefix(visibleActionLimit - 1)) + [.leaveUnchanged]
    }

    nonisolated static func laterTodayFits(
        _ proposal: PlanRepairProposal?,
        in snapshot: PlanDaySnapshot?,
        now: Date,
        calendar: Calendar = .current
    ) -> Bool {
        guard let snapshot, let id = proposal?.timeBlockID,
              let block = snapshot.blocks.first(where: { $0.id == id }) else { return false }
        return PlanLaterToday.start(for: block, windows: snapshot.freeWindows, now: now, calendar: calendar) != nil
    }
}

/// The work a repair is about: its name, and when it was planned.
struct PlanRepairSubject: Equatable {
    let title: String
    let detail: String?

    /// `nil` when the proposal is about the day rather than one piece of work,
    /// or when the work is no longer in the snapshot.
    static func resolve(_ proposal: PlanRepairProposal?, in snapshot: PlanDaySnapshot?) -> PlanRepairSubject? {
        guard let proposal, let snapshot else { return nil }
        let task = proposal.taskID.flatMap { id in snapshot.plannedTasks.first { $0.id == id } }
        let block = proposal.timeBlockID.flatMap { id in snapshot.blocks.first { $0.id == id } }
        guard let title = task?.title ?? block?.title else { return nil }
        let window = block.map { ($0.startAt..<$0.endAt).formatted(.interval.hour().minute()) }
            ?? task?.scheduledStartAt.map { $0.formatted(date: .omitted, time: .shortened) }
        return PlanRepairSubject(title: title, detail: PlanRepairCopy.previousWindowDetail(window))
    }
}

extension PlanRepairCopy {
    /// "Write spec · 6:15 PM": where "Later today" lands, read from the change
    /// that will be applied. `nil` for every other repair.
    static func laterTodayLanding(_ action: PlanRepairAction, mutation: PlanMutation, workTitle: String?) -> String? {
        guard action == .moveLaterToday, case let .saveTimeBlock(_, after) = mutation else { return nil }
        let time = after.startAt.formatted(date: .omitted, time: .shortened)
        return "\(workTitle ?? after.title) · \(time)"
    }
}

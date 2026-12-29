import Foundation
import SwiftData
import SwiftUI

/// The way from a proposal in chat to its day in Plan, and back.
@MainActor
struct EvaProposalDayNavigation {
    /// Opens Plan on a day and returns the way back to a thread in the chat.
    let open: @MainActor (PlanningDay) -> (@MainActor (UUID?) -> Void)

    init(router: AppRouter) {
        open = { day in
            let sheet = router.evaSheetRequest
            let origin = router.selectedDestination
            router.evaSheetRequest = nil
            PlanDayHandoff.request(day)
            router.popToRoot(in: .plan)
            router.select(.plan)
            return { threadID in
                guard let sheet else { return router.select(.eva) }
                EvaProposalDayReturn.shared.reopen(threadID)
                router.select(origin)
                router.evaSheetRequest = EvaSheetRequest(context: sheet.context)
            }
        }
    }
}

private struct EvaProposalDayNavigationKey: EnvironmentKey {
    static let defaultValue: EvaProposalDayNavigation? = nil
}

extension EnvironmentValues {
    /// Set where Eva is hosted. `nil` elsewhere, and then no day is offered.
    var evaProposalDayNavigation: EvaProposalDayNavigation? {
        get { self[EvaProposalDayNavigationKey.self] }
        set { self[EvaProposalDayNavigationKey.self] = newValue }
    }
}

/// What the chat needs to pick up where it was. Closing the Eva sheet ends its
/// conversation, and with it the open thread and what was checked on a card.
@MainActor
final class EvaProposalDayReturn {
    static let shared = EvaProposalDayReturn()

    private var kept: (messageID: UUID, sessions: EvaProposalCardSessions)?
    private var threadID: UUID?

    func keep(_ sessions: EvaProposalCardSessions, messageID: UUID) {
        kept = (messageID, sessions)
    }

    func reopen(_ threadID: UUID?) {
        self.threadID = threadID
    }

    /// The card's state from the conversation that was closed; `nil` when it is
    /// the same conversation.
    func session(for messageID: UUID, replacing sessions: EvaProposalCardSessions) -> EvaProposalCardSession? {
        guard let kept, kept.messageID == messageID, kept.sessions !== sessions else { return nil }
        self.kept = nil
        return kept.sessions[messageID]
    }

    /// Once: the thread a new chat should open on.
    func takeThread(in context: ModelContext) -> Thread? {
        guard let id = threadID else { return nil }
        threadID = nil
        var descriptor = FetchDescriptor<Thread>(predicate: #Predicate<Thread> { thread in thread.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }
}

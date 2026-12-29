import Foundation

/// Eva opens over the screen that asked for her, so leaving puts the person
/// back on the same tab, at the same depth and scroll position.
extension AppRouter {
    /// For callers that have already submitted a prompt, or have none.
    func openEva() {
        switch EvaPresentationPolicy.decide(
            flagOn: V2FeatureFlags.evaContextSheetV1Enabled,
            current: selectedDestination
        ) {
        case .sheet: evaSheetRequest = EvaSheetRequest(context: nil)
        case .tab: select(.eva)
        }
    }

    /// The screen under the sheet; the back control names it.
    var evaOrigin: Destination? {
        evaSheetRequest == nil ? nil : selectedDestination
    }

    func closeEva() {
        if evaSheetRequest != nil {
            evaSheetRequest = nil
        } else if selectedDestination == .eva {
            select(.home)
        }
    }

    /// Opens a record from a card in the chat. A sheet would cover it, so the
    /// sheet closes and the record lands on the stack underneath.
    func pushFromEva(_ route: AppRoute) {
        guard evaSheetRequest != nil else {
            push(route, in: .eva)
            return
        }
        evaSheetRequest = nil
        push(route, in: selectedDestination)
    }
}

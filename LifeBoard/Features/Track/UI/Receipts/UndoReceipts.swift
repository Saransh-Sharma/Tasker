import LifeBoardTokens
import LifeBoardUI
import Observation
import SwiftUI

/// The last reversible change and how to put it back.
///
/// `ReceiptBar` starts its Undo task and then dismisses, so the dismissal lands
/// first. Hiding the receipt must not throw away what Undo needs.
@MainActor
@Observable
final class UndoReceipts {
    typealias Reverse = @MainActor () async -> Bool

    private(set) var shown: ActionReceiptPresentation?
    @ObservationIgnored private var latest: ActionReceiptPresentation?
    @ObservationIgnored private var reverse: Reverse?

    /// `undo` returns whether the change was put back.
    func offer(_ message: String, undo: @escaping Reverse) {
        let receipt = ActionReceiptPresentation(message: message)
        latest = receipt
        shown = receipt
        reverse = undo
    }

    func hide() { shown = nil }

    /// Runs once. A reversal that did not save brings the receipt back, unless
    /// a newer change has taken its place.
    @discardableResult
    func undo() async -> Bool {
        guard let receipt = latest, let reverse else { return false }
        self.reverse = nil
        shown = nil
        if await reverse() { return true }
        if latest?.id == receipt.id {
            self.reverse = reverse
            shown = receipt
        }
        return false
    }
}

struct UndoReceiptBar: View {
    let receipts: UndoReceipts
    let identifier: String

    var body: some View {
        if let shown = receipts.shown {
            ReceiptBar(
                shown,
                undo: { Task { await receipts.undo() } },
                onDismiss: { receipts.hide() }
            )
            .id(shown.id)
            .accessibilityIdentifier(identifier)
        }
    }
}

/// The receipt above a screen's bottom edge, clear of the shell's composer.
/// Use it as the content of a bottom `safeAreaInset`.
struct UndoReceiptInset: View {
    let receipts: UndoReceipts
    let identifier: String

    @Environment(\.lifeBoardShellBottomClearance) private var shellBottomClearance

    var body: some View {
        VStack(spacing: 0) {
            if receipts.shown != nil {
                UndoReceiptBar(receipts: receipts, identifier: identifier)
                    .padding(.horizontal, 16)
                    .padding(.bottom, shellBottomClearance + 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .lifeBoardMotion(.contentInsertion, value: receipts.shown?.id)
    }
}

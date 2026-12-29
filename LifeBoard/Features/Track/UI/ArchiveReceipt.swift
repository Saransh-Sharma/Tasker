import UIKit

/// What an archive or a restore changed, with the record as it was before.
struct ArchiveReceipt<Original: Sendable>: Identifiable, Sendable {
    let id = UUID()
    let original: Original
    let message: String

    var presentation: ActionReceiptPresentation {
        ActionReceiptPresentation(id: id, message: message)
    }
}

/// The receipt on screen and the change it can undo.
///
/// `ReceiptBar` starts its Undo task and then dismisses, so the dismissal lands
/// first. Hiding the receipt must not throw away what Undo needs.
struct ArchiveReceiptSlot<Original: Sendable>: Sendable {
    private(set) var shown: ArchiveReceipt<Original>?
    private var undoable: ArchiveReceipt<Original>?

    @MainActor
    mutating func offer(_ original: Original, message: String) {
        offerAgain(ArchiveReceipt(original: original, message: message))
        UIAccessibility.post(
            notification: .announcement,
            argument: ActionReceiptPresentation.announcement(message: message, canUndo: true)
        )
    }

    /// Puts back a receipt whose undo did not save, so it can be tried again.
    mutating func offerAgain(_ receipt: ArchiveReceipt<Original>) {
        shown = receipt
        undoable = receipt
    }

    mutating func hide() { shown = nil }

    mutating func takeUndo() -> ArchiveReceipt<Original>? {
        defer {
            shown = nil
            undoable = nil
        }
        return undoable
    }
}

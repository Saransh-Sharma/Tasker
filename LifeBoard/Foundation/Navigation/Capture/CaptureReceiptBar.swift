import SwiftUI

/// A capture receipt's two lines: what was added, then its facts.
struct CaptureReceiptText: Equatable {
    let title: String
    let facts: String?

    /// `QuickCaptureSavePolicy.receiptMessage` and the batch receipt write one
    /// sentence. The title may hold anything, " · " included; the facts after
    /// its closing quote never hold a quote.
    init(_ message: String) {
        let afterTitle = message.range(of: "”", options: .backwards)?.upperBound ?? message.startIndex
        let toInbox = " to Inbox"
        if afterTitle > message.startIndex, message[afterTitle...].hasPrefix(toInbox) {
            // On the first line the long title would push it out of sight.
            title = String(message[..<afterTitle])
            facts = "Inbox\(message[afterTitle...].dropFirst(toInbox.count))"
        } else if let separator = message.range(of: RowFact.separator, range: afterTitle..<message.endIndex) {
            title = String(message[..<separator.lowerBound])
            facts = String(message[separator.upperBound...])
        } else {
            title = message
            facts = nil
        }
    }

    /// `ReceiptBar` speaks its first line only, so the whole sentence is spoken
    /// here first; the claim keeps the bar from repeating half of it. Call this
    /// as the receipt is set, before the bar is drawn.
    @MainActor
    static func announce(_ receipt: ActionReceipt?) {
        guard let receipt, ReceiptAnnouncements.claim(receipt.id) else { return }
        AccessibilityNotification.Announcement(
            ActionReceiptPresentation.announcement(message: receipt.message, canUndo: receipt.canUndo)
        ).post()
    }
}

/// The receipt above the composer: a long title shortens, the facts never do.
struct CaptureReceiptBar: View {
    let receipt: ActionReceipt
    let onUndo: () -> Void
    let onDismiss: () -> Void
    let onOpen: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var text: CaptureReceiptText { CaptureReceiptText(receipt.message) }
    private var opens: Bool { receipt.taskID != nil }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize || text.facts == nil {
                bar(showsOpen: opens)
            } else {
                // Open gives up its button before the facts give up a word;
                // the receipt itself still opens the task.
                ViewThatFits(in: .horizontal) {
                    if opens { fitted(showsOpen: true) }
                    fitted(showsOpen: false)
                    bar(showsOpen: false)
                }
            }
        }
        // A second capture replaces the bar in place; the id makes it news.
        .id(receipt.id)
        .accessibilityIdentifier("lifeThread.receipt")
    }

    /// As wide as the facts and the buttons need, whatever the title's length.
    private func fitted(showsOpen: Bool) -> some View {
        ZStack {
            HStack(spacing: 10) {
                Text(text.facts ?? "").font(.caption)
                Color.clear.frame(width: 8, height: 1)
                if receipt.canUndo { Text("Undo").font(.subheadline.weight(.semibold)) }
                if showsOpen { Button("Open") {}.buttonStyle(.lifeBoardPrimaryCompact) }
                Color.clear.frame(width: 44, height: 1)
            }
            .lineLimit(1)
            .padding(.horizontal, 16)
            .hidden()
            bar(showsOpen: showsOpen)
                .lineLimit(1)
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func bar(showsOpen: Bool) -> some View {
        let bar = ReceiptBar(
            ActionReceiptPresentation(id: receipt.id, message: text.title, detail: text.facts),
            undo: receipt.canUndo ? onUndo : nil,
            destination: showsOpen ? ReceiptBar.Destination(title: String(localized: "Open"), action: onOpen) : nil,
            onDismiss: onDismiss
        )
        if opens, showsOpen == false {
            bar
                .contentShape(Rectangle())
                .onTapGesture(perform: open)
                .accessibilityAction(named: "Open", open)
        } else {
            bar
        }
    }

    private func open() {
        onOpen()
        onDismiss()
    }
}

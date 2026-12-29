import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// Shows a feature's latest receipt, restores it when the screen comes back,
/// and folds it to an "Undo" chip once it has had time to be read.
private struct DurableReceiptModifier: ViewModifier {
    let source: DurableReceiptSource
    let store: DurableReceiptStore
    let edge: VerticalEdge
    let onUndo: @MainActor (DurableReceipt) async -> DurableReceiptUndoOutcome
    let onEnd: @MainActor (DurableReceipt) -> Void

    @State private var undoingID: UUID?
    @State private var foldedID: UUID?
    /// Touched before it folded, so it stays open.
    @State private var keptOpenID: UUID?
    @State private var changedSince: ActionReceiptPresentation?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let foldDelay: Duration = .seconds(6)

    private struct Timing: Equatable {
        let id: UUID?
        let canFold: Bool
    }

    private struct Shown: Equatable {
        let id: UUID?
        let isFolded: Bool
    }

    func body(content: Content) -> some View {
        let receipt = shownReceipt
        content
            .safeAreaInset(edge: edge, spacing: 0) { bar(receipt) }
            .animation(
                InteractionMotion.sheetRise(reduceMotion: reduceMotion),
                value: Shown(id: receipt?.id ?? changedSince?.id, isFolded: receipt.map { isFolded($0) } ?? false)
            )
            .task(id: Timing(id: receipt?.id, canFold: canFold)) { await keepTime(receipt) }
    }

    /// Hidden while its Undo runs; back if the Undo did not take.
    private var shownReceipt: DurableReceipt? {
        guard let latest = store.latest(for: source), latest.id != undoingID else { return nil }
        return latest
    }

    private var canFold: Bool {
        voiceOverEnabled == false && dynamicTypeSize.isAccessibilitySize == false
    }

    private func isFolded(_ receipt: DurableReceipt) -> Bool {
        canFold && foldedID == receipt.id && receipt.undoToken != nil
    }

    @ViewBuilder
    private func bar(_ receipt: DurableReceipt?) -> some View {
        if receipt != nil || changedSince != nil {
            barContent(receipt)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private func barContent(_ receipt: DurableReceipt?) -> some View {
        if let receipt {
            if isFolded(receipt) {
                chip(receipt)
            } else {
                ReceiptBar(
                    ActionReceiptPresentation(id: receipt.id, message: receipt.message, detail: receipt.detail),
                    undo: receipt.undoToken == nil ? nil : { undo(receipt) },
                    onDismiss: {
                        // The bar also dismisses itself after Undo.
                        if undoingID != receipt.id { end(receipt) }
                    }
                )
                .simultaneousGesture(TapGesture().onEnded { keptOpenID = receipt.id })
                .id(receipt.id)
            }
        } else if let changedSince {
            ReceiptBar(changedSince, onDismiss: { self.changedSince = nil })
                .id(changedSince.id)
        }
    }

    private func chip(_ receipt: DurableReceipt) -> some View {
        Button {
            Haptic.decline.play()
            undo(receipt)
        } label: {
            Text("Undo")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .padding(.horizontal, 16)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
        .accessibilityValue(receipt.message)
        .accessibilityIdentifier("lifeboard.receipt.undo")
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func undo(_ receipt: DurableReceipt) {
        guard undoingID == nil else { return }
        undoingID = receipt.id
        Task {
            let outcome = await onUndo(receipt)
            undoingID = nil
            switch outcome {
            case .undone:
                break
            case .changedSince:
                onEnd(receipt)
                changedSince = ActionReceiptPresentation(message: String(localized: "Changed since"))
            case .expired:
                onEnd(receipt)
            case .failed:
                Haptic.fail.play()
            }
        }
    }

    private func end(_ receipt: DurableReceipt) {
        store.remove(receipt.id)
        onEnd(receipt)
    }

    private func keepTime(_ receipt: DurableReceipt?) async {
        endExpired()
        guard let receipt else { return }
        changedSince = nil
        if canFold {
            try? await Task.sleep(for: Self.foldDelay)
            guard Task.isCancelled == false else { return }
            if keptOpenID != receipt.id { foldedID = receipt.id }
        }
        try? await Task.sleep(for: .seconds(max(0, receipt.expiresAt.timeIntervalSince(store.now))))
        guard Task.isCancelled == false else { return }
        endExpired()
    }

    private func endExpired() {
        guard undoingID == nil else { return }
        for expired in store.purgeExpired(source: source) { onEnd(expired) }
    }
}

extension View {
    /// The latest receipt for `source`, at `edge` of this view.
    ///
    /// `onUndo` goes through `DurableReceiptStore.undo`. `onEnd` runs when a
    /// receipt ends without its Undo (dismissed, expired or refused).
    func durableReceipt(
        source: DurableReceiptSource,
        store: DurableReceiptStore,
        edge: VerticalEdge = .bottom,
        onUndo: @escaping @MainActor (DurableReceipt) async -> DurableReceiptUndoOutcome,
        onEnd: @escaping @MainActor (DurableReceipt) -> Void = { _ in }
    ) -> some View {
        modifier(DurableReceiptModifier(source: source, store: store, edge: edge, onUndo: onUndo, onEnd: onEnd))
    }
}

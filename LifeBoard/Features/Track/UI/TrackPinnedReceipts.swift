import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// A habit log's receipt with the model that can undo it, so it outlives the
/// row it came from.
struct TrackHabitPinnedReceipt {
    let receipt: HabitLogReceipt
    let viewModel: HabitBoardViewModel
}

/// Track's receipts above the shell's composer, wherever the list is scrolled,
/// one at a time and newest first. It also keeps the last card clear of the
/// composer and dock.
struct TrackPinnedReceipts: ViewModifier {
    enum Kind: CaseIterable {
        case habit, goal, archive, finish, deletion, hydration
    }

    let store: TrackFoundationStore
    let lens: TrackLens
    /// The water sheet shows its own receipts while it is open.
    let isCovered: Bool
    @Binding var goalReceipt: GoalTransitionReceipt?
    @Binding var habitReceipt: TrackHabitPinnedReceipt?

    @State private var latest: Kind?
    @Environment(\.lifeBoardShellBottomClearance) private var shellBottomClearance

    func body(content: Content) -> some View {
        let receipts = live
        content
            // The shell's inset stops at the navigation stack.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if isCovered == false, let kind = Self.shown(live: receipts, latest: latest) {
                        bar(kind)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    Color.clear
                        .frame(height: shellBottomClearance)
                        .allowsHitTesting(false)
                }
                .lifeBoardMotion(.contentInsertion, value: receipts)
            }
            .onChange(of: receipts) { old, new in
                latest = Self.newest(old: old, new: new) ?? latest
            }
    }

    private var live: [Kind: UUID] {
        var live: [Kind: UUID] = [:]
        live[.habit] = habitReceipt?.receipt.id
        live[.goal] = goalReceipt?.id
        live[.archive] = store.routineArchive.shown?.presentation.id
        live[.finish] = store.routineFinishReceipt?.id
        // History still draws its own beside its records.
        live[.deletion] = lens == .history ? nil : store.deletionReceipt?.id
        live[.hydration] = store.hydrationReceipt?.id
        return live
    }

    nonisolated static func shown(live: [Kind: UUID], latest: Kind?) -> Kind? {
        if let latest, live[latest] != nil { return latest }
        return Kind.allCases.first { live[$0] != nil }
    }

    nonisolated static func newest(old: [Kind: UUID], new: [Kind: UUID]) -> Kind? {
        Kind.allCases.first { new[$0] != nil && new[$0] != old[$0] }
    }

    @ViewBuilder
    private func bar(_ kind: Kind) -> some View {
        switch kind {
        case .habit:
            if let habitReceipt { habitBar(habitReceipt) }
        case .goal:
            if let goalReceipt { goalBar(goalReceipt) }
        case .archive: RoutineArchiveReceiptBar(store: store)
        case .finish: RoutineFinishReceiptBar(store: store)
        case .deletion: TrackDeletionReceiptBar(store: store, domains: [.hydration, .sleep, .mood])
        case .hydration:
            if let receipt = store.hydrationReceipt {
                ReceiptBar(
                    receipt,
                    undo: { Task { await store.undoLastHydration() } },
                    onDismiss: { store.clearHydrationReceipt() }
                )
                .accessibilityIdentifier("track.hydration.receipt")
            }
        }
    }

    private func habitBar(_ pinned: TrackHabitPinnedReceipt) -> some View {
        HabitLogReceiptBar(
            receipt: pinned.receipt,
            undo: { receipt in
                let undone = await pinned.viewModel.undo(receipt)
                // The list may be off screen, so carry a failed Undo here.
                habitReceipt = pinned.viewModel.logReceipt.map {
                    TrackHabitPinnedReceipt(receipt: $0, viewModel: pinned.viewModel)
                }
                return undone
            },
            onDismiss: {
                pinned.viewModel.logReceipt = nil
                habitReceipt = nil
            }
        )
        .id(pinned.receipt.id)
    }

    private func goalBar(_ receipt: GoalTransitionReceipt) -> some View {
        ReceiptBar(
            ActionReceiptPresentation(
                id: receipt.id,
                message: ReceiptCopy.goalTransition(receipt.after.effectiveStatus, title: receipt.after.title)
            ),
            undo: {
                goalReceipt = nil
                Task { await store.undoGoalTransition(receipt) }
            },
            onDismiss: { goalReceipt = nil }
        )
        .accessibilityIdentifier("track.goal.receipt")
    }
}

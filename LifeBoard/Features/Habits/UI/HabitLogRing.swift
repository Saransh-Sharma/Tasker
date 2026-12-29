import LifeBoardDomain
import SwiftUI

/// Today of one habit, as its ring needs it.
struct HabitRingModel: Equatable {
    let habitID: UUID
    let title: String
    let symbolName: String
    let kind: HomeHabitKind
    let family: HabitColorFamily
    let streak: Int
    var isDone = false
    var slippedToday = false
    /// The amount target, when the habit is logged in amounts.
    var target: HabitTarget?
    var amount: Double = 0
    var smallAmount: Double?
    /// "Every day": what a row says before there is anything else to say.
    var schedule: String?

    var goal: Double? { target.flatMap(HabitAmountRule.target(for:)) }

    /// The day counts, on less than the whole target.
    var isSmallToday: Bool {
        guard isDone, let goal, let smallAmount else { return false }
        return amount >= smallAmount && amount < goal
    }

    var reading: HomeHabitCopy.Amount? {
        guard let target, let goal else { return nil }
        return .init(
            value: amount,
            target: goal,
            unit: { if case let .quantitative(_, unit) = target { return unit }; return "" }(),
            isTimed: { if case .timed = target { return true }; return false }()
        )
    }
}

/// The ring for any habit, on any surface: Home's cards, the board, habit
/// detail and Track rows. It picks the kind's own meaning of a tap, a hold and
/// a full ring, so no surface decides them again.
struct HabitLogRing: View {
    let model: HabitRingModel
    var size: HabitProgressRing.Size = .board
    /// Nil on the habit's own screen, where there is nothing to open.
    var onOpen: (() -> Void)?
    let onLog: (HabitAmountChange) async -> Bool

    @Environment(\.colorScheme) private var colorScheme

    private var depth: Int { HomeHabitCopy.shadeDepth(streak: model.streak) }

    /// The habit's colour at its streak's depth; a slip reads neutral, never red.
    private var tint: Color {
        if model.slippedToday { return Color(SemanticColorTokens.inkTertiary) }
        return HabitEverydayPalette.depthColor(for: model.family, depth: depth, colorScheme: colorScheme)
    }

    /// Light ink on the deeper half of the ramp, as the board does.
    private var markTint: Color {
        depth >= 5 ? Color.lifeboard(.textInverse) : Color(SemanticColorTokens.inkPrimary)
    }

    var body: some View {
        if model.kind == .quitLapseOnly {
            // Clean by default: the ring is full and never asks for a log. A
            // slip is recorded from the menu.
            HabitProgressRing(
                title: model.title, value: model.slippedToday ? 0 : 1, target: 1, step: 1, unit: "", isTimed: false,
                size: size, tapBehavior: .perform(onOpen ?? {}), isCheckIn: true, showsCount: false,
                tint: tint, centerSymbol: symbol, holdEnabled: false, showsCompletionDisc: false, onOpen: onOpen,
                onChange: { _ in true }
            )
        } else if let target = model.target, let reading = model.reading {
            HabitProgressRing(
                title: model.title, value: reading.value, target: reading.target, step: HabitAmountRule.step(for: target),
                unit: reading.unit, isTimed: reading.isTimed, size: size, smallValue: model.smallAmount,
                tint: tint, completedMarkTint: markTint, onOpen: onOpen, onChange: onLog
            )
        } else {
            HabitProgressRing(
                title: model.title, value: model.isDone ? 1 : 0, target: 1, step: 1, unit: "", isTimed: false,
                size: size, isCheckIn: true, showsCount: false,
                tint: tint, completedMarkTint: markTint, centerSymbol: symbol, onOpen: onOpen, onChange: onLog
            )
        }
    }

    private var symbol: String? {
        if size == .row { return nil }
        return model.kind.isQuit ? "shield.lefthalf.filled" : model.symbolName
    }
}

/// Everything a habit's name offers when held. The ring never carries it: a
/// context menu's own long press would cut a hold short.
struct HabitLogMenu: View {
    let model: HabitRingModel
    var onOpen: (() -> Void)?
    let onLog: (HabitAmountChange) async -> Bool
    var onEnterAmount: (() -> Void)?
    var onLogSlip: (() -> Void)?
    var onUndoSlip: (() -> Void)?

    var body: some View {
        if let onOpen {
            Button("Open habit", systemImage: "arrow.up.right.square", action: onOpen)
        }
        switch model.kind {
        case .buildAmount:
            amountActions
        case .buildCheckIn, .quitCheckIn:
            if model.isDone {
                Button(model.kind == .quitCheckIn ? "Clear today" : "Mark not done", systemImage: "arrow.uturn.backward") {
                    log(.set(0))
                }
            } else {
                Button(model.kind == .quitCheckIn ? "Check in" : "Mark done", systemImage: "checkmark.circle") {
                    log(.set(1))
                }
            }
        case .quitLapseOnly:
            if model.slippedToday {
                if let onUndoSlip {
                    Button(HomeHabitCopy.undoSlip, systemImage: "arrow.uturn.backward", action: onUndoSlip)
                }
            } else if let onLogSlip {
                Button(HomeHabitCopy.logSlip, systemImage: "arrow.uturn.backward.circle", action: onLogSlip)
            }
        }
    }

    @ViewBuilder
    private var amountActions: some View {
        let leadsWithSmall = model.leadVersion() == .small
        if leadsWithSmall { logSmall }
        if let onEnterAmount {
            Button("Enter amount…", systemImage: "number", action: onEnterAmount)
        }
        if leadsWithSmall == false { logSmall }
        // A press and hold is a gesture a mouse or a keyboard cannot make.
        if let goal = model.goal, model.amount < goal {
            Button("Finish", systemImage: "checkmark.circle") { log(.set(goal)) }
        }
        if let target = model.target, model.amount > 0 {
            Button("Undo last step", systemImage: "arrow.uturn.backward") {
                log(.add(-HabitAmountRule.step(for: target)))
            }
        }
    }

    @ViewBuilder
    private var logSmall: some View {
        if let small = model.smallAmount, model.amount < small {
            Button("Log small", systemImage: "leaf") { log(.set(small)) }
        }
    }

    private func log(_ change: HabitAmountChange) {
        Task { _ = await onLog(change) }
    }
}

/// The receipt for a habit log, with Undo, on the shared bar.
struct HabitLogReceiptBar: View {
    let receipt: HabitLogReceipt
    let undo: (HabitLogReceipt) async -> Bool
    let onDismiss: () -> Void

    var body: some View {
        ReceiptBar(
            ActionReceiptPresentation(id: receipt.id, message: receipt.message),
            undo: {
                Task {
                    // The bar already played the undo haptic and closed.
                    if await undo(receipt) == false { Haptic.fail.play() }
                }
            },
            destination: nil,
            onDismiss: onDismiss
        )
    }
}

extension View {
    /// Shows a habit log's receipt above this view's bottom edge.
    /// `clearsShell` for a pushed screen, which the composer and dock float
    /// over; a sheet covers them.
    func habitLogReceipt(
        _ receipt: Binding<HabitLogReceipt?>,
        clearsShell: Bool,
        undo: @escaping (HabitLogReceipt) async -> Bool
    ) -> some View {
        modifier(HabitLogReceiptPresenter(receipt: receipt, clearsShell: clearsShell, undo: undo))
    }
}

private struct HabitLogReceiptPresenter: ViewModifier {
    @Binding var receipt: HabitLogReceipt?
    let clearsShell: Bool
    let undo: (HabitLogReceipt) async -> Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HabitReceiptInset(clearsShell: clearsShell) {
                    if let receipt {
                        HabitLogReceiptBar(receipt: receipt, undo: undo, onDismiss: { self.receipt = nil })
                            .padding(.horizontal, 16)
                    }
                }
            }
            .animation(InteractionMotion.sheetRise(reduceMotion: reduceMotion), value: receipt == nil)
    }
}

/// A receipt above a habit screen's bottom edge, wherever the screen is
/// scrolled. The content of a bottom `safeAreaInset`; the receipt brings its
/// own side padding.
struct HabitReceiptInset<Receipt: View>: View {
    let clearsShell: Bool
    @ViewBuilder let receipt: Receipt

    @Environment(\.lifeBoardShellBottomClearance) private var shellBottomClearance

    var body: some View {
        VStack(spacing: 0) {
            receipt
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            // The shell's inset stops at the navigation stack. Kept without a
            // receipt too, so the last card scrolls clear.
            Color.clear
                .frame(height: clearsShell ? shellBottomClearance : 0)
                .allowsHitTesting(false)
        }
    }
}

extension HabitBoardViewModel {
    /// Today's ring for a row of `currentRows` (or `boardRows` on this week).
    func ringModel(for row: HabitBoardRowPresentation) -> HabitRingModel {
        let kind = homeKind(for: row.habitID)
        return HabitRingModel(
            habitID: row.habitID,
            title: row.title,
            symbolName: row.iconSymbolName,
            kind: kind,
            family: row.colorFamily,
            streak: row.currentStreak,
            isDone: row.isDoneToday,
            slippedToday: kind == .quitLapseOnly && row.isNotDoneToday,
            target: amountTarget(for: row.habitID),
            amount: todayAmounts[row.habitID] ?? 0,
            smallAmount: smallAmount(for: row.habitID),
            schedule: libraryRow(for: row.habitID).map { HabitFact.schedule(cadence: $0.cadence, config: $0.targetConfig) }
        )
    }
}

extension HabitBoardRowPresentation {
    /// Today was logged as a slip.
    var isNotDoneToday: Bool {
        guard let today = cells.last(where: \.isToday), case .missed = today.state else { return false }
        return true
    }
}

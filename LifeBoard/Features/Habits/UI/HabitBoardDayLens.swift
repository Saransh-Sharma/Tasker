import LifeBoardDomain
import SwiftUI

/// The board's Day lens: today's ring for every habit, grouped.
struct HabitBoardDayLens: View {
    let sections: [HabitBoardGroupedSection]
    @ObservedObject var viewModel: HabitBoardViewModel
    let onSelect: (UUID) -> Void
    let onEnterAmount: (HabitAmountEntryContext) -> Void

    @State private var firstLightTrigger = 0
    @State private var slipCandidate: HabitRingModel?
    @Environment(\.lifeboardLayoutClass) private var layoutClass

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 8) {
                    HabitBoardSectionHeader(section: section)
                    HabitBoardLensRows(isGrid: layoutClass.isPad, rowSpacing: 8) {
                        ForEach(section.rows) { row in card(for: row) }
                    }
                }
            }
        }
        .lifeboardFirstLight(trigger: firstLightTrigger, tint: Color(SemanticColorTokens.foundationSunAccent))
        .onReceive(NotificationCenter.default.publisher(for: .lifeboardFirstLightFired)) { notification in
            guard FirstLightCommitment.source(of: notification) == .habit else { return }
            firstLightTrigger &+= 1
        }
        .confirmationDialog(
            HomeHabitCopy.slipConfirmTitle,
            isPresented: Binding(get: { slipCandidate != nil }, set: { if $0 == false { slipCandidate = nil } }),
            titleVisibility: .visible,
            presenting: slipCandidate
        ) { model in
            Button(HomeHabitCopy.slipConfirmAction) {
                Task {
                    if await viewModel.logSlip(habitID: model.habitID) { Haptic.decline.play() } else { Haptic.fail.play() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(HomeHabitCopy.slipConfirmMessage)
        }
    }

    private func card(for row: HabitBoardRowPresentation) -> some View {
        let model = viewModel.ringModel(for: row)
        let mark = row.cells.last?.markKind(isSmall: model.isSmallToday) ?? .openToday
        return HabitBoardDayCard(
            row: row,
            model: model,
            mark: mark,
            canLog: viewModel.canLogFromBoard,
            onSelect: { onSelect(row.habitID) },
            onLog: { change in await viewModel.log(habitID: row.habitID, change: change) },
            onEnterAmount: model.target.map { target in
                {
                    onEnterAmount(HabitAmountEntryContext(
                        habitID: row.habitID, title: row.title, target: target, current: model.amount
                    ))
                }
            },
            onLogSlip: { slipCandidate = model },
            onUndoSlip: {
                Task {
                    if await viewModel.clearToday(habitID: row.habitID) { Haptic.pick.play() } else { Haptic.fail.play() }
                }
            }
        )
    }
}

/// Logging sits beside the card, not inside it: the ring logs where the habit
/// is listed, and the card itself opens it.
private struct HabitBoardDayCard: View {
    let row: HabitBoardRowPresentation
    let model: HabitRingModel
    let mark: HabitDayMarkKind
    let canLog: Bool
    let onSelect: () -> Void
    let onLog: (HabitAmountChange) async -> Bool
    let onEnterAmount: (() -> Void)?
    let onLogSlip: () -> Void
    let onUndoSlip: () -> Void

    private var accent: Color { HabitEverydayPalette.familyPreview(row.colorFamily) }

    private var reading: String? {
        guard let reading = model.reading, mark != .dayOff else { return nil }
        return HomeHabitCopy.status(
            kind: model.kind, isDoneToday: model.isDone, slippedToday: false, cleanDays: 0, amount: reading
        )
    }

    private var streak: String? {
        row.currentStreak > 0 ? HomeHabitCopy.streakAccessibility(row.currentStreak) : nil
    }

    /// "8 of 8 glasses · done", "Done · 12-day streak", "Open today".
    private var fact: String {
        reading ?? [mark.title, streak].compactMap { $0 }.joined(separator: RowFact.separator)
    }

    var body: some View {
        AdaptiveStack(spacing: 8) {
            openButton
            if canLog {
                HabitLogRing(model: model, size: .board, onOpen: onSelect, onLog: onLog)
                    .accessibilityIdentifier("habitBoard.day.\(model.goal == nil ? "log" : "ring").\(row.habitID.uuidString)")
            }
        }
    }

    private var openButton: some View {
        Button(action: onSelect) {
            HStack(spacing: 12) {
                Image(systemName: row.iconSymbolName)
                    .font(.lifeboard(.body).weight(.semibold))
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .accessibilityHidden(true)
                    .frame(minWidth: 38, minHeight: 38)
                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: Radius.compact, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(row.title)
                        .font(.lifeboard(.body).weight(.medium))
                        .foregroundStyle(Color.lifeboard.textPrimary)
                    // Under the name, not beside it, so the name keeps the width.
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        HabitDayMarkGlyph(kind: mark, tint: accent, side: 14)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                        Text(fact)
                            .font(.lifeboard(.caption1))
                            .monospacedDigit()
                            .foregroundStyle(Color.lifeboard.textSecondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }
            .padding(12)
            .background(HabitBoardFlatSurfaceBackground(cornerRadius: 16))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        // Secondary actions live on the label, never on the ring: the ring's
        // hold is the commitment gesture and a menu would fight it.
        .contextMenu { secondaryActions }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.title)
        .accessibilityValue([mark.accessibilityText, reading, streak].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Opens habit")
        .accessibilityActions { secondaryActions }
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("habitBoard.day.card.\(row.habitID.uuidString)")
    }

    @ViewBuilder
    private var secondaryActions: some View {
        if canLog {
            HabitLogMenu(
                model: model, onOpen: onSelect, onLog: onLog, onEnterAmount: onEnterAmount,
                onLogSlip: onLogSlip, onUndoSlip: onUndoSlip
            )
        } else {
            Button("Open habit", systemImage: "arrow.up.right.square", action: onSelect)
        }
    }
}

/// Lays a lens's cards out as one column on phone and as an adaptive grid on
/// iPad/Mac. A single full-width column on a 1000pt canvas strands the status
/// a screen-width away from the habit name; ~340pt tiles keep each card's
/// name and status within one glance. Plain containers only — no gestures here,
/// so scrolling behaves exactly as it does in the single column.
struct HabitBoardLensRows<Content: View>: View {
    let isGrid: Bool
    let rowSpacing: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        if isGrid {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 340), spacing: 16, alignment: .top)],
                alignment: .leading,
                spacing: 16
            ) {
                content
            }
        } else {
            VStack(alignment: .leading, spacing: rowSpacing) {
                content
            }
        }
    }
}

struct HabitBoardSectionHeader: View {
    let section: HabitBoardGroupedSection

    var body: some View {
        if section.symbolName != nil || section.title != "All habits" {
            // The shared header: one type size and one spacing for section
            // headers across the product (`DESIGN.md`).
            SectionHeader(section.title, symbol: section.symbolName, count: section.rows.count)
        }
    }
}

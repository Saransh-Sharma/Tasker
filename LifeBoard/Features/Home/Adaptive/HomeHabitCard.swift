import SwiftUI
import LifeBoardDomain

/// One habit on Home: its ring in the habit's own colour, its whole name, and
/// one line of state.
///
/// Replaces a 76 pt ring tile that cut every name to a word, drew every habit
/// in the same sage, and said "Hold" to a quit habit. The colour deepens with
/// the streak on the same ramp the Board and Habit Detail use, so a habit
/// looks the same everywhere it appears.
struct HomeHabitCard: View {
    static let width: CGFloat = 164

    let model: HabitRingModel
    var period: HomeHabitCopy.PeriodProgress?
    /// `nil` fills the offered width: the stacked layout at accessibility sizes.
    var fixedWidth: CGFloat? = HomeHabitCard.width
    let onOpen: () -> Void
    let onLog: (HabitAmountChange) async -> Bool
    var onEnterAmount: (() -> Void)?
    let onLogSlip: () -> Void
    let onUndoSlip: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var firstLightTrigger = 0

    private var kind: HomeHabitKind { model.kind }

    private var status: String {
        HomeHabitCopy.status(
            kind: kind,
            isDoneToday: model.isDone,
            slippedToday: model.slippedToday,
            cleanDays: model.streak,
            amount: model.leadReading(),
            period: period
        )
    }

    /// The habit's colour at its streak's depth; a slip reads neutral, never red.
    private var tint: Color {
        if model.slippedToday { return Color(SemanticColorTokens.inkTertiary) }
        return HabitEverydayPalette.depthColor(
            for: model.family, depth: HomeHabitCopy.shadeDepth(streak: model.streak), colorScheme: colorScheme
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                ring
                Spacer(minLength: 4)
                badge
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(model.title)
                    .lifeboardFont(.support)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    // Three lines with the space reserved, so a real name
                    // ("Choose tomorrow's top priority before bed") reads whole
                    // and cards in a row still align; the stacked layout at
                    // accessibility sizes never truncates.
                    .modifier(ReservedLines(count: 3, unlimited: dynamicTypeSize.isAccessibilitySize))
                    .fixedSize(horizontal: false, vertical: true)
                Text(status)
                    .lifeboardFont(.meta)
                    .monospacedDigit()
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    // Two lines reserved: "Slip logged today"
                    // and "8 of 8 glasses · done" never change a card's height.
                    .modifier(ReservedLines(count: 2, unlimited: dynamicTypeSize.isAccessibilitySize))
                    .contentTransition(.numericText())
                    .accessibilityHidden(true)
            }
            // The day's first completion lights the words of the card it
            // happened on. Text only: the sweep re-identifies what it wraps,
            // and the ring beside it holds gesture state.
            .lifeboardFirstLight(trigger: firstLightTrigger, tint: Color(SemanticColorTokens.foundationSunAccent))
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            // The menu lives on the words, never on the ring: a context menu's
            // own long press would cut a hold short half-way through.
            .contextMenu {
                HabitLogMenu(
                    model: model, onOpen: onOpen, onLog: onLog, onEnterAmount: onEnterAmount,
                    onLogSlip: onLogSlip, onUndoSlip: onUndoSlip
                )
            }
        }
        .padding(12)
        .frame(width: fixedWidth, alignment: .topLeading)
        .frame(maxWidth: fixedWidth == nil ? .infinity : nil, alignment: .topLeading)
        .lifeBoardWidgetGlass(.resting, cornerRadius: Radius.card, homeTile: true)
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        // The whole card opens the habit; the ring logs it.
        .onTapGesture(perform: onOpen)
        .hoverableCard(cornerRadius: Radius.card)
        .onReceive(NotificationCenter.default.publisher(for: .lifeboardFirstLightFired)) { notification in
            guard FirstLightCommitment.source(of: notification) == .habit,
                  notification.userInfo?["habitID"] as? String == model.habitID.uuidString else { return }
            firstLightTrigger &+= 1
        }
        .animation(MotionProfile.localState.animation(reduceMotion: false), value: status)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.habitsToday.card.\(model.habitID.uuidString)")
    }

    // MARK: Ring

    private var ring: some View {
        HabitLogRing(model: model, size: .card, onOpen: onOpen, onLog: onLog)
            .accessibilityValue(ringAccessibilityValue)
            .accessibilityHint(
                HomeHabitCopy.showsStreakBadge(kind: kind, streak: model.streak) ? HomeHabitCopy.streakAccessibility(model.streak) : ""
            )
            .modifier(HomeHabitSlipActions(kind: kind, slippedToday: model.slippedToday, onLogSlip: onLogSlip, onUndoSlip: onUndoSlip))
            .accessibilityIdentifier("home.habitsToday.ring.\(model.habitID.uuidString)")
    }

    /// Check-ins and amounts keep the values the ring has always reported;
    /// quit habits say what their ring actually means.
    private var ringAccessibilityValue: String {
        switch kind {
        case .buildAmount:
            model.reading.map {
                HabitRingGeometry.accessibilityValue(value: $0.value, target: $0.target, unit: $0.unit, isTimed: $0.isTimed)
            } ?? doneText
        case .buildCheckIn:
            period.map { "\(doneText), \($0.text)" } ?? doneText
        case .quitCheckIn, .quitLapseOnly:
            status
        }
    }

    private var doneText: String { model.isDone ? String(localized: "Done") : String(localized: "Not done") }

    // MARK: Badge

    @ViewBuilder
    private var badge: some View {
        HStack(spacing: 4) {
            if kind == .buildAmount {
                Image(systemName: model.symbolName)
                    .foregroundStyle(tint)
            }
            if HomeHabitCopy.showsStreakBadge(kind: kind, streak: model.streak) {
                Image(systemName: "flame.fill")
                    .foregroundStyle(tint)
                Text("\(model.streak)")
                    .monospacedDigit()
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .contentTransition(.numericText())
            }
        }
        .lifeboardFont(.meta)
        .accessibilityHidden(true)
    }
}

/// A fixed number of lines with the space reserved, or no limit at all.
private struct ReservedLines: ViewModifier {
    let count: Int
    let unlimited: Bool

    func body(content: Content) -> some View {
        if unlimited {
            content.lineLimit(nil)
        } else {
            content.lineLimit(count, reservesSpace: true)
        }
    }
}

/// VoiceOver's way to log or undo a slip, which sighted people reach through
/// the card's menu.
private struct HomeHabitSlipActions: ViewModifier {
    let kind: HomeHabitKind
    let slippedToday: Bool
    let onLogSlip: () -> Void
    let onUndoSlip: () -> Void

    func body(content: Content) -> some View {
        if kind == .quitLapseOnly {
            content
                .accessibilityAction(named: slippedToday ? HomeHabitCopy.undoSlip : "Log a slip") {
                    slippedToday ? onUndoSlip() : onLogSlip()
                }
        } else {
            content
        }
    }
}

/// The row's last stop: the Board, where every habit and its history live.
struct HomeHabitsAllHabitsCard: View {
    var fixedWidth: CGFloat? = 108
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "arrow.right")
                    .lifeboardFont(.headline)
                Spacer(minLength: 0)
                Text(HomeHabitCopy.allHabits)
                    .lifeboardFont(.support)
                    .fontWeight(.semibold)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            .padding(12)
            .frame(width: fixedWidth, alignment: .topLeading)
            .frame(maxWidth: fixedWidth == nil ? .infinity : nil, minHeight: 44, maxHeight: fixedWidth == nil ? nil : .infinity, alignment: .topLeading)
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    // Visible against paper at every daypart: the hairline
                    // token disappeared on the evening wash.
                    .strokeBorder(Color(SemanticColorTokens.inkTertiary).opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            }
            .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens all habits")
        .accessibilityIdentifier("home.habitsToday.allHabits")
    }
}

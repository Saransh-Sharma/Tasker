import LifeBoardTokens
import SwiftUI

/// One action behind a row swipe.
@MainActor
public struct SwipeAction {
    public let title: String
    public let systemImage: String
    public let role: ButtonRole?
    /// Played once `perform` returns. Pass `nil` when `perform` can be refused
    /// and plays its own outcome, so a refusal never feels like a success.
    public let haptic: Haptic?
    public let perform: @MainActor () async -> Void

    public init(
        title: String,
        systemImage: String,
        role: ButtonRole? = nil,
        haptic: Haptic? = .commit,
        perform: @escaping @MainActor () async -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.role = role
        self.haptic = haptic
        self.perform = perform
    }

    var tint: Color {
        role == .destructive ? Color.lifeboard.statusDanger : Color.lifeboard.accentPrimary
    }
}

/// Swipe actions for a row that does not live in a `List`.
///
/// One leading action and up to two trailing ones; a second trailing action
/// commits at twice the distance of the first. Every action is also a named
/// accessibility action. The swipe is an accelerator, so callers still offer the
/// same actions somewhere visible, such as a menu.
///
/// The drag runs beside the scroll view's own gesture and judges its direction
/// once, at 12 pt. A drag that starts out vertical stays a scroll until the
/// finger lifts.
public struct SwipeActionRow<Content: View>: View {
    private enum Engagement {
        case undecided
        case engaged
        case refused
    }

    private let leading: SwipeAction?
    private let trailing: [SwipeAction]
    private let content: Content

    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @GestureState private var isDragging = false
    @State private var engagement = Engagement.undecided
    @State private var rowWidth: CGFloat = 0
    @State private var containerMaxX: CGFloat?
    @State private var offset: CGFloat = 0
    @State private var armed = SwipeRowOutcome.none
    /// Actions already felt in this drag, so wavering on the line plays once.
    @State private var felt: Set<SwipeRowOutcome> = []
    /// Kept after the row closes, so the label can shrink away with it.
    @State private var revealedEdge = SwipeRowEdge.trailing
    @State private var revealedIndex = 0
    @State private var isPerforming = false

    public init(
        leading: SwipeAction? = nil,
        trailing: [SwipeAction] = [],
        @ViewBuilder content: () -> Content
    ) {
        self.leading = leading
        self.trailing = Array(trailing.prefix(SwipeRowResolver.maximumTrailingActions))
        self.content = content()
    }

    private var reduceMotion: Bool { MotionOverride.resolve(systemReduceMotion) }

    private var resolver: SwipeRowResolver {
        SwipeRowResolver(
            rowWidth: rowWidth,
            containerMaxX: containerMaxX,
            layoutDirection: layoutDirection,
            hasLeading: leading != nil,
            trailingCount: trailing.count
        )
    }

    /// 0 at rest, 1 at the first commit distance.
    private var progress: Double {
        guard rowWidth > 0 else { return 0 }
        return min(1, Double(abs(offset) / (rowWidth * SwipeRowResolver.commitFraction)))
    }

    public var body: some View {
        content
            // Lifting the finger after a sideways drag must not also press a
            // button the drag happened to start on.
            .disabled(engagement == .engaged)
            .opacity(reduceMotion ? 1 - progress : 1)
            .offset(x: reduceMotion ? 0 : offset)
            .background { revealedLabel }
            .contentShape(Rectangle())
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
            .onGeometryChange(for: CGFloat?.self) { proxy in
                proxy.bounds(of: .scrollView(axis: .vertical)).map {
                    proxy.frame(in: .global).minX + $0.maxX
                }
            } action: { containerMaxX = $0 }
            .simultaneousGesture(drag)
            .onChange(of: isDragging) { _, dragging in
                // Also covers a drag the system cancels, which never ends.
                if dragging == false { finishDrag() }
            }
            .modifier(SwipeRowVoiceOverActions(
                actions: [leading].compactMap { $0 } + trailing,
                perform: run
            ))
    }

    @ViewBuilder
    private var revealedLabel: some View {
        if let action = action(on: revealedEdge, index: revealedIndex) {
            SwipeActionLabel(action: action, isArmed: armed != .none)
                .frame(width: reduceMotion ? nil : max(0, abs(offset) - 8))
                .clipped()
                .opacity(reduceMotion ? progress : (offset == 0 ? 0 : 1))
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity,
                    alignment: revealedEdge == .leading ? .leading : .trailing
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: SwipeRowResolver.minimumTravel, coordinateSpace: .global)
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                guard isPerforming == false else { return }
                let resolver = self.resolver
                if engagement == .undecided {
                    engagement = resolver.engages(
                        translation: value.translation,
                        startX: value.startLocation.x
                    ) ? .engaged : .refused
                }
                guard engagement == .engaged else { return }
                follow(value, resolver: resolver)
            }
            .onEnded { value in
                if engagement == .engaged, isPerforming == false {
                    commit(resolver.outcome(
                        translation: value.translation,
                        startX: value.startLocation.x,
                        isReleased: true
                    ))
                }
                finishDrag()
            }
    }

    private func follow(_ value: DragGesture.Value, resolver: SwipeRowResolver) {
        offset = resolver.contentOffset(for: value.translation.width)
        if let edge = resolver.edge(forOffset: value.translation.width) { revealedEdge = edge }
        let outcome = resolver.outcome(
            translation: value.translation,
            startX: value.startLocation.x,
            isReleased: false
        )
        switch outcome {
        case .armedLeading, .armedTrailing:
            armed = outcome
            if felt.insert(outcome).inserted { Haptic.threshold.play() }
        default:
            armed = .none
        }
        if case .armedTrailing(let index) = outcome { revealedIndex = index } else { revealedIndex = 0 }
    }

    private func commit(_ outcome: SwipeRowOutcome) {
        switch outcome {
        case .commitLeading:
            if let leading { run(leading) }
        case .commitTrailing(let index):
            if trailing.indices.contains(index) { run(trailing[index]) }
        case .none, .revealing, .armedLeading, .armedTrailing:
            break
        }
    }

    /// The row holds where it was released until the action returns, then closes.
    private func run(_ action: SwipeAction) {
        guard isPerforming == false else { return }
        isPerforming = true
        Task { @MainActor in
            await action.perform()
            action.haptic?.play()
            isPerforming = false
            close()
        }
    }

    /// Runs one turn later, so the end of a drag is always handled before its
    /// cancellation, whichever SwiftUI reports first.
    private func finishDrag() {
        Task { @MainActor in
            engagement = .undecided
            felt = []
            if isPerforming == false { close() }
        }
    }

    private func close() {
        guard offset != 0 || armed != .none else { return }
        withAnimation(InteractionMotion.dragRelease(reduceMotion: systemReduceMotion)) {
            offset = 0
            armed = .none
        }
    }

    private func action(on edge: SwipeRowEdge, index: Int) -> SwipeAction? {
        switch edge {
        case .leading: leading
        case .trailing: trailing.indices.contains(index) ? trailing[index] : nil
        }
    }
}

private struct SwipeActionLabel: View {
    let action: SwipeAction
    let isArmed: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: action.systemImage)
                .symbolVariant(isArmed ? .fill : .none)
            // The icon stands alone where the words would not fit the gap; the
            // title is still the accessibility action's name.
            if dynamicTypeSize.isAccessibilitySize == false {
                Text(action.title)
            }
        }
        .lifeboardFont(.buttonSmall)
        .foregroundStyle(action.tint)
        .fixedSize()
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .background(
            action.tint.opacity(isArmed ? 0.24 : 0.12),
            in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
        )
        .lifeBoardMotion(.localState, value: isArmed)
    }
}

/// `accessibilityAction(named:)` cannot be applied from a loop in a
/// `ViewBuilder`, so the actions are folded on, as `DirectionalDeck` does.
private struct SwipeRowVoiceOverActions: ViewModifier {
    let actions: [SwipeAction]
    let perform: @MainActor (SwipeAction) -> Void

    func body(content: Content) -> some View {
        actions.reduce(AnyView(content)) { partial, action in
            AnyView(partial.accessibilityAction(named: Text(action.title)) { perform(action) })
        }
    }
}

#Preview("Swipe action row") {
    ScrollView {
        VStack(spacing: 8) {
            ForEach(["Write spec", "Call the bank", "Water plants"], id: \.self) { title in
                SwipeActionRow(
                    leading: SwipeAction(title: "Done", systemImage: "checkmark.circle") {},
                    trailing: [
                        SwipeAction(title: "Tomorrow", systemImage: "sunrise") {},
                        SwipeAction(title: "Delete", systemImage: "trash", role: .destructive) {}
                    ]
                ) {
                    OpenRow(title: title, metadata: "3:00 PM", depth: .resting, open: {})
                }
            }
        }
        .padding(16)
    }
}

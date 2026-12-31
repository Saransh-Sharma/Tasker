import LifeBoardDomain
import SwiftUI

/// Only this control owns a vertical gesture. The rest of both cards stays
/// part of Home’s scroll view, including all of the expanded deadline list.
struct HomeStackPager: View {
    enum Kind { case now, deadlines }
    let kind: Kind
    let index: Int
    let count: Int
    let stacks: HomeCardStacks
    let turn: (Int) -> Void
    @State private var capturedTurn: ((Int) -> Void)?
    @GestureState private var touching = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        if count > 1 {
            accessibleRail
                .onKeyPress(.upArrow) { advance(-1) }
                .onKeyPress(.downArrow) { advance(1) }
                .onKeyPress(.return) { advance(1) }
                .onKeyPress(.space) { advance(1) }
                .onChange(of: touching) { _, active in if !active { release() } }
                .onDisappear { release() }
        }
    }

    private var accessibleRail: some View {
        rail
            .highPriorityGesture(swipeOrTap)
            .focusable()
            .hoverEffect(.highlight)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(kind == .now ? String(localized: "Now cards") : String(localized: "Deadlines"))
            .accessibilityValue("\(index + 1) of \(count)")
            .accessibilityAction { turn(1) }
            .accessibilityAction(named: "Next card") { turn(1) }
            .accessibilityAction(named: "Previous card") { turn(-1) }
            .accessibilityIdentifier(kind == .now ? "home.now.pager" : "home.deadlines.pager")
    }

    private var rail: some View {
        let dots = min(5, count)
        let visible = min(index, max(2, index + dots - count))
        return HStack(spacing: 4) {
            VStack(spacing: 4) {
                ForEach(0..<dots, id: \.self) { dot in
                    Capsule()
                        .fill(dot == visible ? Color.lifeboard(.textPrimary) : Color.clear)
                        .overlay { Capsule().stroke(Color.lifeboard(.textSecondary), lineWidth: 1) }
                        .frame(width: 4, height: dot == visible ? 8 : 4)
                }
            }
            if kind == .now {
                Text("\(index + 1)/\(count)")
                    .font(.callout.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .fixedSize()
                    .padding(.horizontal, 4)
                    .padding(.vertical, 4)
                    .background(Color.lifeboard(.bgElevated), in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
            }
        }
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }

    private var swipeOrTap: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, active, _ in active = true }
            .onChanged { _ in
                guard isEnabled, capturedTurn == nil else { return }
                capturedTurn = turn
                stacks.isPaging = true
            }
            .onEnded { value in
                defer { release() }
                guard isEnabled, let capturedTurn else { return }
                let distance = value.translation
                if abs(distance.height) >= 12, abs(distance.height) > abs(distance.width) {
                    capturedTurn(distance.height < 0 ? 1 : -1)
                } else if abs(distance.height) < 8, abs(distance.width) < 8 {
                    capturedTurn(1)
                }
            }
    }

    private func release() {
        if capturedTurn != nil { stacks.isPaging = false }
        capturedTurn = nil
    }

    private func advance(_ step: Int) -> KeyPress.Result {
        guard isEnabled else { return .ignored }
        turn(step)
        return .handled
    }
}

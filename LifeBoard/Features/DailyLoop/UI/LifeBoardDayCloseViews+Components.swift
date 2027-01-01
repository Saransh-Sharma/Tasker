import SwiftUI

extension DayCloseRoute {
    // MARK: - Shared

    var backdrop: some View {
        Color(SemanticColorTokens.foundationCanvas)
            .lifeboardPaperGrain()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    func supportLine(_ text: String) -> some View {
        Text(text)
            .lifeboardFont(.support)
            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Pinned action

/// The screen's one button, above the shell's composer and dock wherever the
/// list is scrolled. The shell's own inset stops at the navigation stack.
struct DayRitualPinnedAction<Action: View>: ViewModifier {
    /// Hidden while typing, when the keyboard needs the room.
    let isShown: Bool
    @ViewBuilder let action: () -> Action
    @Environment(\.lifeBoardShellBottomClearance) private var shellBottomClearance

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if isShown {
                    action()
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                    Color.clear
                        .frame(height: shellBottomClearance)
                        .allowsHitTesting(false)
                }
            }
        }
    }
}

// MARK: - Deck card

struct DayCloseCard: View {
    let task: PlanningTaskSummary
    let armedDirection: DeckDirection?
    var carryLabel = String(localized: "Tomorrow")

    private var armed: DayCloseDirection? {
        armedDirection.flatMap {
            DeckPhysics.action(for: $0, candidates: DayCloseDirection.allCases)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(task.title)
                .lifeboardFont(.sectionTitle)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .multilineTextAlignment(.leading)

            // The armed direction has to be visible before the finger lifts. A
            // gesture that mutates the plan and cannot be seen resolving is a
            // guess, not a decision.
            if let armed {
                Label(armed == .tomorrow ? carryLabel : armed.title, systemImage: armed.symbolName)
                    .lifeboardFont(.support)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            } else if let fact = RowFact.text(for: task) {
                Text(fact)
                    .lifeboardFont(.support)
                    .monospacedDigit()
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
        .padding(20)
        .lifeBoardClaySurface(armedDepth, cornerRadius: Radius.largeCard)
        // Preview the consequence while the finger is still down: receding when
        // it is being put off, starting to erode when it is being let go.
        // Nothing here is persisted; returning to centre takes it back.
        .scaleEffect(previewScale, anchor: .center)
        .opacity(previewOpacity)
        .lifeboardDissolveAway(progress: erosionPreview, tint: releaseTint)
        .lifeBoardMotion(.deckSettle, value: armed)
    }

    /// Warm rather than alarming: releasing something is a legitimate outcome,
    /// not a failure, and the anti-guilt law puts no punitive red on this path.
    private var releaseTint: Color {
        Color(SemanticColorTokens.foundationApricotAccent)
    }

    /// A hint of erosion, never enough to hide the title being decided about.
    private var erosionPreview: Double {
        armed == .release ? 0.22 : 0
    }

    private var previewScale: CGFloat {
        switch armed {
        // Being put off — the card steps back.
        case .someday: 0.955
        // Being carried forward — it leans in.
        case .tomorrow: 1.012
        default: 1
        }
    }

    private var previewOpacity: Double {
        armed == .someday ? 0.82 : 1
    }

    /// `.doneAnyway` is not a *change*: the work already happened and only the
    /// record is catching up. So the card stops floating and settles onto the
    /// canvas. Deliberately not `CompletionMark`: that is success feedback, and
    /// arming is not a persisted state.
    private var armedDepth: ClayDepth {
        armed == .doneAnyway ? .resting : .raised
    }
}

// MARK: - Direction pad

/// The four directions, always visible and always tappable.
///
/// The deck's flick is an accelerator. This is the equal path, and it is what
/// makes the gesture legible in the first place.
struct DayCloseDirectionPad: View {
    var carryLabel = String(localized: "Tomorrow")
    let onSelect: (DayCloseDirection) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var pairs: [[DayCloseDirection]] {
        let all = DayCloseDirection.allCases
        return stride(from: 0, to: all.count, by: 2).map { Array(all[$0..<min($0 + 2, all.count)]) }
    }

    var body: some View {
        // The labels are the decision, so the grid folds before one is cut:
        // four across, then two by two, then one under another.
        if dynamicTypeSize.isAccessibilitySize {
            column
        } else {
            ViewThatFits(in: .horizontal) {
                row(DayCloseDirection.allCases)
                VStack(spacing: 8) {
                    ForEach(pairs, id: \.self) { row($0) }
                }
                column
            }
        }
    }

    private var column: some View {
        VStack(spacing: 8) {
            ForEach(DayCloseDirection.allCases, id: \.self) { button($0, isFixed: false) }
        }
    }

    private func row(_ directions: [DayCloseDirection]) -> some View {
        HStack(spacing: 8) {
            ForEach(directions, id: \.self) { button($0, isFixed: true) }
        }
    }

    private func button(_ direction: DayCloseDirection, isFixed: Bool) -> some View {
        Button { onSelect(direction) } label: {
            VStack(spacing: 4) {
                Image(systemName: direction.symbolName)
                    .accessibilityHidden(true)
                Text(direction == .tomorrow ? carryLabel : direction.title)
                    .lifeboardFont(.meta)
                    .fixedSize(horizontal: isFixed, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.lifeBoardChip)
        .accessibilityIdentifier("dayClose.direction.\(direction.rawValue)")
    }
}

// MARK: - Energy

/// "Energy 1 2 3 4 5". Nothing is chosen until the person chooses; choosing the
/// same number again clears it.
struct DayCloseEnergyRow: View {
    @Binding var energy: Int?

    var body: some View {
        AdaptiveStack(spacing: 12, stackedSpacing: 8) {
            Text("Energy")
                .lifeboardFont(.body)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { level($0) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Energy")
        .accessibilityIdentifier("dayClose.reflect.energy")
    }

    private func level(_ value: Int) -> some View {
        let isChosen = energy == value
        return Button {
            energy = isChosen ? nil : value
            Haptic.pick.play()
        } label: {
            Text(verbatim: "\(value)")
                .lifeboardFont(isChosen ? .headline : .body)
                .monospacedDigit()
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .frame(minWidth: 44, minHeight: 44)
                .lifeBoardClaySurface(isChosen ? .raised : .well, cornerRadius: Radius.pill)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(value) out of 5")
        .accessibilityAddTraits(isChosen ? [.isSelected] : [])
        .accessibilityIdentifier("dayClose.reflect.energy.\(value)")
    }
}

extension View {
    /// Use the shared material for each of the ritual's cards.
    func dayCloseCard() -> some View {
        self
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lifeBoardWidgetGlass(.raised, cornerRadius: Radius.card)
    }

    func dayRitualPinnedAction<Action: View>(
        isShown: Bool,
        @ViewBuilder action: @escaping () -> Action
    ) -> some View {
        modifier(DayRitualPinnedAction(isShown: isShown, action: action))
    }
}

import SwiftUI

/// The repair deck: one proposal at a time, named, with each answer shown once.
///
/// The answers are buttons. A flick still picks one of the first four, lighting
/// the button it would press; it used to have its own pad of labels, which
/// showed the same choices twice.
///
/// Extracted from `PlanRootView` so Home's loop spine can offer the
/// same deck for the same drift. It deliberately owns no store — the caller
/// supplies the proposals and receives the chosen action, because Plan and Home
/// resolve a repair through different paths. Plan hands the action to its
/// `PlanStore` to stage a scenario; Home has no scenario coordinator, so it
/// routes the person to Plan instead of silently doing nothing.
///
/// Drag state lives here rather than in the caller: it is deck mechanics, and
/// two hosts sharing one `@State` offset would fight over it.
struct PlanRepairDeck: View {
    let proposals: [PlanRepairProposal]
    /// Shown above the card. `nil` where the host already has a heading — the
    /// spine titles the stage "Worth a look" and a second header under it would
    /// name the same thing twice.
    var header: String?
    /// The day the proposals came from, which is where the work's name and
    /// planned time are.
    let snapshot: PlanDaySnapshot?
    let onAction: (PlanRepairAction, PlanRepairProposal?) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragOffset: CGSize = .zero
    @State private var snapAction: PlanRepairAction?
    /// `triageSettle` is the effect `DESIGN.md` names for "Inbox, Rescue, and
    /// repair decks". Inbox and Rescue had it; this deck, which is the third
    /// one named, did not.
    @State private var triageSettleTrigger = 0
    @State private var triageSettleDirection = 1.0

    init(
        proposals: [PlanRepairProposal],
        snapshot: PlanDaySnapshot?,
        header: String? = "Plan repair",
        onAction: @escaping (PlanRepairAction, PlanRepairProposal?) -> Void
    ) {
        self.proposals = proposals
        self.header = header
        self.snapshot = snapshot
        self.onAction = onAction
    }

    private var proposal: PlanRepairProposal? { proposals.first }

    private var visibleActions: [PlanRepairAction] {
        Self.visibleActions(
            for: proposal,
            laterTodayFits: Self.laterTodayFits(proposal, in: snapshot, now: Date())
        )
    }

    private var dragCandidates: [PlanRepairAction] {
        // With the flagship stage off the deck keeps its original two
        // directions, so the rollback is a genuine return to the previous
        // behaviour.
        let directionCount = V2FeatureFlags.taskProjectFlagshipV1Enabled
            ? PlanRepairDeckDragResolver.Direction.allCases.count
            : 2
        return Array(visibleActions.filter { $0 != .askEva }.prefix(directionCount))
    }

    var body: some View {
        let candidates = dragCandidates
        let actions = visibleActions
        VStack(alignment: .leading, spacing: 12) {
            if let header {
                SectionHeader(header, symbol: "wand.and.stars")
            }
            subjectText
            OptionFlow(spacing: 8) {
                ForEach(actions, id: \.self) { action in
                    Button(Self.actionTitle(action), systemImage: Self.actionSymbol(action)) {
                        onAction(action, proposal)
                    }
                    .buttonStyle(.lifeBoardChip)
                    // The flick's only cue: the choice it would commit.
                    .overlay {
                        Capsule()
                            .stroke(Color(SemanticColorTokens.foundationApricotInk), lineWidth: 2)
                            .opacity(snapAction == action ? 1 : 0)
                            .allowsHitTesting(false)
                    }
                    .lifeBoardMotion(.directManipulation, value: snapAction == action)
                }
            }
        }
        // Expanded from `foundationClayCard()`, which is fileprivate to
        // `LifeBoardPlanViews.swift` and already has one duplicate elsewhere.
        // Inlining keeps this identical without minting a third copy.
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Color.clear)
                .lifeboardTriageSettle(
                    trigger: triageSettleTrigger,
                    direction: triageSettleDirection
                )
                .allowsHitTesting(false)
        }
        .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
        // Resolving one proposal used to appear to conjure another; the deck
        // depth says up front how many are queued.
        .lifeBoardDeckDepth(remaining: proposals.count)
        // Vertical travel is no longer decorative, so it tracks the finger as
        // openly as horizontal travel does.
        .offset(x: dragOffset.width * 0.22, y: dragOffset.height * 0.22)
        .scaleEffect(dragOffset == .zero ? 1 : 1.012)
        .animation(reduceMotion ? nil : LifeBoardAnimation.directManipulation, value: dragOffset)
        .simultaneousGesture(repairGesture(candidates: candidates))
        .modifier(
            PlanRepairAccessibilityActions(
                candidates: actions,
                title: Self.actionTitle,
                perform: { onAction($0, proposal) }
            )
        )
        // A container first: a bare identifier here was stamped onto every
        // child and hid the buttons' own names from UI tests.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan.repair")
    }

    /// The work and when it was planned, or the day's own reason when the
    /// proposal is not about one piece of work.
    @ViewBuilder
    private var subjectText: some View {
        if let subject = PlanRepairSubject.resolve(proposal, in: snapshot) {
            VStack(alignment: .leading, spacing: 4) {
                Text(subject.title)
                    .font(.headline)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    .lineLimit(2)
                if let detail = subject.detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("plan.repair.subject")
        } else {
            Text(proposal?.explanation ?? Self.emptyDeckExplanation)
                .font(.subheadline)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
        }
    }

    private func repairGesture(candidates: [PlanRepairAction]) -> some Gesture {
        let proposal = proposal
        return DragGesture(minimumDistance: 14)
            .onChanged { value in
                dragOffset = value.translation
                let candidate = PlanRepairDeckDragResolver.action(
                    translation: value.translation,
                    predictedEndTranslation: value.predictedEndTranslation,
                    candidates: candidates
                )
                if candidate != nil, snapAction == nil { Haptic.threshold.play() }
                snapAction = candidate
            }
            .onEnded { value in
                let direction = PlanRepairDeckDragResolver.direction(
                    translation: value.translation,
                    predictedEndTranslation: value.predictedEndTranslation
                )
                let action = direction.flatMap {
                    PlanRepairDeckDragResolver.action(for: $0, candidates: candidates)
                }
                snapAction = nil
                let animationsOff = LifeBoardAnimation.animationsDisabled(reduceMotion: reduceMotion)
                guard let action, let direction else {
                    withAnimation(MotionProfile.directManipulation.animation(reduceMotion: reduceMotion)) {
                        dragOffset = .zero
                    }
                    return
                }
                Haptic.settle.play()
                triageSettleDirection = direction == .left ? -1 : 1
                triageSettleTrigger &+= 1
                guard animationsOff == false else {
                    dragOffset = .zero
                    onAction(action, proposal)
                    return
                }
                withAnimation(LifeBoardAnimation.panelOut) {
                    // The card leaves the way it was thrown, so the gesture and
                    // the result read as one motion.
                    dragOffset = PlanRepairDeckDragResolver.exitOffset(for: direction)
                } completion: {
                    // Commits on the animation's real completion. This was a
                    // hardcoded 0.18 s `asyncAfter`, which mutated the plan while
                    // the card was still on screen whenever the device ran slow.
                    dragOffset = .zero
                    onAction(action, proposal)
                }
            }
    }

    // MARK: - Naming

    static let emptyDeckExplanation = String(localized: "Your day changed. Pick what moves.")

    static func actionTitle(_ action: PlanRepairAction) -> String {
        PlanRepairCopy.title(action)
    }

    static func actionSymbol(_ action: PlanRepairAction) -> String {
        switch action {
        case .resume: "play.fill"
        case .moveLaterToday: DecisionDestination.laterToday.systemImage
        case .moveToAnotherDay: DecisionDestination.tomorrow.systemImage
        case .split: "rectangle.split.2x1"
        case .defer: "tray"
        case .leaveUnchanged: "minus.circle"
        case .askEva: "sparkles"
        }
    }
}

/// Every choice, including those a flick reaches, by name for VoiceOver.
struct PlanRepairAccessibilityActions: ViewModifier {
    let candidates: [PlanRepairAction]
    let title: (PlanRepairAction) -> String
    let perform: (PlanRepairAction) -> Void

    /// One VoiceOver action per *existing* candidate.
    ///
    /// This used to publish four fixed slots, so a deck offering two repairs
    /// still announced "Apply third repair" and "Apply fourth repair", both of
    /// which did nothing when chosen. `DESIGN.md` asks every gesture direction
    /// for a real VoiceOver action, not a placeholder for one.
    func body(content: Content) -> some View {
        content
            .accessibilityActions {
                ForEach(candidates, id: \.self) { candidate in
                    Button(title(candidate)) { perform(candidate) }
                }
            }
    }
}

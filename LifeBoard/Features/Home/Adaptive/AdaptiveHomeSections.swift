import SwiftUI
import LifeBoardDomain

struct HomeSectionHeading: View {
    let title: String
    var state: String?
    let palette: DaypartPalette

    init(
        _ title: String,
        state: String? = nil,
        palette: DaypartPalette
    ) {
        self.title = title
        self.state = state
        self.palette = palette
    }

    // Section headings sit on the landscape, outside the cards.
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(Typography.sectionTitle())
                .nightSkyAwareForeground(palette.color(for: .foreground))
            if let state {
                Text(state)
                    .font(.footnote.weight(.medium))
                    .nightSkyAwareForeground(
                        palette.color(for: .foregroundSecondary),
                        inverse: Color(SemanticColorTokens.foundationOnScenicDarkSecondary)
                    )
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The card-building closures a placement section needs from Home. Captured
/// once per `body` so the sections stay free of Home's own state.
struct HomeDashboardCardBuilders {
    let resolvedKind: (DashboardWidgetPlacementValue) -> DashboardWidgetKind
    let effectivePreset: (WidgetSizePreset) -> WidgetSizePreset
    let layoutRevision: (DashboardWidgetPlacementValue, DashboardWidgetKind, WidgetSizePreset) -> DashboardLayoutRevision
    let scrollEntranceIntensity: (DashboardWidgetPlacementValue) -> CGFloat
    let makeWidget: (DashboardWidgetPlacementValue, DashboardWidgetKind, WidgetSizePreset) -> HomeDashboardWidget
}

/// Home's hero region: the Now card, or a context card where
/// `HomeNowPresentation` says one leads, plus the
/// receipt for a suppressed suggestion. Its identifier stays on the region.
struct AdaptiveHomeNowSection: View {
    let lead: HomeNowPresentation.Lead
    let now: HomeNow?
    let store: AdaptiveHomeStore
    let lifeOSStore: HomeLifeOSProjectionStore
    let router: AppRouter
    let captureRouter: CaptureRouter
    let palette: DaypartPalette
    let showsHeading: Bool
    let state: String?
    let pager: HomeStackPager?
    let stacks: HomeCardStacks
    let canAct: (HomeNowID) -> Bool
    @Binding var contextReasonCandidate: HomeContextCandidate?
    @Binding var contextSuppressionReceipt: ActionReceiptPresentation?
    @Binding var suppressedContext: HomeContextCandidate?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsHeading {
                HomeSectionHeading("Now", state: state, palette: palette)
                // Under the spine, the spine says this for every stage.
                HomeLoadFailureNotice(lifeOSStore: lifeOSStore)
            }
            switch lead {
            case .focusWidget:
                // With nothing loaded to lead with, the notice stands alone.
                if lifeOSStore.heroLoadState(for: now) != .failed {
                    HomeFocusNowWidget(
                        now: now,
                        lifeOSStore: lifeOSStore,
                        router: router,
                        captureRouter: captureRouter,
                        palette: palette,
                        onHideDose: hideDose,
                        pager: pager,
                        stacks: stacks,
                        canAct: canAct
                    )
                    .lifeBoardWidgetGlass(.floating, cornerRadius: 24, palette: palette, homeTile: true)
                }
            case .contextCard(let candidate):
                HomeContextCard(
                    candidate: candidate,
                    store: store,
                    router: router,
                    palette: palette,
                    accessibilityIdentifier: "home.hero",
                    contextReasonCandidate: $contextReasonCandidate,
                    onSuppressed: { candidate, message in
                        suppressedContext = candidate
                        contextSuppressionReceipt = ActionReceiptPresentation(message: message)
                    }
                )
            }

            // Three of the card's menu items remove a suggestion, and one of
            // them is permanent. `DESIGN.md`: end consequential work with a
            // receipt and Undo where reversal is supported.
            if let receipt = contextSuppressionReceipt {
                ReceiptBar(
                    receipt,
                    undo: {
                        if let candidate = suppressedContext {
                            store.restoreContextSuggestion(candidate)
                        }
                        contextSuppressionReceipt = nil
                        suppressedContext = nil
                    },
                    onDismiss: {
                        contextSuppressionReceipt = nil
                        suppressedContext = nil
                    }
                )
                .accessibilityIdentifier("home.context.suppressionReceipt")
                .lifeBoardMotion(.contentInsertion, value: receipt.id)
            }
        }
        // The whole "Now" region is the canonical Home hero.
        // Its contents can legitimately swap between Focus and a context card
        // (a dose, Low Energy), so the stable identity belongs on the region.
        .accessibilityIdentifier("home.hero")
    }

    /// Puts the dose out of sight for the day; it stays in Care. The receipt
    /// above undoes it like any other hidden suggestion.
    private func hideDose() {
        guard let now else { return }
        let candidate = HomeContextCandidateDerivation.candidate(for: now.hero, now: lifeOSStore.presentationDate)
        store.hideContextForToday(candidate)
        suppressedContext = candidate
        contextSuppressionReceipt = ActionReceiptPresentation(message: String(localized: "Hidden for today"))
        Haptic.pick.play()
    }
}

/// Home's spine: what stage the day is in, and the one thing it asks for.
///
/// App-owned and never pinnable — a person cannot reorder or remove the
/// loop, because the loop is what the app *is*. Deliberately outside
/// `HomeSectionBudget`: Low Energy changes which **stages** appear, not
/// whether the spine does.
struct AdaptiveHomeLoopSpine<Between: View>: View {
    let stage: DayLoopStage
    let now: AdaptiveHomeNowSection
    let ritual: HomeDayRitualRow
    /// False when the top card would only ask to pick something.
    let hasNextStep: Bool
    let palette: DaypartPalette
    let repair: HomeSpineRepairBody
    /// Drawn between the lead and the ritual row: the welcome on a return day.
    @ViewBuilder let between: Between

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HomeLoadFailureNotice(lifeOSStore: now.lifeOSStore)

            switch stage {
            case .commit, .act:
                now
            case .close:
                // An evening with nothing left does not ask for another task.
                if hasNextStep { now }
            case .repair:
                HomeSectionHeading(HomeSectionCopy.spineTitle(for: stage), palette: palette)
                repair
            case .rest:
                // The day is put down: only the ritual row is left to say so.
                EmptyView()
            }
            between
            ritual
        }
        .lifeBoardMotion(.cardReflow, value: stage)
        // A container, not an element: without this the stage identifier is
        // stamped onto every child and hides the body's own
        // `home.loopSpine.repair.body`, so the repair flow is unreachable by
        // identifier even while it is plainly on screen.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.loopSpine.\(stage.rawValue)")
    }
}

/// One budgeted dashboard section ("Today", "Keep steady", "Close the loop").
struct AdaptiveHomePlacementSection: View {
    let title: String
    let placements: [DashboardWidgetPlacementValue]
    let renderPlan: HomeDashboardRenderPlan
    let daypart: ResolvedDaypart
    let palette: DaypartPalette
    let ambientPalette: DaypartPalette
    var showsHeading: Bool = true
    /// Inside a section that is already one surface.
    var isNested = false
    let store: AdaptiveHomeStore
    let builders: HomeDashboardCardBuilders
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if placements.isEmpty == false {
            if showsHeading {
                HomeSectionHeading(title, palette: ambientPalette)
            }
            DashboardFlowLayout(
                isRegular: horizontalSizeClass == .regular,
                usesSingleColumn: dynamicTypeSize.isAccessibilitySize
            ) {
                ForEach(placements) { placement in
                    let kind = renderPlan.resolvedKinds[placement.id]
                        ?? builders.resolvedKind(placement)
                    let preset = renderPlan.effectivePresets[placement.id]
                        ?? builders.effectivePreset(placement.semanticSize)
                    let widget = builders.makeWidget(placement, kind, preset)
                    (isNested ? widget.nested() : widget)
                        .dashboardPreset(preset)
                            .layoutValue(key: DashboardLayoutRevisionKey.self, value: builders.layoutRevision(placement, kind, preset))
                        // A container, so "Pinned by you" describes the card. On
                        // a plain view SwiftUI stamps the value onto every
                        // control inside: the task checkbox read "Pinned by you"
                        // to VoiceOver instead of "Not complete".
                        .accessibilityElement(children: .contain)
                        .accessibilityValue(placement.ownership.accessibilityDescription)
                        .lifeBoardScrollEntrance(
                            intensity: builders.scrollEntranceIntensity(placement)
                        )
                        .modifier(HomeCardDissolveModifier(
                            isDissolving: store.dissolvingPlacementID == placement.id,
                            tint: palette.color(for: .celestialPrimary),
                            onFinish: { store.finishDissolve(id: placement.id) }
                        ))
                }
            }
        }
    }
}

/// The person's own dashboard: the pinned widgets and the customization entry.
struct AdaptiveHomeUserSpaceSection: View {
    let title: String
    let placements: [DashboardWidgetPlacementValue]
    let renderPlan: HomeDashboardRenderPlan
    let daypart: ResolvedDaypart
    let palette: DaypartPalette
    let ambientPalette: DaypartPalette
    let store: AdaptiveHomeStore
    let builders: HomeDashboardCardBuilders
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Rendered even with nothing in it. This section used to appear only once
        // `supportingPlacements` was non-empty or customization was already
        // running, which made customization unreachable: the only control that
        // starts it lives here, and the only way to get a placement is to start it.
        // A fresh Home therefore had no route into "Add a widget" at all.
        Group {
            HStack(alignment: .center, spacing: 8) {
                // Named "Your dashboard" under the spine: it stops being the
                // leftover bucket below the app's own sections and becomes the
                // one region that is explicitly the person's. The spine leads;
                // this is theirs, and it keeps every widget it had.
                HomeSectionHeading(title, palette: ambientPalette)
                if store.isCustomizing == false {
                    // Layout undo was implemented in the store but its only
                    // button lived in the never-called adaptive header, so a
                    // rearrangement could not be taken back.
                    if store.lastLayoutTransaction != nil {
                        Button("Undo") {
                            Task { await store.undoLastLayoutTransaction() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .fixedSize()
                        .nightSkyAwareForeground(ambientPalette.color(for: .foreground))
                        .accessibilityHint("Restores the previous Home arrangement")
                        .accessibilityIdentifier("home.layoutUndo")
                    }
                    if V2FeatureFlags.dashboardCustomizationV2Enabled {
                        Button {
                            store.beginCustomization()
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .nightSkyAwareForeground(ambientPalette.color(for: .foreground))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        // `homeSectionHeading` ends in a greedy `Spacer`, which
                        // compressed this control to 17 x 14 points — well under the
                        // 44-point minimum, and small enough that the hit test
                        // missed it entirely.
                        .fixedSize()
                        .accessibilityLabel("Customize Home")
                        .accessibilityIdentifier("home.customize")
                    }
                }
            }

            if !placements.isEmpty || store.isCustomizing {
                DashboardFlowLayout(
                    isRegular: horizontalSizeClass == .regular,
                    usesSingleColumn: dynamicTypeSize.isAccessibilitySize
                ) {
                    ForEach(placements) { placement in
                        let kind = renderPlan.resolvedKinds[placement.id]
                            ?? builders.resolvedKind(placement)
                        let preset = renderPlan.effectivePresets[placement.id]
                            ?? builders.effectivePreset(placement.semanticSize)
                        builders.makeWidget(placement, kind, preset)
                            .dashboardPreset(preset)
                            .layoutValue(key: DashboardLayoutRevisionKey.self, value: builders.layoutRevision(placement, kind, preset))
                            // See above: a container keeps the value off the card's controls.
                            .accessibilityElement(children: .contain)
                            .accessibilityValue(placement.ownership.accessibilityDescription)
                            .lifeBoardScrollEntrance(
                                intensity: builders.scrollEntranceIntensity(placement)
                            )
                    }
                }
            }
        }
    }
}

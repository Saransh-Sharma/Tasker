import SwiftUI
import LifeBoardDomain
import LifeBoardUI

/// Home's sections, one slot each. `AdaptiveHome.body` owns the order; a slot
/// owns what its section draws, so a section can change without moving.
extension AdaptiveHome {
    // MARK: Lead

    /// How far the day runs over, right under the header. Low Energy never
    /// brings it up, and a closed day asks for nothing.
    @ViewBuilder
    func overrunSlot(_ context: HomeSlotContext) -> some View {
        if context.stage != .rest, router.dashboardMode != .lowEnergy, store.isCustomizing == false {
            HomeOverrunRow(lifeOSStore: lifeOSStore, router: router)
        }
    }

    /// The Now card (or the repair deck), the cards that follow it, and the
    /// day's ritual row.
    @ViewBuilder
    func leadSlot(_ context: HomeSlotContext, leadsWithGettingStarted: Bool) -> some View {
        if V2FeatureFlags.homeLoopSpineV1Enabled {
            AdaptiveHomeLoopSpine(
                stage: context.stage,
                now: nowSection(context, showsHeading: false),
                ritual: dayRitualEntry(palette: context.palette),
                hasNextStep: context.nowPresentation.hasNextStep,
                palette: context.palette,
                repair: HomeSpineRepairBody(
                    lifeOSStore: lifeOSStore,
                    router: router,
                    repairStore: repairStore,
                    receiptIsShowing: $repairReceiptIsShowing
                )
            ) {
                deadlineSlot(context)
                welcomeBackCard(nowTaskID: context.nowCard.taskID)
                if leadsWithGettingStarted { gettingStarted }
            }
        } else {
            VStack(alignment: .leading, spacing: 20) {
                if leadsWithGettingStarted { gettingStarted }
                welcomeBackCard(nowTaskID: context.nowCard.taskID)
                nowSection(context, showsHeading: true)
                deadlineSlot(context)
            }
        }
    }

    // MARK: Today

    /// Today's calendar events, above the tasks.
    @ViewBuilder
    func eventsSlot(_ context: HomeSlotContext) -> some View {
        if presentedRenderPlan.budget.showsDayAhead {
            HomeEventStrip(
                lifeOSStore: lifeOSStore,
                router: router,
                palette: context.palette,
                nowEventID: context.nowEventID
            )
        }
    }

    /// Today's cards; by default the task list alone, which titles itself.
    @ViewBuilder
    func tasksSlot(_ context: HomeSlotContext) -> some View {
        if context.renderPlan.budget.showsToday, context.renderPlan.today.isEmpty == false {
            VStack(alignment: .leading, spacing: 20) {
                AdaptiveHomePlacementSection(
                    title: String(localized: "Today"),
                    placements: context.renderPlan.today,
                    renderPlan: context.renderPlan,
                    daypart: context.daypart,
                    palette: context.palette,
                    ambientPalette: context.ambientPalette,
                    showsHeading: context.renderPlan.today.count > 1,
                    store: store,
                    builders: context.builders
                )
            }
            .boundedToScrollPort()
            .padding(.top, 20)
        }
    }

    /// Open work from earlier days, as one counted row that opens Rescue.
    @ViewBuilder
    func fromEarlierSlot(_ context: HomeSlotContext) -> some View {
        let count = lifeOSStore.tasksFromEarlier.count
        if count > 0 {
            HomeFromEarlierRow(count: count) {
                Haptic.pick.play()
                // The same deck Plan's Rescue card opens, so "Rescue"
                // means one thing wherever it is tapped.
                if let homeOpenOverdueRescue {
                    homeOpenOverdueRescue.open()
                } else {
                    router.navigate(.weeklyPlanningWorkspace(.overdue), in: .plan)
                }
            }
            .padding(.top, 20)
        }
    }

    /// Today's habits. The section loads itself and pads itself, so it stays
    /// mounted while it has nothing to show.
    @ViewBuilder
    func habitsSlot(_ context: HomeSlotContext) -> some View {
        if let habitsToday = homeHabitsToday, habitsToday.isAvailable() {
            HomeHabitsTodaySection(
                router: router,
                palette: context.ambientPalette,
                viewModel: habitsToday.makeViewModel()
            )
        }
    }

    // MARK: Below today

    @ViewBuilder
    func suggestionsSlot(_ context: HomeSlotContext) -> some View {
        if context.renderPlan.budget.showsNeedsAttention, context.nowPresentation.suggestions.isEmpty == false {
            HomeNeedsAttentionSection(
                candidates: context.nowPresentation.suggestions, store: store,
                router: router,
                palette: context.palette
            )
        }
    }

    /// Water, fasting and activity, then the modules kept with them. Folds to
    /// "Keep steady · 2 of 4"; open and in cards while Home is being rearranged.
    @ViewBuilder
    func keepSteadySlot(_ context: HomeSlotContext) -> some View {
        if store.isCustomizing {
            HomeSectionHeading("Keep steady", palette: context.ambientPalette)
            signalRow(context, ownsSurface: true)
            keepSteadyCards(context.renderPlan.keepSteady, context, isNested: false)
        } else {
            // The unfiltered plan: a module with nothing to show is a row here
            // rather than hidden or a card of its own.
            let modules = HomeModuleSplit.make(presentedRenderPlan.keepSteady, in: presentedRenderPlan, display: tileDisplay)
            let signals = signalRow(context, ownsSurface: false)
            HomeFoldSection(
                fold: .keepSteady,
                title: String(localized: "Keep steady"),
                count: presentedRenderPlan.keepSteady.count,
                detail: signals.recordedFact,
                palette: context.palette
            ) {
                signals.boundedToScrollPort()
                fastingReceipts(context)
                keepSteadyCards(modules.cards, context, isNested: true)
                    // The cards bring their own inset.
                    .padding(.horizontal, -HomeFoldMetrics.inset)
                if modules.rows.isEmpty == false {
                    OpenRowGroup(modules.rows) { placement in
                        context.builders.makeWidget(
                            placement,
                            presentedRenderPlan.resolvedKinds[placement.id] ?? context.builders.resolvedKind(placement),
                            presentedRenderPlan.effectivePresets[placement.id]
                                ?? context.builders.effectivePreset(placement.semanticSize)
                        )
                        .nested(asRow: true)
                    }
                    .boundedToScrollPort()
                }
            }
            .accessibilityIdentifier("home.keepSteady")
        }
    }

    private func signalRow(_ context: HomeSlotContext, ownsSurface: Bool) -> HomeSignalRow {
        HomeSignalRow(
            lifeOSStore: lifeOSStore,
            healthStore: healthStore,
            router: router,
            captureRouter: captureRouter,
            hasTrackFoundationRepository: hasTrackFoundationRepository,
            hasPhaseIIRepository: phaseIIRepository != nil,
            palette: context.ambientPalette,
            reduceMotion: reduceMotion,
            showsFastEndReceipt: $showsFastEndReceipt,
            fastStartReceiptAt: $fastStartReceiptAt,
            showsFastingError: $showsFastingError,
            fastingStateChangeTrigger: $fastingStateChangeTrigger,
            ownsSurface: ownsSurface
        )
    }

    private func keepSteadyCards(
        _ placements: [DashboardWidgetPlacementValue], _ context: HomeSlotContext, isNested: Bool
    ) -> AdaptiveHomePlacementSection {
        AdaptiveHomePlacementSection(
            title: String(localized: "Keep steady"),
            placements: placements,
            renderPlan: context.renderPlan,
            daypart: context.daypart,
            palette: context.palette,
            ambientPalette: context.ambientPalette,
            showsHeading: false,
            isNested: isNested,
            store: store,
            builders: context.builders
        )
    }

    @ViewBuilder
    private func fastingReceipts(_ context: HomeSlotContext) -> some View {
        if let fastStartReceiptAt {
            HomeFastingStartReceipt(
                startedAt: fastStartReceiptAt,
                router: router,
                reduceMotion: reduceMotion,
                fastStartReceiptAt: $fastStartReceiptAt
            )
            .transition(.opacity)
        }
        if showsFastEndReceipt {
            HomeFastingEndReceipt(
                lifeOSStore: lifeOSStore,
                palette: context.ambientPalette,
                reduceMotion: reduceMotion,
                showsFastEndReceipt: $showsFastEndReceipt,
                showsFastingError: $showsFastingError,
                fastingStateChangeTrigger: $fastingStateChangeTrigger
            )
            .transition(.asymmetric(
                insertion: .scale(scale: 0.96, anchor: .top).combined(with: .opacity),
                removal: .opacity
            ))
        }
    }

    /// The person's own cards, and the way to arrange them.
    @ViewBuilder
    func dashboardSlot(_ context: HomeSlotContext) -> some View {
        if context.renderPlan.budget.showsUserSpace {
            AdaptiveHomeUserSpaceSection(
                title: dashboardSectionTitle,
                placements: context.renderPlan.supporting,
                renderPlan: context.renderPlan,
                daypart: context.daypart,
                palette: context.palette,
                ambientPalette: context.ambientPalette,
                store: store,
                builders: context.builders
            )
        }
        if store.isCustomizing {
            Button {
                store.showsGallery = true
            } label: {
                Label("Add a card", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.bordered)
            .tint(context.palette.color(for: .foreground))
        }
    }

    /// Only without the loop spine, where the ritual and "Close the loop" keep
    /// their old place. Outside the budget on purpose: Low Energy and Minimal
    /// hide the section, and those days most need the door.
    @ViewBuilder
    func legacyCloseLoopSlot(_ context: HomeSlotContext) -> some View {
        if V2FeatureFlags.homeLoopSpineV1Enabled == false {
            dayRitualEntry(palette: context.palette)
            if context.renderPlan.budget.showsCloseLoop {
                AdaptiveHomePlacementSection(
                    title: String(localized: "Close the loop"),
                    placements: context.renderPlan.closeLoop,
                    renderPlan: context.renderPlan,
                    daypart: context.daypart,
                    palette: context.palette,
                    ambientPalette: context.ambientPalette,
                    store: store,
                    builders: context.builders
                )
            }
        }
    }
}

/// "From earlier · 4 tasks", opening Rescue.
struct HomeFromEarlierRow: View {
    let count: Int
    let onOpen: () -> Void

    var body: some View {
        OpenRow(
            title: String(localized: "From earlier"),
            depth: .resting,
            accessibilityID: "home.upNext.rescue",
            open: onOpen,
            trailing: {
                Text(count == 1 ? String(localized: "1 task") : String(localized: "\(count) tasks"))
                    .lifeboardFont(.support)
                    .monospacedDigit()
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                Image(systemName: "chevron.right")
                    .lifeboardFont(.meta)
                    .flipsForRightToLeftLayoutDirection(true)
                    .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
                    .accessibilityHidden(true)
            }
        )
        .accessibilityLabel(count == 1
            ? String(localized: "1 task from earlier") : String(localized: "\(count) tasks from earlier"))
        .accessibilityInputLabels([String(localized: "From earlier")])
        .accessibilityHint("Opens Rescue")
    }
}

/// What every slot needs from one pass of `AdaptiveHome.body`.
struct HomeSlotContext {
    let renderPlan: HomeDashboardRenderPlan
    let daypart: ResolvedDaypart
    let palette: DaypartPalette
    let ambientPalette: DaypartPalette
    let stage: DayLoopStage
    let now: HomeNow?
    let nowPresentation: HomeNowPresentation
    let nowCard: HomeNowCardContext
    /// The event the Now card shows, left out of the events above the tasks.
    let nowEventID: String?
    let builders: HomeDashboardCardBuilders
}

/// When today was started and closed, read from its applied receipts.
struct HomeDayMarks: Equatable {
    var isOpened = false
    var isClosed = false
    var openedAt: Date?
    var closedAt: Date?
    /// How many tasks the day was started with; `nil` before it is started.
    var startedCount: Int?
    var mustDoFact: String?

    /// Only the confirmed selection counts. A proposal, an empty automatic
    /// start or a failed completion read has no progress to announce.
    static func mustDoFact(
        source: String, in records: [PlanningReceiptRecord], on date: Date,
        reader: (any DayCloseCompletionReading)?, calendar: Calendar = .current
    ) async -> String? {
        guard let selected = newest(source: source, in: records)?.receipt.plannedTaskIDs,
              !selected.isEmpty, let reader, let day = calendar.dateInterval(of: .day, for: date),
              let marks = try? await reader.completions(on: day) else { return nil }
        let done = selected.intersection(marks.map(\.id)).count
        return String(localized: "Must do · \(done) of \(selected.count)")
    }

    /// The time an applied receipt was applied; an undone one has no time.
    static func appliedAt(source: String, in records: [PlanningReceiptRecord]) -> Date? {
        newest(source: source, in: records)?.effectiveAt
    }

    static func startedCount(source: String, in records: [PlanningReceiptRecord]) -> Int? {
        newest(source: source, in: records)?.receipt.plannedTaskCount
    }

    private static func newest(source: String, in records: [PlanningReceiptRecord]) -> PlanningReceiptRecord? {
        records
            .filter { $0.receipt.source == source && $0.state == .applied }
            .max { $0.effectiveAt < $1.effectiveAt }
    }
}

import SwiftUI
import LifeBoardDomain

/// The ritual row's content, resolved once by `AdaptiveHome`.
struct HomeDayRitual: Equatable {
    let route: AppRoute
    let title: String
    /// "3 picked", "7 tasks", "4 left" or a time; `nil` when there is no number to give.
    let fact: String?
    let symbol: String
    let isEvening: Bool
    var mustDoFact: String?
}

/// The way into the day's two rituals, and afterwards the way back to them.
///
/// A section-level affordance rather than a `DashboardWidgetKind`: it is not
/// a readout, it cannot be reordered or pinned, and registering it as a
/// widget would oblige it to render at all five size presets for no benefit.
///
/// Deliberately *not* wired to `DayCompassService`'s `eveningReview` card —
/// that card's only consumer is the legacy Sunrise home, which this shell
/// replaces. Reusing the engine's window predicate and its snooze ledger
/// gives the same tested behaviour without shipping to a screen nobody sees.
struct HomeDayRitualRow: View {
    let ritual: HomeDayRitual?
    let router: AppRouter
    @Binding var dayRitualSnoozeGeneration: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if V2FeatureFlags.dayCloseV1Enabled, let ritual {
            OpenRow(
                title: ritual.title,
                metadata: typeSize.isAccessibilitySize
                    ? [ritual.fact, ritual.mustDoFact].compactMap { $0 }.joined(separator: " · ")
                    : ritual.mustDoFact,
                depth: .resting,
                // The ritual grows out of the row you tapped rather than sliding
                // in from the edge as an unrelated screen — it is the same day,
                // opened. Gated on Reduce Motion, Catalyst and -UI_TESTING inside.
                transitionSourceID: DayLoopTransition.id(for: ritual.route),
                accessibilityID: "home.dayRitual",
                open: { router.push(ritual.route, in: .home) },
                leading: {
                    if !typeSize.isAccessibilitySize {
                        Image(systemName: ritual.symbol)
                            .foregroundStyle(Color(SemanticColorTokens.foundationSunInk))
                            .accessibilityHidden(true)
                    }
                },
                trailing: {
                    if !typeSize.isAccessibilitySize, let fact = ritual.fact {
                        Text(fact)
                            .lifeboardFont(.support)
                            .monospacedDigit()
                            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    }
                    if !typeSize.isAccessibilitySize {
                        Image(systemName: "chevron.right")
                            .lifeboardFont(.meta)
                            .flipsForRightToLeftLayoutDirection(true)
                            .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
                            .accessibilityHidden(true)
                    }
                }
            )
            .contextMenu {
                if ritual.isEvening {
                    Button("Not tonight") {
                        DayCompassSnoozeStore().snoozeUntilEndOfDay(flow: .eveningReview)
                        dayRitualSnoozeGeneration += 1
                    }
                }
            }
            // The snooze was a context menu only; VoiceOver gets it by name.
            .accessibilityActions {
                if ritual.isEvening {
                    Button("Not tonight") {
                        DayCompassSnoozeStore().snoozeUntilEndOfDay(flow: .eveningReview)
                        dayRitualSnoozeGeneration += 1
                    }
                }
            }
        }
    }
}

/// `.repair` states what the day did, and offers a way to answer it.
///
/// Not paired with `nowSection`: the deck already names the work, and
/// restating the same projection twice under one heading reads as two
/// separate asks.
///
/// The copy reports and stops: the deck is an offer, and a person who reads
/// this and does nothing has lost nothing. No count styled as a badge, no
/// red, and none of
/// "missed", "late", "behind" or "overdue": these blocks did not happen when
/// they were planned, which is a fact about a day, not about a person.
struct HomeSpineRepairBody: View {
    let lifeOSStore: HomeLifeOSProjectionStore
    let router: AppRouter
    let repairStore: PlanStore?
    /// Reported to Home so the loop spine keeps this body mounted while the
    /// applied receipt — and its Undo — is on screen.
    @Binding var receiptIsShowing: Bool
    @State private var phase: HomeRepairPhase = .deck
    /// The last previewed diff, kept after Apply clears the scenario so the
    /// rows can show old → new resolving before they fold into the receipt.
    @State private var stagedDiff: [PlanningScenarioDiff] = []
    @State private var showsResolution = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let count = lifeOSStore.driftCount
        VStack(alignment: .leading, spacing: 12) {
            switch phase {
            case .deck, .staging:
                Text(
                    count == 1
                        ? String(localized: "1 time block didn’t start")
                        : String(localized: "\(count) time blocks didn’t start")
                )
                .font(Typography.body())
                // On the scene, not a card: secondary ink vanished against the
                // night sky, so it flips to the on-scenic ink after dark.
                .nightSkyAwareForeground(
                    Color(SemanticColorTokens.inkSecondary),
                    inverse: Color(SemanticColorTokens.foundationOnScenicDarkSecondary)
                )
                .fixedSize(horizontal: false, vertical: true)

                PlanRepairDeck(
                    proposals: lifeOSStore.repairProposals,
                    snapshot: lifeOSStore.planSnapshot,
                    // The spine already says "Worth a look"; a second header here
                    // would title the same thing twice.
                    header: nil
                ) { action, proposal in
                    choose(action, proposal: proposal)
                }
                .disabled(phase == .staging || repairStore == nil)
                .overlay {
                    if phase == .staging {
                        ProgressView("Loading…")
                            .lifeboardFont(.support)
                    }
                }
            case .preview:
                if let repairStore {
                    // The preview takes the deck's place: one decision on Home,
                    // answered here, with Plan as the quiet way out.
                    PlanMinimumViableDayCard(store: repairStore)
                    Button("Open in Plan") {
                        if let scenario = repairStore.pendingScenario {
                            HomePlanningHandoff.pending = (repairStore.selectedDay, scenario)
                            router.navigate(.planDay, in: .plan)
                        }
                    }
                    .lifeboardFont(.buttonSmall)
                    .frame(minHeight: 44)
                    .accessibilityHint("Opens the day in Plan")
                }
            case .applied:
                if showsResolution {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(stagedDiff) { change in
                            PlanScenarioDiffRow(change: change, isResolved: true)
                        }
                    }
                    .padding(16)
                    .lifeBoardClaySurface(.resting, cornerRadius: Radius.card)
                    .transition(.opacity)
                }
                ReceiptBar(
                    ActionReceiptPresentation(
                        message: stagedDiff.count == 1
                            ? (stagedDiff.first?.receipt ?? String(localized: "Plan updated"))
                            : String(localized: "\(stagedDiff.count) changes applied"),
                        detail: stagedDiff.count == 1
                            ? PlanRepairCopy.previousWindowDetail(stagedDiff.first?.before)
                            : nil
                    ),
                    undo: {
                        guard let repairStore else { return }
                        Task {
                            if await repairStore.undoLastMutation() {
                                await lifeOSStore.load()
                            }
                            advance(.undone)
                        }
                    },
                    destination: .init(title: "Open") { router.navigate(.planDay, in: .plan) },
                    onDismiss: { advance(.dismissedReceipt) }
                )
                // Home's daypart ink reaches the receipt's prominent button and
                // drew its label dark on dark. Fill and ink are set as a pair;
                // the receipt's other text names its own colours.
                .foregroundStyle(Color.lifeboard(.onAccent, on: .accent))
                .tint(Color.lifeboard(.actionPrimary))
            }
            if let error = repairStore?.errorMessage, phase != .applied {
                Text(error)
                    .lifeboardFont(.support)
                    .nightSkyAwareForeground(
                        Color(SemanticColorTokens.inkPrimary),
                        inverse: Color(SemanticColorTokens.foundationOnScenicDark)
                    )
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: repairStore?.pendingScenario?.id) { _, scenarioID in
            if let diff = repairStore?.pendingScenario?.diff { stagedDiff = diff }
            // Apply and "Not now" both clear the scenario; the receipt ID is
            // what tells them apart.
            if phase == .preview, scenarioID == nil {
                advance(repairStore?.lastMutationReceiptID != nil ? .applied : .notNow)
            }
        }
        .onDisappear { receiptIsShowing = false }
        // A container: the deck (`plan.repair`), the preview and the receipt
        // inside keep their own identifiers instead of inheriting this one.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.loopSpine.repair.body")
    }

    private func choose(_ action: PlanRepairAction, proposal: PlanRepairProposal?) {
        guard let repairStore, phase == .deck else { return }
        if action == .askEva {
            // Eva with context is a sheet about today, not a trip to the
            // empty Eva root.
            Haptic.pick.play()
            router.presentEva(context: EvaLaunchContext(kind: .day, date: Date()), prompt: nil)
            return
        }
        Haptic.pick.play()
        advance(.chose)
        Task { @MainActor in
            await repairStore.load()
            if let proposal { repairStore.previewRepair(proposal, action: action) }
            else { repairStore.previewMinimumViableDay() }
            if let scenario = repairStore.pendingScenario {
                stagedDiff = scenario.diff
                advance(.staged)
            } else {
                advance(.stagingFailed)
            }
        }
    }

    private func advance(_ event: HomeRepairPhase.Event) {
        let next = phase.next(event)
        guard next != phase else { return }
        if next == .applied {
            // The commit haptic is the preview card's, played once the apply
            // has persisted. Show old → new resolving, then fold into the
            // one-line receipt inside `DESIGN.md`'s ~800 ms signature budget.
            showsResolution = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 700))
                withAnimation(MotionProfile.cardReflow.animation(reduceMotion: reduceMotion)) {
                    showsResolution = false
                }
                await lifeOSStore.load()
            }
        }
        withAnimation(MotionProfile.cardReflow.animation(reduceMotion: reduceMotion)) {
            phase = next
        }
        receiptIsShowing = next == .applied
    }
}

/// Home's in-place repair, as a value: the deck, a preview being prepared, the
/// preview awaiting an answer, and the applied receipt. Every transition not
/// listed is ignored, so a late event (a second tap, a stale apply) can never
/// skip the preview or resurrect a dismissed receipt.
enum HomeRepairPhase: Equatable {
    case deck
    case staging
    case preview
    case applied

    enum Event {
        case chose, staged, stagingFailed, notNow, applied, undone, dismissedReceipt
    }

    func next(_ event: Event) -> HomeRepairPhase {
        switch (self, event) {
        case (.deck, .chose): .staging
        case (.staging, .staged): .preview
        case (.staging, .stagingFailed): .deck
        case (.preview, .notNow): .deck
        case (.preview, .applied): .applied
        case (.applied, .undone), (.applied, .dismissedReceipt): .deck
        default: self
        }
    }
}

/// The numbers on the ritual row. Starting is about the day on the calendar;
/// until 3 AM, closing is about the one before it.
struct HomeRitualCounts: Equatable {
    var picked = 0
    var open = 0
    var left = 0

    init() {}

    init(today: [PlanningTaskSummary], closing: [PlanningTaskSummary]) {
        // The morning screen marks its picks "Must do", and so does the night before.
        picked = today.filter { $0.metadata.commitmentLevel == .mustDo }.count
        open = today.count
        left = closing.count
    }
}

/// The loop-spine stage and the ritual door, as pure functions of the day's
/// recorded state. Home reads its own `@State` into these; nothing here
/// reaches back into Home.
enum HomeDayLoopResolution {
    /// Loop state first, clock second — see `DayLoopStageResolver`. `.repair`
    /// arrives through the drift count and is held while its receipt is on
    /// screen (`holdsRepair`).
    static func stage(
        closedToday: Bool,
        openedToday: Bool,
        driftCount: Int,
        suppressesRepair: Bool,
        holdsRepair: Bool,
        now: Date
    ) -> DayLoopStage {

        let engine = DayCompassService()
        let calendar = Calendar.current

        #if DEBUG
        // The morning and evening windows leave the ritual unreachable for most
        // of the working day, which would force a seeded journey to either
        // mutate the device clock or wait until 18:00. Neither is a
        // condition-based wait, so the stage is forceable in Debug only.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-LIFEBOARD_FORCE_DAY_CLOSE") { return .close }
        if arguments.contains("-LIFEBOARD_FORCE_DAY_OPEN") { return .commit }
        // Repair needs two drifted blocks that are both over 15 minutes old,
        // which a seeded journey cannot arrange without waiting out the clock.
        if arguments.contains("-LIFEBOARD_FORCE_DAY_REPAIR") { return .repair }
        #endif

        let resolved = DayLoopStageResolver.resolve(
            closedToday: closedToday,
            openedToday: openedToday,
            isMorningWindow: engine.isMorningPlanWindow(now, calendar: calendar),
            isEveningWindow: RitualWindow.current.isEvening(now, calendar: calendar),
            // Already filtered by `PlanDriftPolicy`: one slipped block is a
            // normal day and stays at 0, so this only rises when the day has a
            // shape worth looking at.
            driftCount: driftCount,
            // Low Energy changes the spine's *stage set*, not its visibility.
            // Repair is the one stage that asks something extra of a day already
            // going badly, so it is the one Low Energy drops.
            suppressesRepair: suppressesRepair
        )
        // Applying a repair is exactly what makes the drift disappear, so the
        // resolver's honest answer right after Apply is `.act`. Holding
        // `.repair` until the receipt is dismissed is what lets the person
        // read the receipt and press Undo where they made the change.
        if holdsRepair, resolved == .act { return .repair }
        return resolved
    
    }

    /// The one ritual row for every stage: start, started, close, closed.
    ///
    /// A day can be closed from noon on, not only in the evening, so a day
    /// finished early has somewhere to put it down. Once closed, the row opens
    /// the same screen, where Undo lives. `nil` only when the close was snoozed.
    static func ritual(
        for stage: DayLoopStage,
        marks: HomeDayMarks,
        pickedCount: Int,
        openCount: Int,
        leftCount: Int? = nil,
        closeIsSnoozed: Bool,
        now: Date,
        calendar: Calendar = .current
    ) -> HomeDayRitual? {
        func time(_ date: Date?) -> String? {
            date?.formatted(Date.FormatStyle(
                date: .omitted, time: .shortened,
                locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
            ))
        }
        let closingToday = calendar.isDate(RitualWindow.day(for: now, calendar: calendar), inSameDayAs: now)
        let start = HomeDayRitual(
            route: .dayOpen(now), title: String(localized: "Start the day"),
            fact: startFact(pickedCount: marks.startedCount ?? pickedCount, openCount: openCount),
            symbol: "sunrise", isEvening: false
        )
        switch stage {
        case .rest:
            return HomeDayRitual(
                route: .dayClose(now), title: String(localized: "Day closed"),
                fact: time(marks.closedAt), symbol: "checkmark.seal", isEvening: false,
                mustDoFact: closingToday ? marks.mustDoFact : nil
            )
        case .commit:
            return start
        case .act, .repair:
            if calendar.component(.hour, from: now) < closeOpensAtHour {
                guard marks.isOpened else { return start }
                return HomeDayRitual(
                    route: .dayOpen(now), title: String(localized: "Day started"),
                    fact: time(marks.openedAt), symbol: "sunrise", isEvening: false, mustDoFact: marks.mustDoFact
                )
            }
        case .close:
            break
        }
        guard closeIsSnoozed == false else { return nil }
        let left = leftCount ?? openCount
        return HomeDayRitual(
            route: .dayClose(now),
            title: RitualWindow.closeTitle(for: RitualWindow.day(for: now, calendar: calendar), now: now, calendar: calendar),
            fact: left > 0 ? String(localized: "\(left) left") : nil,
            symbol: "moon.stars", isEvening: stage == .close,
            mustDoFact: closingToday ? marks.mustDoFact : nil
        )
    }

    /// "3 picked" once any task is must-do, "7 tasks" before that.
    private static func startFact(pickedCount: Int, openCount: Int) -> String? {
        if pickedCount > 0 { return String(localized: "\(pickedCount) picked") }
        guard openCount > 0 else { return nil }
        return openCount == 1 ? String(localized: "1 task") : String(localized: "\(openCount) tasks")
    }

    /// From here the row offers the end of the day rather than its start.
    static let closeOpensAtHour = 12
}

/// Rereads Home when tasks change elsewhere. The shell's receipt is undone
/// while Home is on screen, where nothing else says that they changed.
struct HomeTaskChangeFollower: ViewModifier {
    let onChange: () -> Void

    func body(content: Content) -> some View {
        content.onReceive(
            NotificationCenter.default.publisher(for: .homeTaskMutation).receive(on: DispatchQueue.main)
        ) { _ in onChange() }
    }
}

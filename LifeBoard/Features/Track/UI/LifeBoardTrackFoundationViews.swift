import SwiftUI
import UIKit

extension StarterPack: Identifiable {
    public var id: String { rawValue }
}

/// Both lanes stay usable at 440 points. Measure this scene after insets,
/// including when the app shares the display or is in a resizable window.
enum TrackColumnPolicy {
    static func useTwo(width: CGFloat, type: DynamicTypeSize, voiceOver: Bool) -> Bool {
        width >= 904 && type <= .xLarge && !voiceOver
    }
}

struct TrackFoundationRootView: View {
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var contentWidth: CGFloat = 0

    private var todayLayout: AnyLayout {
        if TrackColumnPolicy.useTwo(width: contentWidth, type: dynamicTypeSize, voiceOver: voiceOver) {
            return AnyLayout(HStackLayout(alignment: .top, spacing: 24))
        }
        return AnyLayout(VStackLayout(spacing: 16))
    }

    @State private var store: TrackFoundationStore
    @State private var healthStore = HealthCoordinator.shared.connectionStore
    private let sourcePickerRepository: any TypedSourcePickerRepository
    private let onOpenHabitBoard: () -> Void
    private let router: AppRouter?
    private let onOpenHealth: () -> Void
    /// Pushes a typed route on Track's stack.
    private let onOpenRoute: (AppRoute) -> Void
    private let nutritionRepository: any NutritionRepository
    private let lifeMomentRepository: any LifeMomentRepository
    private let wellnessRepository: any WellnessRepository
    private let fastingTimerStore: FastingTimerStore
    @State private var showsMood = false
    @State private var editingMood: MoodEnergyCheckInValue?
    @State private var showsSleep = false
    @State private var editingSleep: SleepContextRecord?
    @State private var careHistoryDays = 7
    @State private var showsStarterPacks = false
    @State private var showsRoutineComposer = false
    @State private var showsHabitResilience = false
    @State private var editingRoutine: RoutineDefinition?
    @State private var showsHydrationTarget = false
    @State private var showsWater = false
    @State private var showsMoodCheckIns = false
    @State private var showsInstalledPacks = false
    @State private var habitReceipt: TrackHabitPinnedReceipt?
    @State private var captureLensTrigger = 0
    // Fasting used to exist only inside the legacy Track root, which was
    // presented as a sheet from inside this one. It is a first-class module
    // here now, so nothing is reachable through the legacy tree alone.
    @State private var fastingSessions: [FastingSessionValue] = []
    @State private var showsFastingComposer = false
    @State private var fastingError: String?
    @State private var selectedLens: TrackLens = .today
    @Environment(PresentationPreferences.self) private var preferences
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.lifeBoardAtmosphereIsHosted) private var atmosphereIsHosted
    @Environment(\.lifeBoardRootActivity) private var rootActivity

    init(
        repository: CoreDataTrackFoundationRepository,
        phaseIIRepository: any PhaseIIRepository,
        habitProjectionService: (any TrackHabitProjectionService)? = nil,
        linkedMutationApplier: (any RoutineLinkedMutationApplying)? = nil,
        goalSampleProvider: (any GoalSampleRepository)? = nil,
        starterPackMutationApplier: (any StarterPackCanonicalMutationApplying)? = nil,
        habitRecoveryMutationApplier: (any HabitRecoveryMutationApplying)? = nil,
        sourcePickerRepository: (any TypedSourcePickerRepository)? = nil,
        nutritionRepository: any NutritionRepository,
        lifeMomentRepository: any LifeMomentRepository,
        wellnessRepository: any WellnessRepository,
        initialLens: TrackLens = .today,
        router: AppRouter? = nil,
        onOpenRoute: @escaping (AppRoute) -> Void,
        onOpenHabitBoard: @escaping () -> Void = {},
        onOpenHealth: @escaping () -> Void = {}
    ) {
        _store = State(initialValue: TrackFoundationStore(
            repository: repository,
            phaseIIRepository: phaseIIRepository,
            goalSampleProvider: goalSampleProvider,
            habitProjectionService: habitProjectionService,
            linkedMutationApplier: linkedMutationApplier,
            starterPackMutationApplier: starterPackMutationApplier,
            habitRecoveryMutationApplier: habitRecoveryMutationApplier
        ))
        // Fall back to a picker over the repositories we already hold (routines + trackers)
        // when the shell hasn't injected the richer task/habit-aware one.
        self.sourcePickerRepository = sourcePickerRepository
            ?? ComposedTypedSourcePickerRepository(trackFoundation: repository, phaseII: phaseIIRepository)
        self.onOpenHabitBoard = onOpenHabitBoard
        self.onOpenHealth = onOpenHealth
        self.onOpenRoute = onOpenRoute
        self.router = router
        self.nutritionRepository = nutritionRepository
        self.lifeMomentRepository = lifeMomentRepository
        self.wellnessRepository = wellnessRepository
        fastingTimerStore = FastingTimerStore(
            repository: FastingRepositoryAdapter(repository: phaseIIRepository)
        )
        _selectedLens = State(initialValue: initialLens)
    }

    private var activeFast: FastingSessionValue? {
        fastingSessions.first { $0.endedAt == nil }
    }

    private func reloadFasting() async {
        do {
            fastingSessions = try await fastingTimerStore.sessions(limit: 60)
            fastingError = nil
        } catch {
            fastingError = String(localized: "Couldn’t load fasting history.")
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear.ignoresSafeArea()
            if atmosphereIsHosted == false {
                AtmosphereView(
                    daypart: preferences.resolvedDaypart(),
                    requestedTier: preferences.renderingTier,
                    comfortProfile: preferences.comfortProfile
                )
                .frame(height: dynamicTypeSize.isAccessibilitySize ? 112 : 180)
                .clipped()
                .ignoresSafeArea(edges: .top)
            }

            ScrollView {
                VStack(spacing: 16) {
                    // Keep the lens mounted while the lazy sections reflow.
                    categoryRail
                    LazyVStack(spacing: 16) {
                        if let minimizedRun = store.minimizedRoutineRun {
                            TrackRoutineResumeBanner(run: minimizedRun) { store.reopenRoutine() }
                        }
                        categoryContent
                            .environment(\.sectionTitlesOnScenery, true)
                            // First load only (`isLoading` is false on refreshes):
                            // placeholder shapes rather than empty-state copy that
                            // flips to data a moment later.
                            .redacted(reason: store.isLoading ? .placeholder : [])
                            .allowsHitTesting(store.isLoading == false)
                    }
                }
                .frame(maxWidth: 1080)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth = $0 }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, dynamicTypeSize.isAccessibilitySize ? 12 : 0)
                .padding(.bottom, dynamicTypeSize.isAccessibilitySize ? 56 : 36)
            }
            .refreshable { await store.load() }
            .modifier(TrackPinnedReceipts(
                store: store,
                lens: selectedLens,
                isCovered: showsWater || showsMoodCheckIns,
                habitReceipt: $habitReceipt
            ))
            .lifeBoardReportsComposerScroll()
            .accessibilityIdentifier("foundation.track.scroll")
        }
        // No opaque canvas here. `GrainedCanvas` fills with `foundationCanvas`
        // and ignores the safe area, and the shell's atmosphere is a sibling
        // layer *behind* this root — so painting it full-bleed hid the daypart
        // scene and its celestial on Track alone. Home does not paint one
        // either: its grain rides on `ScenicBackdrop`, which is `Color.clear`
        // whenever the atmosphere is hosted.
        .navigationTitle("Track")
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(NotificationCenter.default.publisher(for: .foundationDomainMaintenanceCommitted)) { _ in
            guard rootActivity.performsContinuousWork else { return }
            Task { await store.load() }
        }
        .task(id: rootActivity) {
            guard rootActivity.performsContinuousWork else { return }
            await store.load()
            await reloadFasting()
        }
        .task(id: rootActivity) {
            guard rootActivity.performsContinuousWork else { return }
            let updates = await HealthSyncInvalidationService.shared.updates()
            for await _ in updates {
                guard Task.isCancelled == false else { return }
                await store.load()
                await reloadFasting()
            }
        }
        // The presentation chain is split across two modifiers rather than
        // chained inline for the same reason the sections below are structs:
        // see the note on `categoryContent`.
        .modifier(TrackComposerSheets(
            store: store,
            fastingTimerStore: fastingTimerStore,
            sourcePickerRepository: sourcePickerRepository,
            reloadFasting: { await reloadFasting() },
            showsFastingComposer: $showsFastingComposer,
            fastingError: $fastingError,
            showsMood: $showsMood,
            editingMood: $editingMood,
            showsSleep: $showsSleep,
            editingSleep: $editingSleep,
            showsStarterPacks: $showsStarterPacks,
            showsHabitResilience: $showsHabitResilience,
            showsRoutineComposer: $showsRoutineComposer,
            editingRoutine: $editingRoutine,
            showsHydrationTarget: $showsHydrationTarget
        ))
        .sheet(isPresented: $showsWater, onDismiss: { Task { await store.load() } }) { WaterSheet(store: store.water) }
        .modifier(TrackAreaSheets(
            store: store,
            showsMoodCheckIns: $showsMoodCheckIns,
            showsInstalledPacks: $showsInstalledPacks
        ))
        .alert("Couldn’t save changes", isPresented: Binding(
            get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } }
        )) { Button("OK", role: .cancel) { store.errorMessage = nil } } message: { Text(store.errorMessage ?? "") }
        // DESIGN.md reserves `contextLens` for "capture or composer mode
        // handoff", and until now it had exactly one production use in the whole
        // app. Every Track composer is that handoff: the root refracts once as
        // the sheet takes over, which is what makes the sheet feel like it came
        // from here rather than from nowhere.
        .lifeboardContextLens(center: .top, trigger: captureLensTrigger)
        .onChange(of: isPresentingComposer) { _, isPresenting in
            guard isPresenting else { return }
            captureLensTrigger &+= 1
        }
    }

    /// True while any Track composer owns the screen. Used only to fire the
    /// capture lens once per presentation — never to gate content.
    private var isPresentingComposer: Bool {
        showsMood || showsSleep || showsStarterPacks
            || showsRoutineComposer || showsHydrationTarget || showsFastingComposer
    }

    private var categoryRail: some View {
        LensPicker(
            "Track lens",
            selection: $selectedLens,
            values: TrackLens.allCases,
            identifierPrefix: "track.lens",
            title: \.title,
            identifier: \.rawValue
        )
        .lifeBoardMotion(.selection, value: selectedLens)
        .accessibilityIdentifier("track.lens")
    }

    /// Every module below is a `View` struct rather than a computed
    /// `some View` property, and it has to stay that way.
    ///
    /// A computed property is inlined into its caller's frame, so the whole
    /// screen's view value used to be built inside two frames — `body` and this
    /// getter. Debug builds at `-Onone`, which gives every SwiftUI temporary its
    /// own stack slot instead of reusing them, and once this branch carried five
    /// modules the getter walked off the bottom of the main thread's 1 MB stack
    /// during generic metadata instantiation: `EXC_BAD_ACCESS (code=2)` on the
    /// guard page, on launch, before a single pixel was drawn.
    ///
    /// A struct gets its own `body` call and therefore its own frame. Add the
    /// next module as a struct too; do not fold one back into a property, and do
    /// not collapse a whole lens into a single wrapper — `LazyVStack` needs one
    /// child per module to stay lazy.
    @ViewBuilder private var categoryContent: some View {
        switch selectedLens {
        case .today:
            todayLayout {
                LazyVStack(spacing: 16) {
                    if let router { TrackHabitsTodaySection(router: router, pinnedReceipt: $habitReceipt) }
                    FolioSignalBoard(openSource: openSignalSource)
                }
                LazyVStack(spacing: 16) {
                    TrackLogSection(
                        store: store,
                        showsMood: $showsMood,
                        editingMood: $editingMood,
                        showsSleep: $showsSleep,
                        editingSleep: $editingSleep,
                        onOpenSleep: openWellnessSleep
                    )
                    TrackCareRowsSection(
                        store: store,
                        healthStore: healthStore,
                        activeFast: activeFast,
                        lastFast: FastingRepeat.last(in: fastingSessions),
                        fastingError: fastingError,
                        onOpen: { openModule($0) },
                        onRepeatFast: { last in Task { await repeatFast(last) } }
                    )
                    TrackTodayRoutinesSection(store: store) { onOpenRoute(.routine($0)) }
                    TrackAnyTimeRoutinesSection(store: store) { onOpenRoute(.routine($0)) }
                    LighterDayPicker()
                }
            }
        case .areas:
            // Every area is two taps from Track: this lens, then its tile,
            // which goes through the router like every other screen.
            TrackAreasGridSection(
                store: store,
                activeFast: activeFast,
                nutritionRepository: nutritionRepository,
                wellnessRepository: wellnessRepository,
                lifeMomentRepository: lifeMomentRepository,
                healthStore: healthStore,
                onOpen: { openArea($0) }
            )
        case .history:
            if let router { TrackInsightsRow(router: router) }
            TrackHistorySection(
                store: store, fastingSessions: fastingSessions, sourcePickerRepository: sourcePickerRepository,
                historyDays: $careHistoryDays,
                showsSleep: $showsSleep,
                editingSleep: $editingSleep,
                onOpenRoute: onOpenRoute
            )
        }
    }

    /// Sleep is recorded in one place: Wellness, where Apple Health nights and
    /// manual notes share one history. Track's own sleep context composer
    /// stays for editing the records it already holds, and is the fallback
    /// when Wellness is off.
    private var openWellnessSleep: (() -> Void)? {
        guard V2FeatureFlags.wellnessCoreV1Enabled else { return nil }
        return { onOpenRoute(.wellness(.sleep)) }
    }
}

extension TrackFoundationRootView {
    /// Starts the last target again. Undo cancels it, as nothing deletes a fast.
    private func repeatFast(_ last: FastingRepeat) async {
        do {
            try await fastingTimerStore.start(last)
        } catch {
            Haptic.fail.play()
            fastingError = TrackSectionCopy.fastingFailure(error)
            return
        }
        Haptic.commit.play()
        await reloadFasting()
        UndoReceipts.track.offer(String(localized: "Fast started")) {
            do {
                _ = try await fastingTimerStore.cancel()
            } catch {
                Haptic.fail.play()
                fastingError = TrackSectionCopy.fastingFailure(error)
                return false
            }
            await reloadFasting()
            return true
        }
    }

    /// A row with nothing recorded yet starts its one action; any other opens
    /// the module.
    private func openSignalSource(_ id: String) {
        switch id {
        case "water": showsWater = true
        case "sleep": openArea(.sleep)
        case "mood", "energy": showsMoodCheckIns = true
        case "weight": openArea(.wellness)
        case "pulse": onOpenRoute(.wellness(.bodyMetric(.restingHeartRate)))
        case "steps", "distance": onOpenRoute(.wellness(.movement))
        case "minutes": onOpenRoute(.wellness(.workouts))
        case "routine": openArea(.routines)
        case "habits": onOpenHabitBoard()
        default: openArea(.behavior)
        }
    }

    private func openModule(_ row: TrackTodayRow) {
        Haptic.pick.play()
        switch (row.module, row.value) {
        case (.water, .action): showsHydrationTarget = true
        case (.water, .fact): showsWater = true
        case (.medication, _): onOpenRoute(.careLibrary)
        case (.routines, .action):
            editingRoutine = nil
            showsRoutineComposer = true
        case (.routines, .fact): onOpenRoute(.routines(.library))
        case (.fasting, .action): showsFastingComposer = true
        case (.fasting, .fact): onOpenRoute(.fasting)
        case (.mood, _):
            editingMood = store.checkIns.first
            showsMood = true
        case (.health, _): onOpenHealth()
        }
    }

    /// Most areas have a screen of their own; the rest open as a sheet.
    private func openArea(_ area: TrackArea) {
        Haptic.pick.play()
        if let route = area.route {
            onOpenRoute(route)
            return
        }
        switch area {
        case .water: showsWater = true
        case .mood: showsMoodCheckIns = true
        case .sleep:
            if let openWellnessSleep {
                openWellnessSleep()
            } else {
                editingSleep = nil
                showsSleep = true
            }
        case .habitSettings: showsHabitResilience = true
        case .starterPacks:
            if store.starterPackInstallations.contains(where: { $0.removedAt == nil }) {
                showsInstalledPacks = true
            } else {
                showsStarterPacks = true
            }
        case .nutrition, .fasting, .wellness, .behavior, .health,
             .habits, .routines, .goals, .notes, .lifeMoments:
            break
        }
    }
}

// MARK: - Track section chrome
//
// These are the pieces more than one module draws. They are structs for the
// same stack-budget reason as the modules themselves — see `categoryContent`.

struct TrackEmptyStateRow: View {
    private let title: String
    private let detail: String?
    private let symbol: String

    /// `detail` is optional: an empty state is a title plus, at most, one line
    /// that adds something the title does not already say.
    init(_ title: String, detail: String? = nil, symbol: String) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Color(SemanticColorTokens.foundationApricotInk))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.lifeboard(.headline))
                if let detail {
                    Text(detail).font(.lifeboard(.caption1)).foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
            }
            Spacer()
        }.trackClayCard()
    }
}

struct TrackModuleRow: View {
    private let title: String
    private let detail: String
    private let symbol: String

    init(_ title: String, detail: String, symbol: String) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
    }

    var body: some View {
        rowBody
            .lifeBoardTransitionSource("track.module.\(title)")
    }

    private var rowBody: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title3).frame(width: 28).foregroundStyle(Color(SemanticColorTokens.foundationFocusRing))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.lifeboard(.headline))
                Text(detail).font(.lifeboard(.caption1)).foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            Spacer()
            Image(systemName: "chevron.right")
        }.trackClayCard()
    }
}

/// The Undo for a record deleted from a history row or composer, drawn in the
/// section the record belonged to — including when it was the last one there.
struct TrackDeletionReceiptBar: View {
    let store: TrackFoundationStore
    let domains: Set<TrackDeletionReceipt.Domain>

    var body: some View {
        Group {
            if let receipt = store.deletionReceipt, domains.contains(receipt.domain) {
                ReceiptBar(
                    receipt.presentation,
                    undo: { Task { await store.undoDeletion() } },
                    onDismiss: { store.clearDeletionReceipt() }
                )
                .accessibilityIdentifier("track.deletion.receipt")
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .lifeBoardMotion(.contentInsertion, value: store.deletionReceipt?.id)
    }
}

struct TrackSleepHistoryRow: View {
    let store: TrackFoundationStore
    let record: SleepContextRecord
    @Binding var showsSleep: Bool
    @Binding var editingSleep: SleepContextRecord?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "moon.zzz").foregroundStyle(Color(SemanticColorTokens.foundationSageInk))
            VStack(alignment: .leading, spacing: 4) {
                Text("\(record.bedtime.formatted(date: .abbreviated, time: .shortened))–\(record.wakeTime.formatted(date: .omitted, time: .shortened))")
                    .font(.lifeboard(.bodyEmphasis))
                Text(TrackSectionCopy.sleepDetail(record))
                    .font(.lifeboard(.caption1)).foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            Spacer()
            Menu {
                Button("Edit", systemImage: "pencil") {
                    editingSleep = record
                    showsSleep = true
                }
                if let receipt = store.activeCorrection(domain: .sleep, sourceID: record.id) {
                    Button("Undo last edit", systemImage: "arrow.uturn.backward") {
                        Task { await store.undoCorrection(receipt) }
                    }
                }
                Button("Delete", systemImage: "trash", role: .destructive) { Task { await store.deleteSleep(record, offersUndo: true) } }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Actions for sleep entry")
        }
        .padding(.vertical, 8)
        .privacySensitive()
    }
}

// MARK: - Track section copy and derivations
//
// Shared by more than one module. Keeping them in one namespace is what stops
// the same date-window or label logic being pasted into each section struct.

@MainActor
enum TrackSectionCopy {
    /// "Rest 3/5 · 2 wake-ups" for a sleep history row.
    static func sleepDetail(_ record: SleepContextRecord) -> String {
        let count = record.interruptionCount
        let wakeUps = switch count {
        case 0: String(localized: "No wake-ups")
        case 1: String(localized: "1 wake-up")
        default: String(localized: "\(count) wake-ups")
        }
        return record.perceivedRest.map { String(localized: "Rest \($0)/5 · \(wakeUps)") } ?? wakeUps
    }

    /// "1 day" / "12 days", without "day(s)". Nonisolated because option-rail
    /// title closures call it.
    nonisolated static func dayCount(_ count: Int) -> String {
        count == 1 ? String(localized: "1 day") : String(localized: "\(count) days")
    }

    static func milliliters(_ amount: Double) -> String {
        Measurement(value: amount.rounded(), unit: UnitVolume.milliliters)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static func moodCheckInDetail(_ checkIn: MoodEnergyCheckInValue) -> String {
        let time = checkIn.createdAt.formatted(date: .abbreviated, time: .shortened)
        guard let energy = checkIn.energy else { return time }
        return String(localized: "Energy \(energy)/5 · \(time)")
    }

    /// "Mostly lighter · average energy 3.2/5". The facts, not a reading.
    static func moodTrendDescription(_ summary: MoodTrendSummary) -> String {
        let feeling = switch summary.averageValence {
        case 1.5...: String(localized: "Mostly lighter")
        case ..<(-1.5): String(localized: "Mostly heavier")
        default: String(localized: "Varied")
        }
        guard let energy = summary.averageEnergy else { return feeling }
        let average = energy.formatted(.number.precision(.fractionLength(1)))
        return String(localized: "\(feeling) · average energy \(average)/5")
    }

    static func starterPackTitle(_ pack: StarterPack) -> String {
        StarterPackCopy.title(pack)
    }

    static func stepCount(_ count: Int) -> String {
        count == 1 ? String(localized: "1 step") : String(localized: "\(count) steps")
    }

    /// "Target 16 hr, 30 min" — the old "Target 16h" dropped the half hour.
    static func fastingTargetText(_ target: TimeInterval?) -> String {
        guard let target else { return String(localized: "No target") }
        return String(localized: "Target \(LifeBoardDuration.text(seconds: target))")
    }

    /// "Fasting for 3 hours, 12 minutes" — what VoiceOver says instead of
    /// reading the H:MM:SS clock as three numbers.
    static func fastingSpokenElapsed(_ interval: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = interval >= 3_600 ? [.hour, .minute] : [.minute]
        formatter.zeroFormattingBehavior = .dropAll
        let spoken = formatter.string(from: max(60, interval)) ?? ""
        return String(localized: "Fasting for \(spoken)")
    }

    /// Human copy for a failed fasting write. The store's own errors already
    /// say what to do; anything else never shows a system message.
    static func fastingFailure(_ error: Error) -> String {
        if let known = error as? FastingTimerStoreError, let text = known.errorDescription { return text }
        return String(localized: "Couldn’t save the fast. Try again.")
    }

    static func fastingClock(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        return String(format: "%d:%02d:%02d", total / 3_600, (total % 3_600) / 60, total % 60)
    }

    /// The care lenses and History share one window, expressed in whole days
    /// back from the start of today so a record logged this morning is never
    /// filtered out by a clock-time cutoff.
    static func careHistoryCutoff(days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -(days - 1), to: Calendar.current.startOfDay(for: Date())) ?? .distantPast
    }

    static func hydrationHistory(_ store: TrackFoundationStore, days: Int) -> [HydrationLog] {
        store.hydrationHistory.filter { $0.timestamp >= careHistoryCutoff(days: days) }
    }

    static func sleepHistory(_ store: TrackFoundationStore, days: Int) -> [SleepContextRecord] {
        store.sleepRecords.filter { $0.bedtime >= careHistoryCutoff(days: days) }
    }
}

// MARK: - Track modules

// MARK: - Track presentation

private struct TrackComposerSheets: ViewModifier {
    let store: TrackFoundationStore
    let fastingTimerStore: FastingTimerStore
    let sourcePickerRepository: any TypedSourcePickerRepository
    let reloadFasting: () async -> Void
    @Binding var showsFastingComposer: Bool
    @Binding var fastingError: String?
    @Binding var showsMood: Bool
    @Binding var editingMood: MoodEnergyCheckInValue?
    @Binding var showsSleep: Bool
    @Binding var editingSleep: SleepContextRecord?
    @Binding var showsStarterPacks: Bool
    @Binding var showsHabitResilience: Bool
    @Binding var showsRoutineComposer: Bool
    @Binding var editingRoutine: RoutineDefinition?
    @Binding var showsHydrationTarget: Bool

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $showsFastingComposer) {
                FastingComposer { target, reminders in
                    Task {
                        do {
                            _ = try await fastingTimerStore.start(targetDuration: target, reminderOffsets: reminders)
                            await reloadFasting()
                        } catch {
                            fastingError = TrackSectionCopy.fastingFailure(error)
                        }
                    }
                }
            }
            .sheet(isPresented: $showsMood, onDismiss: {
                editingMood = nil
                Task { await store.load() }
            }) {
                MoodSheet(
                    store: store.mood,
                    edit: editingMood.map { checkIn in
                        MoodEdit(
                            checkIn: checkIn,
                            save: { await store.saveMood($0) },
                            delete: { Task { await store.deleteMood(checkIn, offersUndo: true) } }
                        )
                    },
                    closesAfterLog: true
                )
            }
            .sheet(isPresented: $showsSleep, onDismiss: { editingSleep = nil }) {
                SleepContextComposer(existing: editingSleep) { record in
                    await store.saveSleep(record)
                    return store.errorMessage == nil
                }
            }
            .sheet(isPresented: $showsStarterPacks) { StarterPackBrowser(store: store) }
            .sheet(isPresented: $showsHabitResilience) {
                HabitResilienceLibrary(
                    repository: sourcePickerRepository,
                    policies: store.habitPolicies,
                    groups: store.habitGroups,
                    history: store.habitOccurrenceHistory,
                    reload: { await store.load() },
                    save: { policy in
                        await store.saveHabitPolicy(policy)
                        guard store.errorMessage == nil else { return false }
                        // Reminders leave the days off out, so they are planned again.
                        TaskNotificationDispatcher.postOnMain(name: .homeHabitMutation, object: nil)
                        return true
                    },
                    recover: { habitID, day in await store.recoverHabit(habitID: habitID, day: day) },
                    undoRecovery: { habitID, day in await store.undoHabitRecovery(habitID: habitID, day: day) },
                    saveGroup: { group in Task { await store.saveHabitGroup(group) } },
                    deleteGroup: { group in Task { await store.deleteHabitGroup(group) } }
                )
            }
            .sheet(isPresented: $showsRoutineComposer, onDismiss: { editingRoutine = nil }) {
                RoutineComposerSheet(store: store, routine: editingRoutine, sourcePickerRepository: sourcePickerRepository)
            }
            .sheet(isPresented: $showsHydrationTarget) {
                HydrationTargetComposer(currentTarget: store.snapshot.hydrationTargetMilliliters) { milliliters in
                    await store.setHydrationTarget(milliliters)
                    return store.errorMessage == nil
                }
            }
            .modifier(RoutineStartChoice(store: store))
            .modifier(RoutineRunnerCover(store: store))
    }
}

// MARK: - Typed Track destinations

/// A focused goals library used by Home and external deep links. Goal detail
/// remains ID-based so restoration always resolves the current repository copy.
struct GoalsDestinationView: View {
    @State private var store: TrackFoundationStore
    private let sourcePickerRepository: any TypedSourcePickerRepository
    private let router: AppRouter
    @State private var showsComposer = false
    @State private var editingGoal: GoalDefinition?
    @State private var linkingGoal: GoalDefinition?
    @State private var pendingDeletion: GoalDefinition?
    @State private var undoReceipt: GoalTransitionReceipt?

    init(
        repository: CoreDataTrackFoundationRepository,
        phaseIIRepository: any PhaseIIRepository,
        goalSampleProvider: (any GoalSampleRepository)?,
        sourcePickerRepository: any TypedSourcePickerRepository,
        router: AppRouter
    ) {
        _store = State(initialValue: TrackFoundationStore(
            repository: repository,
            phaseIIRepository: phaseIIRepository,
            goalSampleProvider: goalSampleProvider
        ))
        self.sourcePickerRepository = sourcePickerRepository
        self.router = router
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    SceneryTitle(String(localized: "Goals"))
                    Spacer(minLength: 8)
                    Button("Add goal", systemImage: "plus") {
                        editingGoal = nil
                        showsComposer = true
                    }
                    .buttonStyle(.lifeBoardPrimaryCompact)
                    .fixedSize()
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("goals.add")
                }

                if store.isLoading, store.definitions.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 160)
                } else if let error = store.errorMessage, store.definitions.isEmpty {
                    StatusSurface(
                        state: .recoverableError,
                        title: String(localized: "Couldn’t load goals"),
                        message: error
                    )
                    Button("Try again") { Task { await store.load() } }
                        .buttonStyle(.lifeBoardPrimaryCompact)
                        .frame(maxWidth: .infinity, minHeight: 44)
                } else if store.definitions.isEmpty {
                    StatusSurface(
                        state: .empty,
                        title: String(localized: "No goals yet"),
                        message: String(localized: "Link tasks and habits to see progress.")
                    )
                } else {
                    ForEach(groupedGoals, id: \.status) { group in
                        Text(group.status.displayName)
                            .font(Typography.sectionTitle())
                        ForEach(group.goals) { goal in
                            goalRow(goal)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 80)
        }
        .background { FeatureScenicCanvas(.goals) }
        .titleShownInContent(String(localized: "Goals"))
        .accessibilityIdentifier("track.goals.destination")
        .task { await store.load() }
        .sheet(isPresented: $showsComposer, onDismiss: { editingGoal = nil }) {
            GoalComposer(existing: editingGoal) { draft in
                await store.saveGoal(existing: editingGoal, draft: draft)
                return store.errorMessage == nil
            }
        }
        .sheet(item: $linkingGoal) { goal in
            GoalLinkComposer(goal: goal, sourcePickerRepository: sourcePickerRepository) { source, sourceID in
                await store.saveGoalLink(goalID: goal.id, source: source, sourceID: sourceID)
            }
        }
        .confirmationDialog(
            "Delete goal?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete goal", role: .destructive) {
                guard let goal = pendingDeletion else { return }
                pendingDeletion = nil
                Task { await store.deleteGoal(goal) }
            }
            Button("Cancel", role: .cancel) { pendingDeletion = nil }
        } message: {
            Text("Linked tasks and habits aren’t changed.")
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            GoalReceiptInset(store: store, transition: $undoReceipt)
        }
        .alert(store.errorMessage ?? "", isPresented: Binding(
            // With no goals the page itself says what went wrong, and the
            // composer shows its own failure.
            get: { store.errorMessage != nil && store.definitions.isEmpty == false && showsComposer == false },
            set: { if !$0 { store.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} }
    }

    private var groupedGoals: [(status: GoalStatus, goals: [GoalDefinition])] {
        GoalStatus.allCases.compactMap { status in
            let goals = store.definitions
                .filter { $0.effectiveStatus == status }
                .sorted { $0.updatedAt > $1.updatedAt }
            return goals.isEmpty ? nil : (status, goals)
        }
    }

    private func goalRow(_ goal: GoalDefinition) -> some View {
        GoalCard(
            goal: goal,
            store: store,
            sources: sourcePickerRepository,
            router: router,
            actions: GoalCardActions(
                open: { router.push(.goal(goal.id), in: .track) },
                link: { linkingGoal = goal },
                edit: { editingGoal = goal; showsComposer = true },
                revise: { revise(goal) },
                transition: { transition(goal, to: $0) },
                delete: { pendingDeletion = goal }
            )
        )
        .accessibilityIdentifier("goals.goal.\(goal.id.uuidString)")
    }

    private func revise(_ goal: GoalDefinition) {
        Task {
            guard let receipt = await store.transitionGoal(goal, to: .revised, reason: "Revision started by user") else { return }
            undoReceipt = receipt
            editingGoal = receipt.after
            showsComposer = true
        }
    }

    private func transition(_ goal: GoalDefinition, to status: GoalStatus) {
        Task { undoReceipt = await store.transitionGoal(goal, to: status, reason: "Changed by user") }
    }
}

struct TrackUniversalCaptureView: View {
    let kind: CaptureKind
    @State private var store: TrackFoundationStore
    @Environment(\.dismiss) private var dismiss

    init(
        kind: CaptureKind,
        repository: CoreDataTrackFoundationRepository,
        phaseIIRepository: any PhaseIIRepository,
        linkedMutationApplier: (any RoutineLinkedMutationApplying)? = nil
    ) {
        self.kind = kind
        _store = State(initialValue: TrackFoundationStore(
            repository: repository,
            phaseIIRepository: phaseIIRepository,
            linkedMutationApplier: linkedMutationApplier
        ))
    }

    var body: some View {
        Group {
            switch kind {
            case .mood:
                MoodSheetContent(store: store.mood)
            case .hydration:
                WaterSheetContent(store: store.water)
            case .medicationEvent:
                // composer-kit:allow-list selection list of due events with swipe
                // resolution; row semantics are the surface, not chrome.
                List {
                    if store.snapshot.unresolvedMedicationEvents.isEmpty {
                        StatusSurface(
                            state: .noRecord,
                            title: String(localized: "No doses due"),
                            message: "",
                            density: .compact
                        )
                    } else {
                        ForEach(store.snapshot.unresolvedMedicationEvents) { event in
                            Section(store.medicationName(id: event.medicationID)) {
                                Button("Taken", systemImage: "checkmark.circle") { resolve(event, .taken) }
                                Button("Skipped", systemImage: "forward.circle") { resolve(event, .skipped) }
                                Button("Snooze", systemImage: "clock") { resolve(event, .snoozed) }
                            }
                        }
                    }
                }
                .lifeBoardFormSurface()
                .navigationTitle("Medication")
            case .routineRun:
                List(store.routines) { routine in
                    Button {
                        Task { await store.chooseRoutineStart(routine) }
                    } label: {
                        Label(routine.title, systemImage: "play.circle.fill")
                    }
                }
                .overlay {
                    if store.routines.isEmpty {
                        StatusSurface(
                            state: .empty,
                            title: String(localized: "No routines yet"),
                            message: String(localized: "Add one in Track."),
                            density: .compact
                        )
                    }
                }
                .safeAreaInset(edge: .top) { RoutineFinishReceiptBar(store: store).padding(.horizontal, 20) }
                .navigationTitle("Start routine")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) } }
                .modifier(RoutineStartChoice(store: store))
                .modifier(RoutineRunnerCover(store: store))
            default:
                StatusSurface(
                    state: .unavailable,
                    title: String(localized: "Not available"),
                    message: String(localized: "Can’t log this on this device."),
                    density: .compact
                )
            }
        }
        .task { await store.load() }
    }

    private func resolve(_ event: MedicationEventValue, _ status: MedicationEventStatus) {
        Task { await store.resolveMedication(event: event, status: status); dismiss() }
    }
}

private struct HabitResilienceLibrary: View {
    private enum LoadState {
        case loading
        case loaded([TypedSourcePickerItem])
        case failed(String)
    }

    let repository: any TypedSourcePickerRepository
    let policies: [HabitResiliencePolicy]
    let groups: [HabitGroup]
    let history: [UUID: [HabitOccurrenceEvidence]]
    let reload: () async -> Void
    let save: (HabitResiliencePolicy) async -> Bool
    let recover: (UUID, PlanningDay) async -> HabitRecoveryReceipt?
    let undoRecovery: (UUID, PlanningDay) async -> Bool
    let saveGroup: (HabitGroup) -> Void
    let deleteGroup: (HabitGroup) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var state: LoadState = .loading
    /// Paused until resumed. A pause with an end is in the policy.
    @State private var paused: Set<UUID> = []
    @State private var groupPendingDeletion: HabitGroup?
    @Environment(\.habitTimeOff) private var habitTimeOff

    var body: some View {
        NavigationStack {
            Group {
                switch state {
                case .loading:
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .failed(let message):
                    StatusSurface(
                        state: .recoverableError,
                        title: String(localized: "Couldn’t load habits"),
                        message: message
                    )
                case .loaded(let habits) where habits.isEmpty:
                    StatusSurface(
                        state: .empty,
                        title: String(localized: "No habits yet"),
                        message: String(localized: "Add a habit to set days off.")
                    )
                case .loaded(let habits):
                    // composer-kit:allow-list navigation list of groups and habits;
                    // NavigationLink rows and Section headers are load-bearing.
                    List {
                        Section("All habits") { HabitAllTimeOffRows(onChange: reload) }
                        Section("Groups") {
                            NavigationLink {
                                HabitGroupEditor(group: nil, nextOrdinal: groups.count, save: saveGroup)
                            } label: {
                                Label("Create group", systemImage: "plus.circle")
                            }
                            ForEach(groups) { group in
                                HStack {
                                    NavigationLink {
                                        HabitGroupEditor(group: group, nextOrdinal: group.ordinal, save: saveGroup)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(group.title)
                                            Text(group.planningContext.displayName)
                                                .font(.lifeboard(.caption1))
                                                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                                        }
                                    }
                                    Menu {
                                        Button("Delete group", systemImage: "trash", role: .destructive) {
                                            groupPendingDeletion = group
                                        }
                                    } label: {
                                        Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                                    }
                                    .accessibilityLabel("Actions for \(group.title)")
                                }
                            }
                        }
                        Section("Habits") {
                            ForEach(habits) { habit in
                                NavigationLink {
                                    HabitResilienceEditor(
                                        habit: habit,
                                        policy: policy(for: habit.id),
                                        groups: groups,
                                        history: history[habit.id] ?? [],
                                        recover: recover,
                                        undoRecovery: undoRecovery,
                                        save: save
                                    )
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(habit.title)
                                        Text(HabitPolicyLine.text(policy(for: habit.id), isPaused: paused.contains(habit.id)))
                                            .font(.lifeboard(.caption1))
                                            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                                    }
                                    .padding(.vertical, 4)
                                }
                                .accessibilityIdentifier("track.habit.resilience.\(habit.id.uuidString)")
                            }
                        }
                    }
                    .lifeBoardFormSurface()
                }
            }
            .navigationTitle("Habit settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }
            }
            .task { await load() }
            .onReceive(NotificationCenter.default.publisher(for: .homeHabitMutation)) { _ in Task { await loadPaused() } }
            .confirmationDialog(
                "Delete group?",
                isPresented: Binding(get: { groupPendingDeletion != nil }, set: { if !$0 { groupPendingDeletion = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete group", role: .destructive) {
                    guard let group = groupPendingDeletion else { return }
                    groupPendingDeletion = nil
                    deleteGroup(group)
                }
                Button("Cancel", role: .cancel) { groupPendingDeletion = nil }
            } message: {
                Text("Its habits move to Ungrouped.")
            }
        }
    }

    private func load() async {
        state = .loading
        do {
            state = .loaded(try await repository.candidates(for: .habit, query: ""))
        } catch {
            // A system error description is not written for a person.
            state = .failed(String(localized: "Close and reopen to try again."))
        }
        await loadPaused()
    }

    private func loadPaused() async {
        guard let pauses = try? await habitTimeOff?.pauses() else { return }
        paused = Set(pauses.filter { $0.value == .untilResumed }.keys)
    }

    private func policy(for habitID: UUID) -> HabitResiliencePolicy {
        policies.first(where: { $0.habitID == habitID }) ?? HabitResiliencePolicy(habitID: habitID)
    }
}

private struct HabitGroupEditor: View {
    let group: HabitGroup?
    let nextOrdinal: Int
    let save: (HabitGroup) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var planningContext: PlanningContext

    init(group: HabitGroup?, nextOrdinal: Int, save: @escaping (HabitGroup) -> Void) {
        self.group = group
        self.nextOrdinal = nextOrdinal
        self.save = save
        _title = State(initialValue: group?.title ?? "")
        _planningContext = State(initialValue: group?.planningContext ?? .neutral)
    }

    var body: some View {
        ComposerScaffold(
            title: group == nil ? String(localized: "New group") : String(localized: "Edit group"),
            confirmTitle: "Save",
            isConfirmEnabled: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
            identifier: "track.habitGroup.composer",
            onConfirm: commit
        ) {
            HabitGroupDetailSection(title: $title, planningContext: $planningContext)
        }
    }

    private func commit() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        save(HabitGroup(
            id: group?.id ?? UUID(),
            title: trimmed,
            planningContext: planningContext,
            ordinal: group?.ordinal ?? nextOrdinal,
            createdAt: group?.createdAt ?? Date()
        ))
        dismiss()
    }
}

private struct HabitGroupDetailSection: View {
    @Binding var title: String
    @Binding var planningContext: PlanningContext

    var body: some View {
        ComposerSection(
            "Group",
            footer: "Groups don’t change a habit’s history."
        ) {
            ComposerField(
                "Group name",
                prompt: "Group name",
                text: $title,
                showsLabel: false,
                identifier: "track.habitGroup.name"
            )
            OptionRail(
                "Context",
                selection: $planningContext,
                values: PlanningContext.allCases,
                identifierPrefix: "track.habitGroup.context",
                title: { $0.displayName }
            )
        }
    }
}


private struct ResilienceGroupSection: View {
    @Binding var groupID: UUID?
    let groups: [HabitGroup]

    var body: some View {
        ComposerSection("Group") {
            MenuRow(
                "Habit group",
                selection: $groupID,
                values: [UUID?.none] + groups.map { UUID?.some($0.id) },
                title: { id in
                    guard let id else { return String(localized: "Ungrouped") }
                    return groups.first { $0.id == id }?.title ?? String(localized: "Ungrouped")
                },
                identifier: "track.resilience.group"
            )
        }
    }
}

private struct ResilienceRecoverySection: View {
    @Binding var recoveryEnabled: Bool
    @Binding var streakPresentation: HabitStreakPresentation

    var body: some View {
        ComposerSection(
            "Recovery",
            footer: "Recovered days count as done and stay marked."
        ) {
            // Stays a real `Toggle` with a restyled `ToggleStyle`. The
            // accessibility-XXXL suite drives `app.switches["Allow
            // recovery"]`, and only a genuine Toggle reports as `.switch`.
            Toggle("Allow recovery", isOn: $recoveryEnabled)
                .toggleStyle(.lifeBoardClay)
            OptionRail(
                "Show",
                selection: $streakPresentation,
                values: [.gradeAndStreak, .countsOnly],
                identifierPrefix: "track.resilience.presentation",
                title: {
                    $0 == .gradeAndStreak
                        ? String(localized: "Grade and streak")
                        : String(localized: "Counts only")
                }
            )
        }
    }
}

private struct ResilienceMinimumSection: View {
    @Binding var minimumKind: HabitResilienceEditor.MinimumKind
    @Binding var minimumValue: Double
    @Binding var minimumUnit: String

    var body: some View {
        ComposerSection(
            "Minimum version",
            footer: "Offered on low-energy days instead of the full target."
        ) {
            OptionRail(
                "Low-energy minimum",
                selection: $minimumKind,
                values: HabitResilienceEditor.MinimumKind.allCases,
                identifierPrefix: "track.resilience.minimum",
                title: \.title
            )
            if [.quota, .timed, .quantitative].contains(minimumKind) {
                ComposerNumberField(
                    "Amount",
                    value: $minimumValue,
                    unit: minimumKind == .timed
                        ? String(localized: "min")
                        : (minimumKind == .quantitative ? nil : String(localized: "times"))
                )
                if minimumKind == .quantitative {
                    ComposerField("Unit", prompt: "grams, pages, reps…", text: $minimumUnit)
                }
            }
        }
    }
}

private struct HabitResilienceEditor: View {
    fileprivate enum MinimumKind: String, CaseIterable, Identifiable {
        case none, binary, avoidance, quota, timed, quantitative
        var id: String { rawValue }
        var title: String {
            switch self {
            case .none: String(localized: "None")
            case .binary: String(localized: "A check-in")
            case .avoidance: String(localized: "Stay within limit")
            case .quota: String(localized: "Reduced count")
            case .timed: String(localized: "Reduced time")
            case .quantitative: String(localized: "Reduced amount")
            }
        }
    }

    let habit: TypedSourcePickerItem
    let originalPolicy: HabitResiliencePolicy
    let groups: [HabitGroup]
    let history: [HabitOccurrenceEvidence]
    let recover: (UUID, PlanningDay) async -> HabitRecoveryReceipt?
    let undoRecovery: (UUID, PlanningDay) async -> Bool
    let save: (HabitResiliencePolicy) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var recoveryEnabled: Bool
    @State private var streakPresentation: HabitStreakPresentation
    @State private var offDays: Set<PlanningDay>
    @State private var groupID: UUID?
    @State private var recoveryReceipts: [HabitRecoveryReceipt]
    @State private var vacationRanges: [HabitVacationRange]
    @State private var backfillDays: Int
    @State private var minimumKind: MinimumKind
    @State private var minimumValue: Double
    @State private var minimumUnit: String
    @State private var vacationStart = Date()
    @State private var vacationEnd = Date()
    @State private var mutatingDays: Set<PlanningDay> = []
    @State private var commitPhase: LifeBoardComposerPhase = .idle

    init(
        habit: TypedSourcePickerItem,
        policy: HabitResiliencePolicy,
        groups: [HabitGroup],
        history: [HabitOccurrenceEvidence],
        recover: @escaping (UUID, PlanningDay) async -> HabitRecoveryReceipt?,
        undoRecovery: @escaping (UUID, PlanningDay) async -> Bool,
        save: @escaping (HabitResiliencePolicy) async -> Bool
    ) {
        self.habit = habit
        originalPolicy = policy
        self.groups = groups
        self.history = history
        self.recover = recover
        self.undoRecovery = undoRecovery
        self.save = save
        _recoveryEnabled = State(initialValue: policy.recoveryEnabled)
        _streakPresentation = State(initialValue: policy.streakPresentation)
        _offDays = State(initialValue: policy.offDays)
        _groupID = State(initialValue: policy.groupID)
        _recoveryReceipts = State(initialValue: policy.recoveryReceipts)
        _vacationRanges = State(initialValue: policy.vacationRanges)
        _backfillDays = State(initialValue: policy.backfillPolicy.allowedDays)
        _minimumKind = State(initialValue: Self.minimumKind(for: policy.minimumTarget))
        _minimumValue = State(initialValue: Self.minimumValue(for: policy.minimumTarget))
        _minimumUnit = State(initialValue: Self.minimumUnit(for: policy.minimumTarget))
    }

    var body: some View {
        // A pushed editor, so `ComposerPage` rather than the sheet
        // scaffold: the host already owns the navigation stack and the title.
        ComposerPage(
            identifier: "track.resilience.editor"
        ) {
            ResilienceGroupSection(groupID: $groupID, groups: groups)
            ResilienceRecoverySection(
                recoveryEnabled: $recoveryEnabled,
                streakPresentation: $streakPresentation
            )
            ResilienceMinimumSection(
                minimumKind: $minimumKind,
                minimumValue: $minimumValue,
                minimumUnit: $minimumUnit
            )
            backfillAndVacationSection
            historySection
            exceptionsSection
        } commit: {
            ComposerCommitBar(
                title: String(localized: "Save"),
                phase: commitPhase,
                isEnabled: true,
                identifier: "track.resilience.commit",
                action: commit
            )
        }
    }

    /// The last three sections stay computed rather than becoming structs
    /// because each closes over instance helpers (`recoveryHistoryRow`,
    /// `recentHistory`). Extracting them would mean threading
    /// four more bindings and a view builder through an initializer for no
    /// structural gain; the first three sections carry the frame reduction.
    @ViewBuilder
    private var backfillAndVacationSection: some View {
        ComposerSection(
            "Vacation",
            footer: "Days off don’t break your streak."
        ) {
            OptionRail(
                "Log past days",
                selection: $backfillDays,
                values: [0, 7, 30],
                identifierPrefix: "track.resilience.backfill",
                title: { $0 == 0 ? String(localized: "Today only") : TrackSectionCopy.dayCount($0) }
            )
            DateCapsuleRow("Vacation starts", selection: $vacationStart, components: [.date])
            DateCapsuleRow(
                "Vacation ends",
                selection: $vacationEnd,
                components: [.date],
                minimum: vacationStart
            )
            Button {
                let calendar = Calendar.current
                Haptic.commit.play()
                vacationRanges.append(HabitVacationRange(
                    startDay: PlanningDay(date: vacationStart, timeZone: calendar.timeZone, calendar: calendar),
                    endDay: PlanningDay(date: vacationEnd, timeZone: calendar.timeZone, calendar: calendar),
                    label: "Vacation"
                ))
            } label: {
                Label("Add vacation", systemImage: "plus.circle")
            }
            .buttonStyle(.lifeBoardChip)

            ForEach(vacationRanges) { range in
                ComposerRow(range.label ?? String(localized: "Time off"), detail: vacationSummary(range)) {
                    Button {
                        vacationRanges.removeAll { $0.id == range.id }
                    } label: {
                        Image(systemName: "trash")
                            .font(.lifeboard(.support))
                            .foregroundStyle(Color.lifeboard(.statusDanger))
                            .frame(width: 34, height: 34)
                            .lifeBoardClaySurface(.well, cornerRadius: Radius.pill)
                    }
                    .buttonStyle(.plain)
                    .minimumHitTarget()
                    .accessibilityLabel("Remove vacation")
                }
            }
        }
    }

    @ViewBuilder
    private var historySection: some View {
        ComposerSection("30-day history") {
            if recentHistory.isEmpty {
                Text("Nothing due in the last 30 days.")
                    .font(.lifeboard(.support))
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            } else {
                ForEach(recentHistory) { entry in
                    recoveryHistoryRow(entry)
                }
            }
        }
    }

    private var exceptionsSection: some View {
        ComposerSection {
            HabitDaysOffSection(days: $offDays, identifierPrefix: "track.resilience")
        }
    }

    private func commit() {
        if case .running = commitPhase { return }
        var policy = originalPolicy
        policy.habitID = habit.id
        policy.groupID = groupID
        policy.recoveryEnabled = recoveryEnabled
        policy.streakPresentation = streakPresentation
        policy.offDays = offDays
        policy.recoveryReceipts = recoveryReceipts
        policy.vacationRanges = vacationRanges
        policy.backfillPolicy = backfillDays == 0 ? .disabled : .window(days: backfillDays)
        policy.minimumTarget = resolvedMinimumTarget
        policy.updatedAt = Date()
        commitPhase = .running(progress: nil)
        Task {
            if await save(policy) {
                commitPhase = .success(receipt: .init())
                dismiss()
            } else {
                commitPhase = .recoverableFailure(.init(
                    message: String(localized: "Couldn’t save settings."),
                    recovery: .retry
                ))
            }
        }
    }
}

extension HabitResilienceEditor {
    @ViewBuilder
    private func recoveryHistoryRow(_ occurrence: HabitOccurrenceEvidence) -> some View {
        let receipt = recoveryReceipts.first(where: { $0.day == occurrence.day })
        let isRecovered = receipt != nil && occurrence.resolution == .completed
        let dayTitle = exceptionTitle(occurrence.day)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(dayTitle)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                Text(historyStatus(occurrence, recovered: isRecovered))
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            Spacer(minLength: 8)
            if mutatingDays.contains(occurrence.day) {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Updating recovery")
            } else if let receipt {
                Button("Undo") {
                    Task {
                        mutatingDays.insert(occurrence.day)
                        let reverted = await undoRecovery(habit.id, occurrence.day)
                        if reverted { recoveryReceipts.removeAll { $0.id == receipt.id } }
                        mutatingDays.remove(occurrence.day)
                    }
                }
                .buttonStyle(.lifeBoardChip)
                .accessibilityLabel("Undo recovery for \(dayTitle)")
            } else if recoveryEnabled && offDays.contains(occurrence.day) == false {
                Button(occurrence.resolution == .completed ? "Mark recovered" : "Recover") {
                    Task {
                        mutatingDays.insert(occurrence.day)
                        if let receipt = await recover(habit.id, occurrence.day) {
                            recoveryReceipts.removeAll { $0.day == occurrence.day }
                            recoveryReceipts.append(receipt)
                        }
                        mutatingDays.remove(occurrence.day)
                    }
                }
                .buttonStyle(.lifeBoardPrimaryCompact)
                .tint(Color(SemanticColorTokens.foundationSageInk))
                .accessibilityIdentifier("track.habit.recover.\(occurrence.id)")
            }
        }
        .frame(minHeight: 44)
    }

    private var recentHistory: [HabitOccurrenceEvidence] {
        history
            .filter(\.isDue)
            .sorted { $0.day > $1.day }
            .prefix(30)
            .map { $0 }
    }

    /// Glossary words: a quit habit has clean days and slips, and a person's
    /// planned break is a day off.
    private func historyStatus(_ entry: HabitOccurrenceEvidence, recovered: Bool) -> String {
        if offDays.contains(entry.day) { return String(localized: "Day off") }
        if recovered { return String(localized: "Recovered") }
        switch entry.resolution {
        case .due, .missing: return String(localized: "Not logged")
        case .explicitZero: return String(localized: "Logged 0")
        case .partial:
            if let value = entry.recordedValue {
                let amount = value.formatted()
                return String(localized: "In progress · \(amount)")
            }
            return String(localized: "In progress")
        case .completed: return String(localized: "Done")
        case .abstained: return String(localized: "Clean day")
        case .lapsed: return String(localized: "Slip")
        case .manuallySkipped: return String(localized: "Skipped")
        case .offDay: return String(localized: "Day off")
        case .paused: return String(localized: "Paused")
        case .failed:
            return entry.failureReason.map { String(localized: "Couldn’t update · \($0)") }
                ?? String(localized: "Couldn’t update")
        case .unresolved: return String(localized: "Needs review")
        case .recovered: return String(localized: "Recovered")
        }
    }

    private var resolvedMinimumTarget: HabitTarget? {
        let positiveValue = max(0, minimumValue)
        switch minimumKind {
        case .none: return nil
        case .binary: return .binary
        case .avoidance: return .avoidance
        case .quota: return positiveValue >= 1 ? .quota(count: Int(positiveValue.rounded()), period: .day) : nil
        case .timed: return positiveValue > 0 ? .timed(seconds: positiveValue * 60) : nil
        case .quantitative:
            let unit = minimumUnit.trimmingCharacters(in: .whitespacesAndNewlines)
            return positiveValue > 0 && !unit.isEmpty ? .quantitative(value: positiveValue, unit: unit) : nil
        }
    }

    private static func minimumKind(for target: HabitTarget?) -> MinimumKind {
        switch target {
        case nil: .none
        case .binary: .binary
        case .avoidance: .avoidance
        case .quota: .quota
        case .timed: .timed
        case .quantitative: .quantitative
        }
    }

    private static func minimumValue(for target: HabitTarget?) -> Double {
        switch target {
        case let .quota(count, _): Double(count)
        case let .timed(seconds): seconds / 60
        case let .quantitative(value, _): value
        default: 1
        }
    }

    private static func minimumUnit(for target: HabitTarget?) -> String {
        if case let .quantitative(_, unit) = target { return unit }
        return ""
    }

    private func vacationSummary(_ range: HabitVacationRange) -> String {
        let start = range.startDay.startDate()?.formatted(.dateTime.month(.abbreviated).day()) ?? "Start"
        let end = range.endDay.startDate()?.formatted(.dateTime.month(.abbreviated).day()) ?? "End"
        return "\(start) – \(end)"
    }

    private func exceptionTitle(_ day: PlanningDay) -> String {
        guard let date = day.startDate() else { return String(localized: "Day") }
        if Calendar.current.isDateInToday(date) {
            let shortDate = date.formatted(.dateTime.month(.abbreviated).day())
            return String(localized: "Today · \(shortDate)")
        }
        return date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}


private struct SleepContextComposer: View {
    let existing: SleepContextRecord?
    let save: (SleepContextRecord) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var bedtime: Date
    @State private var wake: Date
    @State private var rest: Int
    @State private var interruptions: Int
    @State private var notes: String
    @State private var commitPhase: LifeBoardComposerPhase = .idle
    @State private var successTrigger = 0

    init(existing: SleepContextRecord? = nil, save: @escaping (SleepContextRecord) async -> Bool) {
        self.existing = existing
        self.save = save
        let defaultWake = Date()
        _bedtime = State(initialValue: existing?.bedtime ?? Calendar.current.date(byAdding: .hour, value: -8, to: defaultWake) ?? defaultWake)
        _wake = State(initialValue: existing?.wakeTime ?? defaultWake)
        _rest = State(initialValue: existing?.perceivedRest ?? 3)
        _interruptions = State(initialValue: existing?.interruptionCount ?? 0)
        _notes = State(initialValue: existing?.notes ?? "")
    }

    var body: some View {
        ComposerScaffold(
            title: existing == nil ? String(localized: "Log sleep") : String(localized: "Edit sleep"),
            isPrivacySensitive: true,
            identifier: "track.sleep.composer"
        ) {
            SleepWindowSection(bedtime: $bedtime, wake: $wake)
            SleepQualitySection(rest: $rest, interruptions: $interruptions)
            SleepNotesSection(notes: $notes)
        } commit: {
            ComposerCommitBar(
                title: existing == nil ? String(localized: "Save sleep") : String(localized: "Save changes"),
                phase: commitPhase,
                isEnabled: wake >= bedtime,
                identifier: "track.sleep.commit",
                action: saveValue
            )
        }
        // No completion burst: this is a reversible log, and DESIGN.md keeps
        // the burst for completions. The commit bar's success is the feedback.
    }

    private func saveValue() {
        if case .running = commitPhase { return }
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let record = SleepContextRecord(
            id: existing?.id ?? UUID(),
            bedtime: bedtime,
            wakeTime: wake,
            perceivedRest: rest,
            interruptionCount: interruptions,
            notes: trimmed.isEmpty ? nil : trimmed,
            createdAt: existing?.createdAt ?? Date()
        )
        commitPhase = .running(progress: nil)
        Task {
            if await save(record) {
                commitPhase = .success(receipt: .init())
                successTrigger &+= 1
                dismiss()
            } else {
                commitPhase = .recoverableFailure(.init(
                    message: String(localized: "Couldn’t save sleep."),
                    recovery: .retry
                ))
            }
        }
    }
}

private struct SleepWindowSection: View {
    @Binding var bedtime: Date
    @Binding var wake: Date

    var body: some View {
        ComposerSection("Night") {
            DateCapsuleRow("Bedtime", selection: $bedtime)
            // The old `in: bedtime...` validation moves onto the control, so an
            // impossible wake time cannot be entered and then rejected by a
            // disabled commit button the person has to reason about.
            DateCapsuleRow("Wake time", selection: $wake, minimum: bedtime)
        }
    }
}

private struct SleepQualitySection: View {
    @Binding var rest: Int
    @Binding var interruptions: Int

    var body: some View {
        ComposerSection("How it felt") {
            BeadStepper(
                "Rest",
                value: $rest,
                in: 1...5,
                beadSymbol: "moon.fill",
                caption: Self.restCaption
            )
            ComposerDial(
                "Wake-ups",
                value: Binding(
                    get: { Double(interruptions) },
                    set: { interruptions = Int($0.rounded()) }
                ),
                in: 0...20,
                step: 1,
                unit: String(localized: "times"),
                diameter: 132
            )
        }
    }

    private static func restCaption(_ level: Int) -> String {
        switch level {
        case 1: String(localized: "Wrecked")
        case 2: String(localized: "Rough")
        case 3: String(localized: "Okay")
        case 4: String(localized: "Good")
        default: String(localized: "Rested")
        }
    }
}

private struct SleepNotesSection: View {
    @Binding var notes: String

    var body: some View {
        ComposerSection(
            "Notes",
            footer: "Hidden from widgets, Spotlight, Siri, and the Lock Screen."
        ) {
            ComposerField(
                "Private notes",
                prompt: "Add a note",
                text: $notes,
                shape: .prose(lineLimit: 3...8),
                showsLabel: false
            )
        }
    }
}

extension View {
    /// Delegates to the canonical clay depth scale. Previously carried a
    /// radius-9 shadow and a 0.5pt stroke, so Track cards sat at a different
    /// apparent height from the identical-looking cards on Plan and Home.
    func trackClayCard() -> some View {
        self.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
    }
}

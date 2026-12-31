import Accessibility
import Charts
import LifeBoardUI
import Observation
import SwiftUI

struct NutritionInitialFocusPresentationState: Equatable {
    private(set) var didApply = false

    mutating func consume(_ focus: NutritionHomeCardFocus) -> Bool {
        guard didApply == false else { return false }
        didApply = true
        return focus == .logMeal
    }
}

/// Today's nourishment, as the screen's one hero.
///
/// A `View` struct rather than a computed property on `NutritionView`: the same
/// `-Onone` stack budget that governs the Track tree applies here, and this file
/// is the second-largest view tree in the app.
///
/// The target is deliberately optional and deliberately quiet. `DESIGN.md`
/// forbids inferring wellbeing from a recorded number, so when a target exists
/// this reports distance from it as a fact and never as a grade, and when none
/// exists the energy figure stands alone rather than inventing a denominator.
struct NutritionView: View {
    @State private var store: NutritionTimelineStore
    @State private var initialFocusPresentation = NutritionInitialFocusPresentationState()
    /// The meal the composer is open on.
    @State private var draft: NutritionMealDraft?
    /// Opens once the voice sheet has closed.
    @State private var nextDraft: NutritionMealDraft?
    /// Looked up once the scanner has closed.
    @State private var scannedBarcode: String?
    @State private var showsBarcodeScanner = false
    @State private var scanMessage: String?
    @State private var showsVoiceCapture = false
    @State private var showsGoalComposer = false
    @State private var healthEducationDomain: HealthDomain?
    private let initialFocus: NutritionHomeCardFocus

    init(
        repository: any NutritionRepository,
        healthMetrics: any HealthMetricsReading = HealthCoordinator.shared.metricsReader,
        initialFocus: NutritionHomeCardFocus = .dailySummary
    ) {
        _store = State(initialValue: NutritionTimelineStore(
            repository: repository,
            healthMetrics: healthMetrics
        ))
        self.initialFocus = initialFocus
    }

    var body: some View {
        ScrollView {
            timelineContent
                .padding(20)
        }
        .accessibilityIdentifier("nutrition.timeline")
        // Paper grain, like every sibling feature root. Nutrition was the only
        // one of the three still on a flat canvas fill.
        .background { FeatureScenicCanvas(.nutritionSummary) }
        .titleShownInContent(String(localized: "Nutrition"))
        .toolbar { nutritionToolbar }
        .task {
            async let localLoad: Void = store.load()
            async let healthLoad: Void = store.prepareHealth()
            _ = await (localLoad, healthLoad)
            if initialFocusPresentation.consume(initialFocus) {
                logByHand()
            }
        }
        .task {
            guard let updates = await store.healthUpdates() else { return }
            for await event in updates {
                guard Task.isCancelled == false else { return }
                await store.applyHealthUpdate(event)
            }
        }
        .refreshable {
            async let localLoad: Void = store.load()
            async let healthLoad: Void = store.loadHealth()
            _ = await (localLoad, healthLoad)
        }
        .sheet(item: $draft) { NutritionMealComposer(draft: $0, onSave: save) }
        .sheet(isPresented: $showsVoiceCapture, onDismiss: openNextDraft) { voiceCaptureSheet }
        .sheet(isPresented: $showsGoalComposer) {
            NutritionGoalComposer(existing: store.goals.first) { macros in
                Task { await store.saveGoal(macros) }
            }
        }
        .sheet(item: $healthEducationDomain) { domain in
            HealthConnectionSheet(context: .init(.health, from: .nutrition))
        }
        .fullScreenCover(isPresented: $showsBarcodeScanner, onDismiss: openScan) { barcodeScannerCover }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            UndoReceiptInset(receipts: store.receipts, identifier: "nutrition.receipt")
        }
        .alert(store.errorMessage ?? String(localized: "Couldn’t update nutrition"), isPresented: Binding(
            get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} }
        .alert("Barcode scan", isPresented: Binding(
            get: { scanMessage != nil }, set: { if !$0 { scanMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(scanMessage ?? "") }
    }

    @ToolbarContentBuilder
    private var nutritionToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Daily target", systemImage: "target") { showsGoalComposer = true }
                .accessibilityIdentifier("nutrition.goal.open")
            Button("Scan barcode", systemImage: "barcode.viewfinder", action: beginBarcodeScan)
            Button("Log by voice", systemImage: "waveform") { showsVoiceCapture = true }
            Button("Log meal", systemImage: "plus", action: logByHand)
        }
    }

    private func beginBarcodeScan() {
        guard BarcodeScannerCapability.isAvailable else {
            scanMessage = BarcodeScanError.unavailable.localizedDescription
            return
        }
        showsBarcodeScanner = true
    }

    private func logByHand() { draft = NutritionMealDraft() }

    private func save(_ drafts: [NutritionMealDraft]) async -> Bool {
        guard await store.saveMeal(drafts) else { return false }
        if drafts.first?.entry == nil { Task { await offerHealth() } }
        return true
    }

    private func logAgain(_ meal: NutritionLogEntry) {
        Task {
            guard await store.logAgain(meal) else { return }
            await offerHealth()
        }
    }

    private func offerHealth() async {
        await HealthCoordinator.shared.jitCoordinator.offerConnectAfterReward(
            leadDomain: .nutrition,
            trigger: "nutrition_log_meal"
        )
    }

    private func openNextDraft() {
        draft = nextDraft
        nextDraft = nil
    }

    private func openScan() {
        guard let barcode = scannedBarcode else { return }
        scannedBarcode = nil
        Task { draft = await store.draft(scanned: barcode) }
    }

    private var barcodeScannerCover: some View {
        BarcodeScannerView(completion: handleBarcodeResult)
            .ignoresSafeArea()
    }

    private func handleBarcodeResult(_ result: Result<String, Error>) {
        switch result {
        case .success(let barcode): scannedBarcode = barcode
        case .failure(let error): scanMessage = error.localizedDescription
        }
        showsBarcodeScanner = false
    }

    @ViewBuilder
    private var timelineContent: some View {
        LazyVStack(alignment: .leading, spacing: 18) {
            SceneryTitle(String(localized: "Nutrition"))
            NutritionTodayHero(
                calories: store.summary.calories,
                targetCalories: store.summary.partialFields.contains(.calories)
                    ? nil : store.goals.first?.targetMacros.value(.calories),
                isPartial: store.summary.isPartial,
                source: store.summary.source,
                onLogMeal: logByHand
            )
            if store.recentMeals.isEmpty == false {
                NutritionRecentMeals(meals: store.recentMeals, onRepeat: logAgain)
            }
            nutritionHealthStatus
            macroSummary
            ForEach(NutritionMealSlot.allCases, id: \.self) { (slot: NutritionMealSlot) in
                NutritionMealSection(
                    slot: slot,
                    entries: store.entries(for: slot),
                    onEdit: { draft = NutritionMealDraft(editing: $0) },
                    // Reversible, so it runs at once and the receipt offers Undo.
                    onRemove: { (entry: NutritionLogEntry) in Task { await store.delete(entry) } }
                )
            }
            weeklyReportSection
        }
    }

    /// Voice logging reuses the save-first journal transcription control in
    /// its ephemeral search mode: audio is transcribed on-device, the
    /// temporary file is removed, and the text lands in the same reviewable
    /// composer as every other flow.
    private var voiceCaptureSheet: some View {
        let onSave: (String, TimeInterval, String?) async -> Bool = { path, _, transcription in
            defer { try? JournalAudioFiles.delete(relativePath: path) }
            let trimmed = transcription?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard trimmed.isEmpty == false else { return false }
            nextDraft = NutritionMealDraft(name: trimmed)
            showsVoiceCapture = false
            return true
        }
        return NavigationStack {
            JournalAudioCapture(purpose: .search, onSave: onSave)
                .navigationTitle("Log by voice")
                .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }

    /// The macros supporting the hero's energy figure.
    ///
    /// Energy itself moved into the hero, and the provenance line moved with it.
    /// Both used to appear twice on this screen — `DESIGN.md` calls duplicated
    /// counts and repeated headings out by name, and a person reading two
    /// identical "Totals from Apple Health" lines has to check whether they mean
    /// different things.
    private var macroSummary: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Macros")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { macroCells }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    macroCells
                }
                VStack(spacing: 8) { macroCells }
            }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var macroCells: some View {
        macro("Protein", value: store.summary.proteinGrams, unit: "g", field: .protein)
        macro("Carbs", value: store.summary.carbohydrateGrams, unit: "g", field: .carbohydrate)
        macro("Fat", value: store.summary.fatGrams, unit: "g", field: .fat)
    }

    /// An absent macro is `noRecord`, not an em dash and not zero. The dash read
    /// as a value in exactly the way `0` does — "Fat —" and "Fat 0 g" were
    /// indistinguishable to anyone scanning the row.
    private func macroReading(_ value: Double?, unit: String) -> MetricReading {
        guard let value else { return .noRecord }
        return value == 0
            ? .explicitZero(unit: unit)
            : .recorded(value: Int(value.rounded()).formatted(), unit: unit)
    }

    @ViewBuilder
    private var nutritionHealthStatus: some View {
        if store.isUpdatingAppleHealth {
            healthStatusCard(
                title: String(localized: "Updating Apple Health"),
                detail: String(localized: "Meal saved in LifeBoard."),
                symbol: "arrow.triangle.2.circlepath"
            )
        } else if let status = store.healthSnapshot?.statuses[.nutrition] {
            switch status.signal {
            case .setupRequired:
                healthStatusCard(
                    title: String(localized: "Connect Apple Health"),
                    detail: String(localized: "Use Health totals for calories and macros."),
                    symbol: "heart.text.clipboard",
                    actionTitle: String(localized: "Connect Health"),
                    action: { healthEducationDomain = .nutrition }
                )
            case .writeDenied:
                healthStatusCard(
                    title: String(localized: "Sharing off in Settings"),
                    detail: String(localized: "Meals still save in LifeBoard."),
                    symbol: "hand.raised"
                )
            case .stale, .partial, .offline:
                healthStatusCard(
                    title: String(localized: "Health totals may be out of date"),
                    detail: String(localized: "Refreshes automatically."),
                    symbol: "clock.arrow.circlepath"
                )
            case .unavailable:
                healthStatusCard(
                    title: String(localized: "Apple Health unavailable"),
                    detail: String(localized: "Showing meals logged here."),
                    symbol: "heart.slash"
                )
            case .protectedDataLocked:
                healthStatusCard(
                    title: String(localized: "Health data is locked"),
                    detail: String(localized: "Unlock to refresh."),
                    symbol: "lock"
                )
            case .noRecord:
                healthStatusCard(
                    title: String(localized: "No Health totals yet"),
                    detail: String(localized: "Meals logged here are below."),
                    symbol: "fork.knife"
                )
            case .loading:
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Updating Apple Health…").font(.subheadline)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            case .explicitZero, .recorded:
                EmptyView()
            }
        }
    }

    private func macro(_ title: String, value: Double?, unit: String, field: NutritionField) -> some View {
        MetricHero(
            label: title,
            reading: macroReading(value, unit: unit),
            timeframe: store.summary.partialFields.contains(field) ? String(localized: "partial") : nil,
            accessibilityID: "nutrition.macro.\(title.lowercased())"
        )
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .padding(12)
        .lifeBoardClaySurface(.well, fill: Color(SemanticColorTokens.foundationSurfaceSelected))
    }

    /// Honest trailing-week report: recorded energy per day, no goals or
    /// grades implied. Days without logs stay visibly empty.
    private var weeklyReportSection: some View {
        let report = store.weeklyReport
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Past 7 days")
            Text(store.summary.source == .appleHealth ? String(localized: "Daily totals from Apple Health") : String(localized: "From meals logged here"))
                .font(.caption)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            if report.allSatisfy({ ($0.calories ?? 0) == 0 }) {
                Text("Nothing logged this week")
                    .font(.subheadline).foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            } else {
                // Days without a log get no mark at all: a zero-height bar and
                // "0 kilocalories" both claimed an empty day was a fast.
                let logged = report.filter { $0.calories != nil }
                Chart(logged) { item in
                    BarMark(
                        x: .value("Day", item.day, unit: .day),
                        y: .value("Energy", item.calories ?? 0)
                    )
                    .foregroundStyle(Color(SemanticColorTokens.foundationSunInk))
                    .cornerRadius(5)
                }
                .chartXScale(domain: (report.first?.day ?? Date())...(Calendar.current.date(byAdding: .day, value: 1, to: report.last?.day ?? Date()) ?? Date()))
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                .chartYAxisLabel("kcal")
                .frame(height: 132)
                .padding(14)
                // The clay surface already draws the hairline; the previous
                // explicit stroke doubled it.
                .lifeBoardClaySurface(.raised)
                .accessibilityLabel("Energy per day, past 7 days")
                .accessibilityValue(report.map { item in
                    let day = item.day.formatted(.dateTime.weekday(.wide))
                    return item.calories.map { "\(day): \(Int($0.rounded())) kilocalories" } ?? "\(day): not recorded"
                }.joined(separator: ", "))
                .accessibilityChartDescriptor(CategoryBarChartDescriptor(
                    title: String(localized: "Energy per day"),
                    categoryTitle: "Day",
                    valueTitle: "Energy",
                    unit: "kcal",
                    points: logged.map { .init(label: $0.day.formatted(.dateTime.weekday(.wide)), value: $0.calories ?? 0) }
                ))
            }
        }
    }

}

@MainActor @Observable
final class WellnessHistoryStore {
    private(set) var samples: [BodyMetricSample] = []
    private(set) var workouts: [WorkoutRecord] = []
    private(set) var sleepNotes: [SleepNote] = []
    private(set) var movements: [MovementContextRecord] = []
    private(set) var state: WellnessDataState = .notRequested
    private(set) var conflicts: [WellnessSourceConflict] = []
    private(set) var preferences: WellnessDisplayPreferences
    /// The record just deleted, with its Undo.
    let receipts = UndoReceipts()
    private var hasLoadedOnce = false
    var errorMessage: String?
    let repository: any WellnessRepository
    let preferenceStore: any WellnessPreferenceStore
    init(
        repository: any WellnessRepository,
        preferenceStore: any WellnessPreferenceStore = UserDefaultsWellnessPreferenceStore()
    ) {
        self.repository = repository
        self.preferenceStore = preferenceStore
        preferences = preferenceStore.load()
    }
    func load(kind: BodyMetricKind) async {
        // Only the first load replaces the screen with a spinner. A reload —
        // switching areas, a Health sync, a save — keeps what is on screen
        // until the new values arrive.
        if hasLoadedOnce == false { state = .loading }
        do {
            async let sampleValues = repository.bodyMetricSamples(kind: kind)
            async let workoutValues = repository.workoutRecords()
            async let sleepValues = repository.sleepNotes()
            async let movementValues = repository.movementRecords()
            let values = try await (sampleValues, workoutValues, sleepValues, movementValues)
            samples = values.0
            workouts = values.1
            sleepNotes = values.2
            movements = values.3
            conflicts = WellnessSourceConflictDetector().conflicts(in: samples)
            errorMessage = nil
            state = samples.isEmpty && workouts.isEmpty && sleepNotes.isEmpty && movements.isEmpty
                ? .noSamples
                : .fresh(lastSyncAt: Date())
            hasLoadedOnce = true
        } catch {
            errorMessage = String(localized: "Couldn’t load history")
            state = .failed(message: String(localized: "Try again in a moment."))
        }
    }
    @discardableResult
    func save(_ sample: BodyMetricSample, kind: BodyMetricKind) async -> Bool {
        guard sample.source.permitsManualCorrection else { return false }
        do {
            try await repository.save(sample)
            await load(kind: kind)
            SystemSurfaceRefresher.requestRefreshSoon()
            return true
        } catch {
            errorMessage = String(localized: "Couldn’t save measurement")
            return false
        }
    }
    func delete(_ sample: BodyMetricSample, kind: BodyMetricKind) async {
        do {
            try await repository.delete(kind: .bodyMetric, id: sample.id)
            noteDeleted(.bodyMetric(sample), selectedKind: kind)
            await load(kind: kind)
            SystemSurfaceRefresher.requestRefreshSoon()
        } catch {
            Haptic.fail.play()
            errorMessage = String(localized: "Couldn’t delete measurement")
        }
    }
    @discardableResult
    func save(_ value: WorkoutRecord, kind: BodyMetricKind) async -> Bool {
        guard value.source.permitsManualCorrection else { return false }
        do {
            try await repository.save(value)
            await load(kind: kind)
            SystemSurfaceRefresher.requestRefreshSoon()
            return true
        } catch {
            errorMessage = String(localized: "Couldn’t save workout")
            return false
        }
    }
    @discardableResult
    func save(_ value: SleepNote, kind: BodyMetricKind) async -> Bool {
        guard value.source.permitsManualCorrection else { return false }
        do {
            try await repository.save(value)
            await load(kind: kind)
            SystemSurfaceRefresher.requestRefreshSoon()
            return true
        } catch {
            errorMessage = String(localized: "Couldn’t save sleep note")
            return false
        }
    }
    func save(_ value: MovementContextRecord, kind: BodyMetricKind) async { do { try await repository.save(value); await load(kind: kind); SystemSurfaceRefresher.requestRefreshSoon() } catch { errorMessage = String(localized: "Couldn’t save movement") } }
    func delete(kind recordKind: WellnessRecordKind, id: UUID, selectedKind: BodyMetricKind) async { do { try await repository.delete(kind: recordKind, id: id); await load(kind: selectedKind); SystemSurfaceRefresher.requestRefreshSoon() } catch { errorMessage = String(localized: "Couldn’t delete record") } }

    /// Deletes a manual record at once and offers Undo: a deleted log is
    /// reversible, so nothing asks first (DESIGN.md launch contract 1).
    func delete(_ record: WellnessDeletedRecord, selectedKind: BodyMetricKind) async {
        do {
            try await repository.delete(kind: record.kind, id: record.id)
            noteDeleted(record, selectedKind: selectedKind)
            await load(kind: selectedKind)
            SystemSurfaceRefresher.requestRefreshSoon()
        } catch {
            Haptic.fail.play()
            errorMessage = String(localized: "Couldn’t delete record")
        }
    }

    private func noteDeleted(_ record: WellnessDeletedRecord, selectedKind: BodyMetricKind) {
        Haptic.commit.play()
        receipts.offer(record.receiptMessage) { [self] in await restore(record, selectedKind: selectedKind) }
    }

    /// Re-saves the exact removed record under its original identity.
    private func restore(_ record: WellnessDeletedRecord, selectedKind: BodyMetricKind) async -> Bool {
        do {
            switch record {
            case .bodyMetric(let value): try await repository.save(value)
            case .workout(let value): try await repository.save(value)
            case .sleep(let value): try await repository.save(value)
            case .movement(let value): try await repository.save(value)
            }
        } catch {
            Haptic.fail.play()
            errorMessage = String(localized: "Couldn’t restore record")
            return false
        }
        await load(kind: selectedKind)
        SystemSurfaceRefresher.requestRefreshSoon()
        return true
    }

    func savePreferences(_ value: WellnessDisplayPreferences) {
        var normalized = value
        normalized.updatedAt = Date()
        preferences = normalized
        preferenceStore.save(normalized)
    }

    func prefer(sampleID: UUID, for conflictID: String) {
        var updated = preferences
        updated.preferredSampleIDsByConflict[conflictID] = sampleID
        savePreferences(updated)
    }
}

/// A manual wellness record removed from history, carried whole so Undo can
/// restore it exactly.
enum WellnessDeletedRecord {
    case bodyMetric(BodyMetricSample)
    case workout(WorkoutRecord)
    case sleep(SleepNote)
    case movement(MovementContextRecord)

    var id: UUID {
        switch self {
        case .bodyMetric(let value): value.id
        case .workout(let value): value.id
        case .sleep(let value): value.id
        case .movement(let value): value.id
        }
    }

    var kind: WellnessRecordKind {
        switch self {
        case .bodyMetric: .bodyMetric
        case .workout: .workout
        case .sleep: .sleep
        case .movement: .movement
        }
    }

    var receiptMessage: String {
        switch self {
        case .bodyMetric: String(localized: "Deleted measurement")
        case .workout: String(localized: "Deleted workout")
        case .sleep: String(localized: "Deleted sleep note")
        case .movement: String(localized: "Deleted movement")
        }
    }
}

/// Today's state for whichever wellness area is showing, as the screen's hero.
///
/// This replaces two hand-rolled cards — `summaryCard` and `todayCard` — that
/// had drifted into rendering the most important object on the screen as a
/// `.well`, the *recessed* depth reserved for fields and progress tracks. The
/// screen's answer to "what is my body doing" was the only thing on it carved
/// into the page rather than lifted off it.
///
/// All four areas share this now, so Body, Workouts, Sleep and Movement no
/// longer each describe "today" in a slightly different shape.
struct WellnessView: View {
    @State private var store: WellnessHistoryStore
    @State private var healthStore = HealthCoordinator.shared.connectionStore
    @State private var healthSnapshot: HealthMetricsSnapshot?
    @State private var movementHealthHistory: [HealthMetric: [HealthAggregateValue]] = [:]
    @State private var section: WellnessSection
    @State private var kind: BodyMetricKind = .bodyMass
    @State private var showsCapture = false
    @State private var showsCustomization = false
    @State private var searchText = ""
    @State private var chartRevealProgress: Double = 1
    @State private var hasRevealedChart = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editingBodyMetric: BodyMetricSample?
    @State private var editingWorkout: WorkoutRecord?
    @State private var editingSleep: SleepNote?
    @State private var editingMovement: MovementContextRecord?
    @State private var educationDomain: HealthDomain?
    private let healthMetrics: any HealthMetricsReading
    init(
        repository: any WellnessRepository,
        healthMetrics: any HealthMetricsReading = HealthCoordinator.shared.metricsReader,
        preferenceStore: any WellnessPreferenceStore = UserDefaultsWellnessPreferenceStore(),
        initialFocus: WellnessHomeCardFocus = .bodyMetric(.bodyMass)
    ) {
        _store = State(initialValue: WellnessHistoryStore(
            repository: repository,
            preferenceStore: preferenceStore
        ))
        self.healthMetrics = healthMetrics
        switch initialFocus {
        case .bodyMetric(let metric):
            _section = State(initialValue: .body)
            _kind = State(initialValue: metric)
        case .workouts: _section = State(initialValue: .workouts)
        case .sleep: _section = State(initialValue: .sleep)
        case .movement: _section = State(initialValue: .movement)
        }
    }

    private var todaySamples: [BodyMetricSample] {
        store.samples.filter { Calendar.current.isDateInToday($0.observedAt) }
    }

    private var filteredSamples: [BodyMetricSample] {
        let query = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        guard query.isEmpty == false else { return store.samples }
        return store.samples.filter { sample in
            display(sample).lowercased().contains(query)
                || sample.observedAt.formatted(date: .complete, time: .shortened).lowercased().contains(query)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SceneryTitle(section.title)
                LensPicker(
                    "Wellness area",
                    selection: $section,
                    values: WellnessSection.allCases,
                    identifierPrefix: "wellness.section",
                    title: \.title,
                    identifier: \.rawValue
                )
                focusedContent
            }.padding(20)
        }
        .accessibilityIdentifier("wellness.workspace")
        .background {
            FeatureScenicCanvas(section.artwork)
        }
        .titleShownInContent(section.title)
        .searchable(text: $searchText, prompt: "Search \(section.title.lowercased())")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if section == .body {
                    Button("Customize", systemImage: "slider.horizontal.3") { showsCustomization = true }
                }
                Button(section.addTitle, systemImage: "plus") { beginAdd() }
            }
        }
        .task(id: "\(section.rawValue)-\(kind.rawValue)") {
            await loadHealthMetrics(requestRefresh: true)
            await store.load(kind: kind)
            // The sweep says "data arrived", so it plays once, the first time
            // there is a series to draw — never on an empty chart and never
            // again on every area switch.
            guard hasRevealedChart == false, store.samples.isEmpty == false else { return }
            hasRevealedChart = true
            chartRevealProgress = 0
            withAnimation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion)) { chartRevealProgress = 1 }
        }
        .task {
            let updates = await healthMetrics.updates()
            for await event in updates {
                guard Task.isCancelled == false,
                      event.metrics.contains(where: { [.body, .workouts, .sleep, .activity, .energy].contains($0.domain) }) else {
                    continue
                }
                async let localLoad: Void = store.load(kind: kind)
                async let healthLoad: Void = loadHealthMetrics(
                    now: event.completedAt,
                    requestRefresh: false
                )
                _ = await (localLoad, healthLoad)
            }
        }
        .sheet(isPresented: $showsCapture, onDismiss: clearEditingState) {
            switch section {
            case .body:
                BodyMetricCapture(
                    kind: kind,
                    existing: editingBodyMetric,
                    last: store.samples.first,
                    unit: store.preferences.preferredUnit(for: kind)
                ) { value in
                    guard await store.save(value, kind: kind) else { return false }
                    Task {
                        await HealthCoordinator.shared.jitCoordinator.offerConnectAfterReward(leadDomain: .body, trigger: "wellness_body_metric")
                    }
                    return true
                }
            case .workouts:
                WorkoutCaptureView(existing: editingWorkout) { value in await store.save(value, kind: kind) }
            case .sleep:
                SleepNoteCaptureView(existing: editingSleep) { value in await store.save(value, kind: kind) }
            case .movement:
                MovementCaptureView(existing: editingMovement) { value in Task { await store.save(value, kind: kind) } }
            }
        }
        .sheet(isPresented: $showsCustomization) {
            WellnessCustomizationView(preferences: store.preferences) { updated in
                store.savePreferences(updated)
                if !enabledMetrics.contains(kind), let first = enabledMetrics.first {
                    kind = first
                }
            }
        }
        .sheet(item: $educationDomain) { domain in
            HealthConnectionSheet(context: .init(.health, from: .wellness))
        }
        .alert(store.errorMessage ?? String(localized: "Couldn’t update wellness"), isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} }
    }

    @ViewBuilder
    private var focusedContent: some View {
        if case let .failed(message) = store.state {
            StatusSurface(state: .recoverableError, title: String(localized: "Couldn’t load wellness"), message: message,
                          actionTitle: String(localized: "Try again"), action: { Task { await store.load(kind: kind) } })
        } else if store.state == .loading {
            ProgressView("Loading…")
                .frame(maxWidth: .infinity, minHeight: 160)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                UndoReceiptBar(receipts: store.receipts, identifier: "wellness.delete.receipt")
                healthStatusNotice
                switch section {
                case .body: bodyMetricsSection
                case .workouts: workoutsSection
                case .sleep: sleepSection
                case .movement: movementSection
                }
            }
        }
    }

    @ViewBuilder
    private var healthStatusNotice: some View {
        if V2FeatureFlags.healthIntegrationsV1Enabled,
           let status = healthSnapshot?.statuses[section.healthDomain] {
            switch status.signal {
            case .setupRequired:
                healthStatusCard(
                    title: String(localized: "Apple Health not connected"),
                    detail: String(localized: "Connect to import records from Health."),
                    symbol: "heart.text.clipboard",
                    actionTitle: String(localized: "Connect Health"),
                    action: { educationDomain = section.healthDomain }
                )
            case .writeDenied:
                healthStatusCard(
                    title: String(localized: "Sharing off in Settings"),
                    detail: String(localized: "You can still log here."),
                    symbol: "hand.raised"
                )
            case .unavailable:
                healthStatusCard(
                    title: String(localized: "Apple Health unavailable"),
                    detail: String(localized: "You can still log here."),
                    symbol: "heart.slash"
                )
            case .stale:
                healthStatusCard(
                    title: String(localized: "Health data may be out of date"),
                    detail: String(localized: "Refreshes automatically."),
                    symbol: "arrow.clockwise"
                )
            case .offline, .partial:
                healthStatusCard(
                    title: String(localized: "Some Health data missing"),
                    detail: String(localized: "Refreshes automatically."),
                    symbol: "arrow.clockwise"
                )
            case .protectedDataLocked:
                healthStatusCard(
                    title: String(localized: "Health data is locked"),
                    detail: String(localized: "Unlock to refresh."),
                    symbol: "lock"
                )
            case .loading:
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Refreshing Apple Health…")
                        .font(.subheadline)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .accessibilityElement(children: .combine)
            case .noRecord, .explicitZero, .recorded:
                EmptyView()
            }
        }
    }

    private static func durationLabel(_ interval: TimeInterval) -> String {
        LifeBoardDuration.text(minutes: max(0, Int(interval / 60)))
    }

    private var trailingSevenDayWorkouts: [WorkoutRecord] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? .distantPast
        return store.workouts.filter { $0.startedAt >= cutoff }
    }

    private var trailingSevenDayWorkoutDuration: TimeInterval {
        trailingSevenDayWorkouts.reduce(0) { $0 + $1.duration }
    }

    private var trailingSevenDayWorkoutCount: Int { trailingSevenDayWorkouts.count }

    private var movementSummary: MovementSummaryProjection {
        HealthFirstMovementSummaryResolver.resolve(
            health: healthSnapshot,
            manual: store.movements
        )
    }

    private var movementStepPoints: [HomeSeriesPoint] {
        if movementSummary.source == .appleHealth,
           let values = movementHealthHistory[.steps],
           values.isEmpty == false {
            return values.map { HomeSeriesPoint(date: $0.start, value: $0.value) }
        }
        return store.movements.compactMap { value in
            value.steps.map { HomeSeriesPoint(date: value.startedAt, value: Double($0)) }
        }.sorted { $0.date < $1.date }
    }

    private func movementSummaryDetail(_ summary: MovementSummaryProjection) -> String {
        var parts: [String] = []
        if let distance = summary.distanceMeters { parts.append(String(format: "%.1f km", distance / 1_000)) }
        if let energy = summary.activeEnergyKilocalories { parts.append("\(Int(energy.rounded())) active kcal") }
        parts.append(summary.source == .appleHealth ? String(localized: "Apple Health") : String(localized: "Logged here"))
        return parts.isEmpty ? String(localized: "No data") : parts.joined(separator: " · ")
    }

    private var filteredWorkouts: [WorkoutRecord] {
        filter(store.workouts) { "\($0.activityKind) \($0.note ?? "") \($0.startedAt.formatted())" }
    }

    private var filteredSleepNights: [HealthSleepPresentation.NightSummary] {
        let nights = HealthSleepPresentation.nightlySummaries(notes: store.sleepNotes)
        return filter(nights) { night in
            let notes = night.samples.compactMap(\.note).joined(separator: " ")
            return "\(notes) \(sleepNightSources(night)) \(night.startedAt.formatted())"
        }
    }

    private var filteredMovements: [MovementContextRecord] {
        filter(store.movements) { "\($0.steps ?? 0) \($0.distanceMeters ?? 0) \($0.startedAt.formatted())" }
    }

    private func filter<T>(_ values: [T], text: (T) -> String) -> [T] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard query.isEmpty == false else { return values }
        return values.filter { text($0).lowercased().contains(query) }
    }

    private func movementDetail(_ value: MovementContextRecord) -> String {
        var parts: [String] = []
        if let distance = value.distanceMeters { parts.append(String(format: "%.1f km", distance / 1_000)) }
        if let energy = value.activeEnergyKilocalories { parts.append("\(Int(energy.rounded())) active kcal") }
        parts.append(sourceLabel(value.source))
        return parts.joined(separator: " · ")
    }

    private func sleepNightSources(_ night: HealthSleepPresentation.NightSummary) -> String {
        Set(night.samples.map { sourceLabel($0.source) }).sorted().joined(separator: ", ")
    }

    private func sleepNightNote(_ night: HealthSleepPresentation.NightSummary) -> String? {
        let notes = night.samples.compactMap(\.note).filter { $0.isEmpty == false }
        if notes.isEmpty == false { return notes.joined(separator: " · ") }
        return night.samples.compactMap(\.quality).first.map { "Quality \($0)/5" }
    }

    private func loadHealthMetrics(
        now: Date = Date(),
        requestRefresh: Bool
    ) async {
        if requestRefresh { await healthMetrics.requestAutomaticRefresh() }
        async let snapshot = healthMetrics.currentSnapshot(now: now)
        async let activity = healthMetrics.cachedHistory(
            domain: .activity,
            range: .thirtyDays,
            now: now
        )
        async let energy = healthMetrics.cachedHistory(
            domain: .energy,
            range: .thirtyDays,
            now: now
        )
        let values = await (snapshot, activity, energy)
        healthSnapshot = values.0
        movementHealthHistory = values.1.merging(values.2) { existing, incoming in
            incoming.isEmpty ? existing : incoming
        }
    }

    // Health permissions and recovery already have a dedicated notice.
    // Keep manual logging available even when no integration is available.
    private func emptyState(title: String) -> some View {
        StatusSurface(state: .noRecord, title: title, message: "",
                      actionTitle: section.addTitle, action: beginAdd)
    }

    private var noMatches: some View {
        StatusSurface(state: .empty, title: String(localized: "No results for “\(searchText)”"),
                      message: "", actionTitle: String(localized: "Clear search"),
                      action: { searchText = "" })
    }

    private var searching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func beginAdd() {
        clearEditingState()
        showsCapture = true
    }

    private func clearEditingState() {
        editingBodyMetric = nil
        editingWorkout = nil
        editingSleep = nil
        editingMovement = nil
    }

    private func beginEdit(_ value: BodyMetricSample) { editingBodyMetric = value; showsCapture = true }
    private func beginEdit(_ value: WorkoutRecord) { editingWorkout = value; showsCapture = true }
    private func beginEdit(_ value: SleepNote) { editingSleep = value; showsCapture = true }
    private func beginEdit(_ value: MovementContextRecord) { editingMovement = value; showsCapture = true }
}

extension WellnessView {
    /// Today-first: the day's state and one obvious capture action lead the
    /// screen; history and analysis follow.
    ///
    /// Note the reading, not the presentation, carries the distinction between
    /// "logged today", "last known from an earlier day" and "nothing at all".
    /// The previous version collapsed the last two into one grey subheadline, so
    /// a stale value and an empty record looked the same.
    private var todayCard: some View {
        WellnessHero(
            label: "Today",
            reading: bodyMetricReading,
            // "A number without a source is not evidence." The hero had the
            // sample in hand and passed nil.
            provenance: todaySamples.first.map { sourceLabel($0.source) },
            timeframe: bodyMetricTimeframe,
            actionTitle: todaySamples.isEmpty ? "Log today’s \(kind.title.lowercased())" : "Add another value",
            action: beginAdd
        )
        .accessibilityLabel("Today, \(kind.title)")
    }

    private var bodyMetricReading: MetricReading {
        if let sample = todaySamples.first {
            return .recorded(value: display(sample), unit: nil)
        }
        if let last = store.samples.first {
            return .stale(
                value: display(last),
                unit: nil,
                age: last.observedAt.formatted(date: .abbreviated, time: .omitted)
            )
        }
        return .noRecord
    }

    private var bodyMetricTimeframe: String? {
        guard let sample = todaySamples.first else { return nil }
        return "Logged \(sample.observedAt.formatted(date: .omitted, time: .shortened))"
    }

    private var wellnessChart: some View {
        let values = Array(store.samples.prefix(30).reversed())
        return Chart(values) { sample in
            LineMark(
                x: .value("Date", sample.observedAt),
                y: .value(kind.title, displayValue(sample))
            )
            .foregroundStyle(Color(SemanticColorTokens.foundationSageInk))
            .interpolationMethod(.catmullRom)
            PointMark(
                x: .value("Date", sample.observedAt),
                y: .value(kind.title, displayValue(sample))
            )
            .foregroundStyle(Color(SemanticColorTokens.foundationSageInk))
            .symbolSize(28)
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).day()) } }
        .frame(height: 148)
        // Sweeps when valid data first appears and again when the range
        // changes — which here means switching metric. Empty and denied states
        // never reach this branch, so a sweep can never imply data that is not
        // there.
        .lifeboardChartRevealSweep(progress: chartRevealProgress)
        .padding(16)
        // `ClaySurfaceModifier` already strokes the hairline. The explicit
        // overlay that used to sit here drew a second one on the same boundary
        // at double weight — the identical bug was fixed for the nutrition
        // chart and missed on this one.
        .lifeBoardClaySurface(.raised)
        .accessibilityLabel("\(kind.title) trend chart")
        .accessibilityValue(store.samples.isEmpty ? "No data" : "\(store.samples.count) entries. Latest \(display(store.samples[0])).")
    }

    @ViewBuilder
    private var sourceConflictsSection: some View {
        if !store.conflicts.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader("Duplicate readings")
                Text("Two sources logged this. Pick one to show.")
                    .font(.caption)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                ForEach(store.conflicts) { conflict in
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(conflict.samples) { sample in
                            let isPreferred = conflict.preferredSample(using: store.preferences)?.id == sample.id
                            Button {
                                store.prefer(sampleID: sample.id, for: conflict.id)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(display(sample))
                                            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                                        Text("\(sourceLabel(sample.source)) · \(sample.observedAt.formatted(date: .abbreviated, time: .shortened))")
                                            .font(.caption)
                                            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                                    }
                                    Spacer()
                                    Image(systemName: isPreferred ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(isPreferred
                                            ? Color(SemanticColorTokens.foundationSageAccent)
                                            : Color(SemanticColorTokens.inkTertiary))
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(display(sample)), \(sourceLabel(sample.source))")
                            .accessibilityValue(isPreferred ? String(localized: "Shown") : String(localized: "Not shown"))
                        }
                    }
                    .padding(.vertical, 8)
                    .overlay(alignment: .bottom) { Divider() }
                }
            }
        }
    }

    private var enabledMetrics: [BodyMetricKind] {
        store.preferences.enabledMetrics.isEmpty ? BodyMetricKind.allCases : store.preferences.enabledMetrics
    }

    private func displayValue(_ sample: BodyMetricSample) -> Double {
        (try? sample.value(in: store.preferences.preferredUnit(for: sample.kind))) ?? sample.normalizedValue
    }

    private func display(_ sample: BodyMetricSample) -> String {
        let value = displayValue(sample)
        let unit = store.preferences.preferredUnit(for: sample.kind)
        return "\(value.formatted(.number.precision(.fractionLength(0...1)))) \(unit.symbol)"
    }

    private func sourceLabel(_ source: WellnessCaptureSource) -> String {
        switch source {
        case .manual: "Manual"
        case .healthKit: "Health"
        case .watch: "Watch"
        case .imported: "Imported"
        }
    }
}

/// Persist only timer transitions. The protected file contains no workout
/// notes and never syncs between devices or workspaces.
@MainActor
struct TrackWorkoutDraftFile {
    let url: URL

    init(scope: String) throws {
        let files = FileManager.default
        guard let id = UUID(uuidString: scope) else { throw CocoaError(.fileNoSuchFile) }
        var directory = try files.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ).appendingPathComponent("WorkoutDrafts", isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        url = directory.appendingPathComponent("\(id.uuidString)-v1.json")
    }

    func read() throws -> TrackWorkoutRecording? {
        do { return try JSONDecoder().decode(TrackWorkoutRecording.self, from: Data(contentsOf: url)) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }

    func replace(_ expected: TrackWorkoutRecording?, with next: TrackWorkoutRecording?) throws {
        guard try read() == expected else { throw CocoaError(.fileWriteFileExists) }
        if let next {
            try JSONEncoder().encode(next).write(to: url, options: [.atomic, .completeFileProtection])
        } else if expected != nil {
            try FileManager.default.removeItem(at: url)
        }
    }
}

private struct TrackWorkoutRecorder: View {
    let saved: [WorkoutRecord]
    let onSave: (WorkoutRecord) async -> Bool
    @Environment(\.trackSignals) private var signals
    @State private var walk: TrackWorkoutRecording?
    @State private var isSaving = false
    @State private var confirmDiscard = false
    @State private var failure: String?
    @State private var ready = false

    private var scope: String? { signals?.locked == false ? signals?.scope : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let walk, let end = walk.endedAt {
                Text("Review walk").font(.headline)
                LabeledContent("Started", value: walk.startedAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Ended", value: end.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Active", value: clock(walk.active(at: end)))
                LabeledContent("Paused", value: clock(walk.pausedSeconds))
                HStack {
                    Button("Discard", role: .destructive) { confirmDiscard = true }
                    Spacer()
                    Button("Save workout") { save(walk) }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("wellness.walk.save")
                }
            } else if let walk {
                HStack {
                    Label(walk.pausedAt == nil ? "Walking" : "Paused", systemImage: "figure.walk")
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(clock(walk.active(at: context.date))).monospacedDigit().font(.title2.bold())
                            .accessibilityIdentifier("wellness.walk.elapsed")
                    }
                }
                HStack {
                    Button(walk.pausedAt == nil ? "Pause" : "Resume") {
                        var tracked = walk
                        if walk.pausedAt == nil { tracked.pause(at: .now) }
                        else { tracked.resume(at: .now) }
                        replace(with: tracked)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("wellness.walk.toggle")
                    Spacer()
                    Button("End walk") {
                        var tracked = walk
                        tracked.end(at: .now)
                        replace(with: tracked)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("wellness.walk.end")
                }
            } else if ready {
                Button { replace(with: .init(startedAt: .now)) } label: {
                    Label("Start walk", systemImage: "figure.walk")
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("wellness.walk.start")
            }
            if let failure {
                Text(failure).font(.footnote)
                if !ready { Button("Retry", action: restore) }
            }
        }
        .disabled(isSaving)
        .privacySensitive()
        .confirmationDialog("Discard this walk?", isPresented: $confirmDiscard) {
            Button("Discard walk", role: .destructive) { replace(with: nil) }
            Button("Cancel", role: .cancel) {}
        }
        .onChange(of: scope, initial: true) { _, _ in restore() }
        .onChange(of: saved.map(\.id)) { _, _ in if !isSaving { restore() } }
    }

    private func clock(_ interval: TimeInterval) -> String {
        let seconds = Int(max(0, interval.rounded(.down)))
        return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }

    private func restore() {
        ready = false
        failure = nil
        walk = nil
        guard let scope else { return }
        do {
            let file = try TrackWorkoutDraftFile(scope: scope)
            if let previous = try file.read() {
                if saved.contains(where: { $0.id == previous.id }) { try file.replace(previous, with: nil) }
                else { walk = previous }
            }
            ready = true
        } catch { failure = String(localized: "Couldn’t open the walk timer.") }
    }

    private func replace(with next: TrackWorkoutRecording?) {
        guard let scope, ready else { return }
        do {
            try TrackWorkoutDraftFile(scope: scope).replace(walk, with: next)
            walk = next
            failure = nil
        } catch {
            restore()
            failure = String(localized: "Walk changed. Check the timer and try again.")
        }
    }

    private func save(_ reviewed: TrackWorkoutRecording) {
        guard !isSaving, let scope, let value = try? reviewed.reviewedWalk() else { return }
        guard let file = try? TrackWorkoutDraftFile(scope: scope), (try? file.read()) == reviewed else {
            restore()
            return
        }
        isSaving = true
        Task {
            defer { isSaving = false }
            let alreadySaved = saved.contains { $0.id == value.id }
            if !alreadySaved {
                guard await onSave(value) else {
                    failure = String(localized: "Couldn’t save. Try again.")
                    return
                }
            }
            try? file.replace(reviewed, with: nil)
            if scope == self.scope { restore() }
        }
    }
}

private struct WorkoutCaptureView: View {
    let existing: WorkoutRecord?
    let onSave: (WorkoutRecord) async -> Bool
    @State private var draftID = UUID()
    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss
    @State private var activity: String
    @State private var startedAt: Date
    @State private var endedAt: Date
    @State private var distanceKilometers: Double
    @State private var energyKilocalories: Double
    @State private var note: String
    @State private var errorMessage: String?

    init(existing: WorkoutRecord?, onSave: @escaping (WorkoutRecord) async -> Bool) {
        self.existing = existing
        self.onSave = onSave
        let now = Date()
        _activity = State(initialValue: existing?.activityKind ?? "")
        _startedAt = State(initialValue: existing?.startedAt ?? now.addingTimeInterval(-3_600))
        _endedAt = State(initialValue: existing?.endedAt ?? now)
        _distanceKilometers = State(initialValue: (existing?.distanceMeters ?? 0) / 1_000)
        _energyKilocalories = State(initialValue: existing?.energyKilocalories ?? 0)
        _note = State(initialValue: existing?.note ?? "")
    }

    var body: some View {
        ComposerScaffold(
            title: existing == nil ? String(localized: "Add workout") : String(localized: "Edit workout"),
            confirmTitle: String(localized: "Save"),
            isConfirmEnabled: activity.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false && endedAt > startedAt && !isSaving && existing?.source.permitsManualCorrection != false,
            identifier: "wellness.workout.capture",
            onConfirm: save
        ) {
            ComposerSection("Workout") {
                ComposerField("Activity", prompt: "Walk, run, strength…", text: $activity, identifier: "wellness.workout.activity")
                DateCapsuleRow("Started", selection: $startedAt, identifier: "wellness.workout.started")
                    .disabled(existing?.recordedPause != nil)
                DateCapsuleRow("Ended", selection: $endedAt, minimum: startedAt, identifier: "wellness.workout.ended")
                    .disabled(existing?.recordedPause != nil)
                ComposerNumberField("Distance", value: $distanceKilometers, unit: "km", identifier: "wellness.workout.distance")
                ComposerNumberField("Active energy", value: $energyKilocalories, unit: "kcal", identifier: "wellness.workout.energy")
                ComposerField("Note", prompt: "Optional", text: $note, shape: .prose(lineLimit: 2...5), identifier: "wellness.workout.note")
            }
            CaptureErrorSection(message: errorMessage)
        }
        .disabled(isSaving)
        .interactiveDismissDisabled(isSaving)
    }

    private func save() {
        guard !isSaving, endedAt > startedAt, existing?.source.permitsManualCorrection != false else { return }
        do {
            let value = try WorkoutRecord(
                id: existing?.id ?? draftID,
                activityKind: activity,
                startedAt: startedAt,
                endedAt: endedAt,
                energyKilocalories: energyKilocalories > 0 ? energyKilocalories : nil,
                distanceMeters: distanceKilometers > 0 ? distanceKilometers * 1_000 : nil,
                source: .manual,
                sourceIdentifier: existing?.sourceIdentifier,
                note: note,
                createdAt: existing?.createdAt ?? Date(),
                updatedAt: Date()
            )
            isSaving = true
            Task {
                if await onSave(value) { dismiss() }
                else { errorMessage = String(localized: "Couldn’t save. Try again.") }
                isSaving = false
            }
        } catch { errorMessage = error.localizedDescription }
    }
}

private struct SleepNoteCaptureView: View {
    let existing: SleepNote?
    let onSave: (SleepNote) async -> Bool
    @State private var capturedZone: TimeZone
    @State private var draftID = UUID()
    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss
    @State private var startedAt: Date
    @State private var endedAt: Date
    @State private var quality: Int
    @State private var note: String
    @State private var errorMessage: String?

    init(existing: SleepNote?, onSave: @escaping (SleepNote) async -> Bool) {
        self.existing = existing
        self.onSave = onSave
        let now = Date()
        _startedAt = State(initialValue: existing?.startedAt ?? now.addingTimeInterval(-8 * 3_600))
        _endedAt = State(initialValue: existing?.endedAt ?? now)
        _capturedZone = State(initialValue: existing.flatMap {
            TimeZone(identifier: $0.capturedTimeZoneIdentifier)
        } ?? .current)
        _quality = State(initialValue: existing?.quality ?? 0)
        _note = State(initialValue: existing?.note ?? "")
    }

    var body: some View {
        ComposerScaffold(
            title: existing == nil ? String(localized: "Add sleep note") : String(localized: "Edit sleep note"),
            confirmTitle: String(localized: "Save"),
            isConfirmEnabled: endedAt > startedAt && !isSaving && existing?.source.permitsManualCorrection != false,
            identifier: "wellness.sleep.capture",
            onConfirm: save
        ) {
            SleepNoteSection(startedAt: $startedAt, endedAt: $endedAt, quality: $quality, note: $note)
                .environment(\.timeZone, capturedZone)
            CaptureErrorSection(message: errorMessage)
        }
        .disabled(isSaving)
        .interactiveDismissDisabled(isSaving)
    }

    private func save() {
        guard !isSaving, endedAt > startedAt, existing?.source.permitsManualCorrection != false else { return }
        do {
            let value = try SleepNote(
                id: existing?.id ?? draftID,
                startedAt: startedAt,
                endedAt: endedAt,
                quality: quality == 0 ? nil : quality,
                note: note,
                source: .manual,
                capturedTimeZone: capturedZone,
                createdAt: existing?.createdAt ?? Date(),
                updatedAt: Date()
            )
            isSaving = true
            Task {
                if await onSave(value) { dismiss() }
                else { errorMessage = String(localized: "Couldn’t save. Try again.") }
                isSaving = false
            }
        } catch { errorMessage = error.localizedDescription }
    }
}

private struct SleepNoteSection: View {
    @Environment(\.timeZone) private var timeZone
    @Binding var startedAt: Date
    @Binding var endedAt: Date
    @Binding var quality: Int
    @Binding var note: String

    var body: some View {
        ComposerSection("Sleep") {
            if timeZone.identifier != TimeZone.current.identifier {
                Text(timeZone.identifier).font(.caption).foregroundStyle(.secondary)
                DatePicker("Sleep time", selection: $startedAt)
                    .accessibilityIdentifier("wellness.sleep.started")
                DatePicker("Wake time", selection: $endedAt, in: startedAt...)
                    .accessibilityIdentifier("wellness.sleep.ended")
            } else {
                DateCapsuleRow("Sleep time", selection: $startedAt, identifier: "wellness.sleep.started")
                DateCapsuleRow("Wake time", selection: $endedAt, minimum: startedAt, identifier: "wellness.sleep.ended")
            }
            if endedAt > startedAt {
                let style = Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: timeZone)
                Text(startedAt.formatted(style) + " – " + endedAt.formatted(style))
                    .font(.caption).foregroundStyle(.secondary)
                LabeledContent("Duration", value: LifeBoardDuration.text(seconds: endedAt.timeIntervalSince(startedAt)))
                    .accessibilityIdentifier("wellness.sleep.duration")
            } else {
                Text("Wake time must follow sleep time.").foregroundStyle(.secondary)
            }
            OptionRail(
                "Quality",
                selection: $quality,
                values: Array(0...5),
                identifierPrefix: "wellness.sleep.quality",
                title: { $0 == 0 ? "Not rated" : "\($0)" }
            )
            ComposerField("Note", prompt: "Optional", text: $note, shape: .prose(lineLimit: 2...6), identifier: "wellness.sleep.note")
        }
    }
}

private struct MovementIntervalSection: View {
    @Binding var startedAt: Date
    @Binding var endedAt: Date

    var body: some View {
        ComposerSection("Time") {
            DateCapsuleRow("Started", selection: $startedAt, identifier: "wellness.movement.started")
            DateCapsuleRow("Ended", selection: $endedAt, minimum: startedAt, identifier: "wellness.movement.ended")
        }
    }
}

private struct MovementMeasurementsSection: View {
    @Binding var steps: Double
    @Binding var distanceKilometers: Double
    @Binding var energyKilocalories: Double

    var body: some View {
        ComposerSection("Measurements", footer: String(localized: "Enter at least one value.")) {
            ComposerNumberField("Steps", value: $steps, format: .number.precision(.fractionLength(0)), unit: "steps", identifier: "wellness.movement.steps")
            ComposerNumberField("Distance", value: $distanceKilometers, unit: "km", identifier: "wellness.movement.distance")
            ComposerNumberField("Active energy", value: $energyKilocalories, unit: "kcal", identifier: "wellness.movement.energy")
        }
    }
}

private struct MovementCaptureView: View {
    let existing: MovementContextRecord?
    let onSave: (MovementContextRecord) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var startedAt: Date
    @State private var endedAt: Date
    @State private var steps: Double
    @State private var distanceKilometers: Double
    @State private var energyKilocalories: Double
    @State private var errorMessage: String?

    init(existing: MovementContextRecord?, onSave: @escaping (MovementContextRecord) -> Void) {
        self.existing = existing
        self.onSave = onSave
        let now = Date()
        _startedAt = State(initialValue: existing?.startedAt ?? Calendar.current.startOfDay(for: now))
        _endedAt = State(initialValue: existing?.endedAt ?? now)
        _steps = State(initialValue: Double(existing?.steps ?? 0))
        _distanceKilometers = State(initialValue: (existing?.distanceMeters ?? 0) / 1_000)
        _energyKilocalories = State(initialValue: existing?.activeEnergyKilocalories ?? 0)
    }

    private var hasMeasurement: Bool { steps > 0 || distanceKilometers > 0 || energyKilocalories > 0 }

    var body: some View {
        ComposerScaffold(
            title: existing == nil ? String(localized: "Add movement") : String(localized: "Edit movement"),
            confirmTitle: String(localized: "Save"),
            isConfirmEnabled: hasMeasurement && endedAt >= startedAt,
            identifier: "wellness.movement.capture",
            onConfirm: save
        ) {
            MovementIntervalSection(startedAt: $startedAt, endedAt: $endedAt)
            MovementMeasurementsSection(
                steps: $steps,
                distanceKilometers: $distanceKilometers,
                energyKilocalories: $energyKilocalories
            )
            CaptureErrorSection(message: errorMessage)
        }
    }

    private func save() {
        do {
            let value = try MovementContextRecord(
                id: existing?.id ?? UUID(),
                startedAt: startedAt,
                endedAt: endedAt,
                steps: steps > 0 ? Int(steps.rounded()) : nil,
                distanceMeters: distanceKilometers > 0 ? distanceKilometers * 1_000 : nil,
                activeEnergyKilocalories: energyKilocalories > 0 ? energyKilocalories : nil,
                source: .manual,
                createdAt: existing?.createdAt ?? Date(),
                updatedAt: Date()
            )
            onSave(value)
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}

private struct CaptureErrorSection: View {
    let message: String?

    var body: some View {
        if let message {
            ComposerSection {
                Label(message, systemImage: "exclamationmark.circle")
                    .foregroundStyle(Color(SemanticColorTokens.foundationDanger))
            }
        }
    }
}

private extension Comparable { func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) } }


// MARK: - Wellness areas

/// The four recorded areas, lifted out of `WellnessView`'s declaration.
///
/// Same file, so these still reach the view's `private` state. The move is for
/// the `-Onone` stack budget the file-size ratchet tracks as `largest`: Debug
/// inlines computed `some View` properties into their caller's frame, so it is
/// the size of the *type* that overflows the main stack, not the size of the
/// file.
extension WellnessView {
    private var bodyMetricsSection: some View {
        let samples = filteredSamples
        return VStack(alignment: .leading, spacing: 18) {
            // Wraps: a scrolling row cut "Resting heart rate" mid-word.
            OptionRail(
                "Body metric",
                selection: $kind,
                values: enabledMetrics,
                identifierPrefix: "wellness.metric",
                title: \.title,
                showsLabel: false
            )
            todayCard
            if !store.samples.isEmpty { wellnessChart }
            sourceConflictsSection
            if !samples.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader("History")
                    ForEach(samples) { sample in
                        WellnessHistoryRow(
                            timestamp: sample.observedAt,
                            value: display(sample),
                            provenance: sourceLabel(sample.source),
                            isImported: sample.source.permitsManualCorrection == false,
                            note: sample.note,
                            edit: sample.source.permitsManualCorrection ? { beginEdit(sample) } : nil,
                            delete: sample.source.permitsManualCorrection ? { Task { await store.delete(sample, kind: kind) } } : nil
                        )
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("\(kind.title) history table")
            } else if searching {
                noMatches
            }
        }
    }

    private var workoutsSection: some View {
        let workouts = filteredWorkouts
        return VStack(alignment: .leading, spacing: 16) {
            TrackWorkoutRecorder(saved: store.workouts) { await store.save($0, kind: kind) }
            if let latest = workouts.first {
                WellnessHero(
                    label: latest.activityKind,
                    reading: .recorded(value: Self.durationLabel(latest.duration), unit: nil),
                    provenance: sourceLabel(latest.source),
                    timeframe: latest.startedAt.formatted(date: .abbreviated, time: .shortened),
                    actionTitle: section.addTitle,
                    action: beginAdd
                )
            } else if searching {
                noMatches
            } else {
                emptyState(title: String(localized: "No workouts yet"))
            }
            if store.workouts.isEmpty == false {
                // The trailing-week rollup is two facts, so it reads as two
                // metrics rather than as one sentence a person has to parse.
                HStack(spacing: 8) {
                    MetricHeroWell(MetricHero(
                        label: "Last 7 days",
                        reading: trailingSevenDayWorkoutDuration == 0
                            ? .explicitZero(unit: nil)
                            : .recorded(value: Self.durationLabel(trailingSevenDayWorkoutDuration), unit: nil),
                        accessibilityID: "wellness.workouts.week.duration"
                    ))
                    MetricHeroWell(MetricHero(
                        label: "Sessions",
                        reading: trailingSevenDayWorkoutCount == 0
                            ? .explicitZero(unit: nil)
                            : .recorded(value: trailingSevenDayWorkoutCount.formatted(), unit: nil),
                        accessibilityID: "wellness.workouts.week.count"
                    ))
                }
            }
            if store.workouts.count > 1 {
                TrendChart(
                    points: store.workouts
                        .prefix(30)
                        .map { HomeSeriesPoint(date: $0.startedAt, value: max(0, $0.duration / 60)) }
                        .sorted { $0.date < $1.date },
                    tint: Color(SemanticColorTokens.foundationApricotInk),
                    unit: "minutes"
                )
                .frame(height: 120)
            }
            if !workouts.isEmpty { SectionHeader("History") }
            ForEach(workouts) { workout in
                WellnessHistoryRow(
                    timestamp: workout.startedAt,
                    value: "\(workout.activityKind) · \(Self.durationLabel(workout.duration))",
                    provenance: sourceLabel(workout.source),
                    isImported: workout.source.permitsManualCorrection == false,
                    note: workout.note,
                    edit: workout.source.permitsManualCorrection ? { beginEdit(workout) } : nil,
                    delete: workout.source.permitsManualCorrection ? { Task { await store.delete(.workout(workout), selectedKind: kind) } } : nil
                )
            }
        }
    }

    private var sleepSection: some View {
        let nights = filteredSleepNights
        return VStack(alignment: .leading, spacing: 16) {
            if !searching, !nights.isEmpty {
                SleepLastNightCard(
                    night: SleepNights.lastNight(in: store.sleepNotes),
                    addTitle: section.addTitle, onAdd: beginAdd,
                    onRate: { note in Haptic.pick.play(); Task { await store.save(note, kind: kind) } }
                )
            } else if nights.isEmpty, searching {
                noMatches
            } else if nights.isEmpty {
                emptyState(title: String(localized: "No sleep logged yet"))
            }
            if nights.isEmpty == false {
                let recent = Array(nights.prefix(7))
                let average = recent.reduce(0) { $0 + $1.totalDuration } / Double(recent.count)
                let rated = recent.flatMap(\.samples).compactMap(\.quality)
                HStack(spacing: 8) {
                    MetricHeroWell(MetricHero(
                        label: "Recent average",
                        reading: .recorded(value: Self.durationLabel(average), unit: nil),
                        timeframe: recent.count == 1 ? String(localized: "1 night") : String(localized: "Last \(recent.count) nights"),
                        accessibilityID: "wellness.sleep.average"
                    ))
                    // Quality is genuinely absent on most nights. Reporting the
                    // count of *rated* nights keeps that visible instead of
                    // averaging over nights that were never rated at all.
                    MetricHeroWell(MetricHero(
                        label: "Quality rated",
                        reading: rated.isEmpty
                            ? .noRecord
                            : .recorded(value: rated.count.formatted(), unit: rated.count == 1 ? "night" : "nights"),
                        accessibilityID: "wellness.sleep.quality"
                    ))
                }
            }
            if nights.count > 1 {
                TrendChart(
                    points: nights
                        .prefix(30)
                        .map { HomeSeriesPoint(date: $0.night, value: max(0, $0.totalDuration / 3_600)) }
                        .sorted { $0.date < $1.date },
                    tint: Color(SemanticColorTokens.foundationSageInk),
                    unit: "hours"
                )
                .frame(height: 120)
            }
            if !nights.isEmpty { SectionHeader("History") }
            ForEach(nights) { night in
                let editable = night.samples.count == 1
                    ? night.samples.first(where: { $0.source.permitsManualCorrection })
                    : nil
                WellnessHistoryRow(
                    timestamp: night.startedAt,
                    value: Self.durationLabel(night.totalDuration),
                    provenance: sleepNightSources(night),
                    isImported: editable == nil,
                    note: sleepNightNote(night),
                    edit: editable.map { value in { beginEdit(value) } },
                    delete: editable.map { value in
                        { Task { await store.delete(.sleep(value), selectedKind: kind) } }
                    }
                )
            }
        }
    }

    private var movementSection: some View {
        let summary = movementSummary
        let stepPoints = movementStepPoints
        let movements = filteredMovements
        return VStack(alignment: .leading, spacing: 16) {
            if summary.steps != nil || summary.distanceMeters != nil || summary.activeEnergyKilocalories != nil {
                WellnessHero(
                    label: "Today",
                    reading: movementReading(summary),
                    provenance: movementSummaryDetail(summary),
                    timeframe: nil,
                    actionTitle: section.addTitle,
                    action: beginAdd
                )
            } else if !searching {
                emptyState(title: String(localized: "No movement yet"))
            }
            if stepPoints.count > 1 {
                TrendChart(points: stepPoints, tint: Color(SemanticColorTokens.foundationSageInk), unit: "steps")
                    .frame(height: 120)
            }
            if !movements.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader("Logged here")
                    Text("Not added to Apple Health totals.")
                        .font(.caption)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    ForEach(movements) { movement in
                        WellnessHistoryRow(
                            timestamp: movement.startedAt,
                            value: movement.steps.map { "\($0.formatted()) steps" } ?? "Movement",
                            provenance: sourceLabel(movement.source),
                            isImported: movement.source.permitsManualCorrection == false,
                            note: movementDetail(movement),
                            edit: movement.source.permitsManualCorrection ? { beginEdit(movement) } : nil,
                            delete: movement.source.permitsManualCorrection ? { Task { await store.delete(.movement(movement), selectedKind: kind) } } : nil
                        )
                    }
                }
            } else if searching {
                noMatches
            }
        }
    }

    /// Steps lead, distance is the fallback, and "recorded" is the last resort.
    ///
    /// Kept as an explicit ladder rather than a `??` chain so the unit travels
    /// with the value it belongs to — the previous version formatted the value
    /// and dropped the unit into the same string, which is what made the numeral
    /// impossible to set at metric scale.
    private func movementReading(_ summary: MovementSummaryProjection) -> MetricReading {
        if let steps = summary.steps {
            return steps == 0
                ? .explicitZero(unit: "steps")
                : .recorded(value: steps.formatted(), unit: "steps")
        }
        if let distance = summary.distanceMeters {
            return .recorded(value: String(format: "%.1f", distance / 1_000), unit: "km")
        }
        return .recorded(value: "Recorded", unit: nil)
    }

}

@MainActor
private func healthStatusCard(
    title: String,
    detail: String,
    symbol: String,
    actionTitle: String? = nil,
    action: (() -> Void)? = nil
) -> some View {
    VStack(alignment: .leading, spacing: 8) {
        Label(title, systemImage: symbol).font(.subheadline.weight(.semibold))
        Text(detail)
            .font(.caption)
            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
        if let actionTitle, let action {
            Button(actionTitle, action: action)
                .tint(Color(SemanticColorTokens.foundationSunInk))
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
        }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    .lifeBoardClaySurface(.resting)
    .accessibilityElement(children: .contain)
}

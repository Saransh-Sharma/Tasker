//
//  HabitDetailScreen.swift
//  LifeBoard
//
//  Sunrise Glass habit detail screen with progressive disclosure.
//

import LifeBoardDomain
import SwiftUI

struct HabitDetailScreen: View {
    @StateObject var viewModel: HabitDetailViewModel
    private let onMutation: @MainActor @Sendable () -> Void

    @Environment(\.habitDetailShowsCloseButton) private var showsCloseButton
    @Environment(\.habitTimeOff) private var timeOffStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.lifeboardTokens) private var tokens
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lifeboardLayoutClass) private var layoutClass
    @State private var timeOff: HabitTimeOffModel
    @State private var showDetailReveal = false
    @State private var pagePosition = ScrollPosition()
    @State private var showsMoreFields = false
    @State private var isInitialReadOnlyHydrationComplete = false
    @State private var isInitialEditorSupportHydrationComplete = false
    @State private var archiveReceipt: SnackbarData?

    private var spacing: SemanticSpacingTokens { tokens.spacing }
    private var isInitialDraftHydrationComplete: Bool {
        isInitialReadOnlyHydrationComplete && isInitialEditorSupportHydrationComplete
    }
    private var isErrorAlertPresented: Binding<Bool> {
        Binding(
            get: { viewModel.errorMessage != nil },
            set: { isPresented in
                if isPresented == false { viewModel.clearError() }
            }
        )
    }

    init(viewModel: HabitDetailViewModel, onMutation: @escaping @MainActor @Sendable () -> Void) {
        _viewModel = StateObject(wrappedValue: viewModel)
        _timeOff = State(initialValue: HabitTimeOffModel(scope: .habit(viewModel.row.habitID)))
        self.onMutation = onMutation
    }

    var body: some View {
        page
            .task {
                isInitialReadOnlyHydrationComplete = false
                isInitialEditorSupportHydrationComplete = false
                viewModel.loadIfNeeded {
                    isInitialReadOnlyHydrationComplete = true
                }
                viewModel.prepareAlwaysEditableSupport {
                    isInitialEditorSupportHydrationComplete = true
                }
            }
            .task { await timeOff.load(from: timeOffStore) }
            .onAppear {
                PerformanceTrace.event("SunriseHabitDetailScreenPresented")
            }
            .onDisappear {
                viewModel.flushPendingAutosave()
            }
            .onChange(of: timeOff.status.policy) { _, policy in viewModel.timeOff = policy }
            .onChange(of: timeOff.changeCount) { _, _ in
                viewModel.refresh()
                notifyMutation()
            }
            .onChange(of: viewModel.draft) { old, new in
                if new.kind != old.kind || new.lifeAreaID != old.lifeAreaID { viewModel.normalizeDraftSelection() }
                if let debounced = new.autosaveDebounce(since: old) { scheduleAutosaveIfHydrated(debounced: debounced) }
            }
            .modifier(HabitPageReceipts(
                log: $viewModel.logReceipt, timeOff: timeOff, archive: $archiveReceipt,
                clearsShell: showsCloseButton == false
            ) { receipt in
                let undone = await viewModel.undo(receipt)
                if undone { notifyMutation() }
                return undone
            })
            .alert(
                "Couldn’t update habit",
                isPresented: isErrorAlertPresented
            ) {
                Button("OK", role: .cancel) { viewModel.clearError() }
            } message: {
                Text(viewModel.errorMessage ?? String(localized: "Try again."))
            }
    }

    private var page: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: spacing.s16) {
                if showsCloseButton { headerChrome }
                content
            }
            .lifeboardReadableContent(maxWidth: layoutClass.isPad ? 760 : .infinity, alignment: .center)
            .padding(.horizontal, spacing.s16)
            .padding(.top, spacing.s12)
            .padding(.bottom, spacing.s32)
        }
        .scrollPosition($pagePosition)
        .onChange(of: showDetailReveal) { _, expanded in
            guard expanded else { return }
            // Bring the editor into view even when Details was near the dock.
            withAnimation(MotionProfile.localState.animation(reduceMotion: reduceMotion)) {
                pagePosition.scrollTo(id: HabitDetailAccessibilityID.detailsDisclosure, anchor: .top)
            }
        }
        .background(sunriseBackground)
        .toolbar {
            // Pushed, the bar already has Back and the title.
            if showsCloseButton == false {
                ToolbarItem(placement: .topBarTrailing) { saveStatus }
                    .sharedBackgroundVisibility(.hidden)
            }
        }
        .accessibilityIdentifier(HabitDetailAccessibilityID.view)
    }

    private func scheduleAutosaveIfHydrated(debounced: Bool) {
        guard isInitialDraftHydrationComplete else { return }
        viewModel.scheduleAutosave(debounced: debounced)
    }

    /// The habit's name is the hero's, where it is edited.
    private var headerChrome: some View {
        HStack(spacing: spacing.s12) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.lifeboard(.headline))
                    .foregroundStyle(Color.lifeboard.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(Color.lifeboard.surfaceSecondary.opacity(0.72), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            Text("Habit")
                .font(.lifeboard(.headline))
                .foregroundStyle(Color.lifeboard.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: spacing.s8)
            saveStatus
        }
    }

    private var saveStatus: some View {
        HabitSaveStatus(isLoading: viewModel.isPreparingEditorData, state: viewModel.autosaveState)
    }

    /// Streak and the last 7 days, this month, the calendar, weekdays, best and
    /// total, the year; then what can be changed.
    private var content: some View {
        VStack(alignment: .leading, spacing: spacing.s16) {
            heroCard
            autosaveFailureBanner
            numbers
            detailReveal
                .id(HabitDetailAccessibilityID.detailsDisclosure)
            HabitDetailStatusSection(
                viewModel: viewModel, timeOff: timeOff, onToggled: notifyMutation,
                onArchived: showArchived, onRestored: showRestored, onSlip: logSlip
            )
        }
    }

    @ViewBuilder
    private var autosaveFailureBanner: some View {
        if case .failed(let message) = viewModel.autosaveState {
            AdaptiveStack(spacing: spacing.s12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(DetailTonePalette.dangerText)
                    .accessibilityHidden(true)
                Text(message)
                    .font(.lifeboard(.callout))
                    .foregroundStyle(Color.lifeboard.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Try again") { viewModel.retryAutosave() }
                    .buttonStyle(.lifeBoardChip)
                    .disabled(viewModel.isSaving)
            }
            .padding(spacing.s12)
            .background(DetailTonePalette.dangerText.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(HabitDetailAccessibilityID.autosaveFailure)
        }
    }
}

// MARK: - Hero

extension HabitDetailScreen {
    private var heroCard: some View {
        VStack(alignment: .leading, spacing: spacing.s12) {
            AdaptiveStack(alignment: .top, spacing: spacing.s12) {
                heroRing
                VStack(alignment: .leading, spacing: spacing.s4) {
                    titleField
                    if let today = todayCell {
                        Text(todayStatus(today.cell))
                            .lifeboardFont(.sectionTitle)
                            .monospacedDigit()
                            .foregroundStyle(Color.lifeboard.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .contentTransition(.numericText())
                            .accessibilityIdentifier("habitDetail.today")
                    }
                    statePill
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HabitStreakButton(row: viewModel.row, history: viewModel.historyMarks) { viewModel.streakReading = $0 }
            HabitLastSevenDays(cells: lastSevenDays, tint: accentColor)

            VStack(alignment: .leading, spacing: spacing.s4) {
                Text(metaLine)
                    .accessibilityIdentifier(HabitDetailAccessibilityID.contextPrimary)
                Text(scheduleLine)
                    .accessibilityIdentifier(HabitDetailAccessibilityID.contextSecondary)
            }
            .font(.lifeboard(.callout))
            .foregroundStyle(Color.lifeboard.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(spacing.s16)
        .lifeBoardWidgetGlass(cornerRadius: Theme.CornerRadius.card)
    }

    /// The ring is the habit's identity here as it is on Home.
    @ViewBuilder
    private var heroRing: some View {
        if let today = todayCell {
            HabitLogRing(model: ringModel(for: today.cell), size: .hero, onLog: { await log($0) })
                .disabled(today.cell.isInteractive == false)
                .accessibilityIdentifier(HabitDetailAccessibilityID.heroRing)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .fill(accentColor.opacity(0.14))
                    .frame(width: 58, height: 58)
                Image(systemName: symbolName)
                    .font(.lifeboard(.title2))
                    .foregroundStyle(accentColor)
            }
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var titleField: some View {
        TextField("Habit title", text: $viewModel.draft.title, prompt: Text("Habit title").foregroundColor(Color(SemanticColorTokens.inkSecondary)), axis: .vertical)
            .lifeboardFont(.title2)
            .bold()
            .foregroundStyle(Color.lifeboard.textPrimary)
            .lineLimit(nil)
            .frame(minHeight: 44, alignment: .leading)
            .returnKeyEndsEditing(text: $viewModel.draft.title)
            .textFieldStyle(.plain)
            .accessibilityLabel("Habit title")
        if viewModel.draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("Add a name.")
                .font(.lifeboard(.callout))
                .foregroundStyle(DetailTonePalette.dangerText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Nothing for a habit in use: that it is here says so.
    @ViewBuilder
    private var statePill: some View {
        if viewModel.row.isArchived {
            StatusPill(text: String(localized: "Archived", defaultValue: "Archived"), systemImage: "archivebox.fill", tone: .quiet)
        } else if let title = pauseTitle {
            StatusPill(text: title, systemImage: "pause.fill", tone: .quiet)
        }
    }

    private var pauseTitle: String? {
        viewModel.row.isPaused ? HabitPauseState.untilResumed.title() : timeOff.status.pause.title()
    }

    /// "10 of 20 min", "Done today", "Clean 12 days".
    private func todayStatus(_ today: HabitDetailDayCell) -> String {
        let model = ringModel(for: today)
        if today.state == .skipped { return HabitDayOption.skipped.title(for: viewModel.row.kind) }
        return HomeHabitCopy.status(
            kind: model.kind, isDoneToday: model.isDone, slippedToday: model.slippedToday,
            cleanDays: model.streak, amount: model.leadReading(), period: viewModel.periodProgress
        )
    }

    private func ringModel(for today: HabitDetailDayCell) -> HabitRingModel {
        let kind = viewModel.todayKind
        return HabitRingModel(
            habitID: viewModel.row.habitID,
            title: viewModel.draft.title.isEmpty ? viewModel.row.title : viewModel.draft.title,
            symbolName: symbolName,
            kind: kind,
            family: colorFamily,
            streak: viewModel.row.currentStreak,
            isDone: today.state == .success,
            slippedToday: kind == .quitLapseOnly && today.state == .lapsed,
            target: viewModel.todayTarget,
            amount: viewModel.todayAmount,
            smallAmount: viewModel.todaySmallAmount
        )
    }

    private var allCells: [HabitDetailCalendarCellViewState] { viewModel.calendarViewState.weeks.flatMap(\.cells) }

    private var todayCell: HabitDetailCalendarCellViewState? { allCells.last { $0.cell.isToday } }

    private var lastSevenDays: [HabitDetailCalendarCellViewState] {
        Array(allCells.filter { $0.mark != .future }.suffix(7))
    }

    private var symbolName: String {
        viewModel.draft.selectedIconSymbolName ?? viewModel.row.icon?.symbolName ?? "circle.dashed"
    }

    /// "Health · Reading list".
    private var metaLine: String {
        let area = viewModel.lifeAreas.first { $0.id == viewModel.draft.lifeAreaID }?.name ?? viewModel.row.lifeAreaName
        let project = viewModel.draft.projectID.flatMap { id in
            viewModel.projects.first { $0.project.id == id }?.project.name ?? viewModel.row.projectName
        }
        return ([area, project].compactMap { $0 }.filter { $0.isEmpty == false }
            + (viewModel.draft.isQuit ? [viewModel.draft.kind.displayName] : [])).joined(separator: RowFact.separator)
    }

    /// "3 a week · 7:00 AM". No reminder, no time.
    private var scheduleLine: String {
        let draft = viewModel.draft
        let often = draft.frequency.choice == .someDays
            ? HabitBoardPresentationBuilder.cadenceLabel(for: draft.cadence)
            : draft.frequency.text
        let time = draft.hasReminder ? draft.reminderDate.formatted(date: .omitted, time: .shortened) : nil
        return [often, time].compactMap { $0 }.joined(separator: RowFact.separator)
    }
}

// MARK: - Numbers

extension HabitDetailScreen {
    @ViewBuilder
    private var numbers: some View {
        let months = viewModel.calendarViewState.months
        if let comparison = HabitMonthComparison(months) {
            card { HabitNumberRow(title: "This month", value: comparison.text(), identifier: "habitDetail.thisMonth") }
        }
        card {
            HabitCalendarSection(
                row: viewModel.row, months: months, isSaving: viewModel.isSaving,
                options: { viewModel.dayOptions(for: $0) }, onPick: answer
            )
        }
        card {
            HabitWeekdayBarsSection(statistics: HabitWeekdayStatistics.make(marks: viewModel.historyMarks), accent: accentColor)
        }
        card { totals(viewModel.calendarViewState.summaryMetrics) }
        card { HabitYearSection(year: HabitYear(months), tint: accentColor) }
    }

    private func totals(_ metrics: HabitDetailCalendarSummaryMetrics) -> some View {
        VStack(alignment: .leading, spacing: spacing.s12) {
            HabitNumberRow(
                title: "Best streak", value: metrics.bestStreakDisplay,
                identifier: HabitDetailAccessibilityID.bestStreakMetric
            )
            HabitNumberRow(
                title: "Total days", value: metrics.totalCountDisplay,
                identifier: HabitDetailAccessibilityID.totalCountMetric
            )
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(spacing.s12)
            .lifeBoardWidgetGlass(cornerRadius: Theme.CornerRadius.card)
    }
}

// MARK: - Editing

extension HabitDetailScreen {
    private var detailReveal: some View {
        CalmInlineReveal(
            title: String(localized: "Details"),
            collapsedHint: scheduleLine,
            isExpanded: $showDetailReveal,
            accessibilityID: HabitDetailAccessibilityID.detailsDisclosure,
            onToggle: {
                Haptic.pick.play()
                withAnimation(MotionProfile.localState.animation(reduceMotion: reduceMotion)) {
                    showDetailReveal.toggle()
                }
            }
        ) {
            HabitEditorForm(
                draft: $viewModel.draft, isMoreExpanded: $showsMoreFields, lifeAreas: viewModel.lifeAreas,
                projects: viewModel.projects, iconOptions: viewModel.availableIconOptions,
                identifierPrefix: "habitDetail"
            ) {
                if timeOffStore != nil {
                    HabitDaysOffSection(
                        days: Binding(get: { timeOff.status.daysOff }, set: { timeOff.setDaysOff($0) }),
                        identifierPrefix: "habitDetail"
                    )
                }
            }
        }
    }

    private var colorFamily: HabitColorFamily {
        HabitColorFamily.family(for: viewModel.draft.colorHex, fallback: viewModel.draft.isQuit ? .coral : .green)
    }

    private var accentColor: Color {
        HexColor.color(
            viewModel.draft.colorHex,
            fallback: viewModel.draft.isQuit ? Color.lifeboard.statusWarning : Color.lifeboard.statusSuccess
        )
    }

    private var sunriseBackground: some View {
        LinearGradient(
            colors: [
                ClayColorTokens.warmCanvas,
                ClayColorTokens.canvas,
                ClayColorTokens.coolCanvas
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
}

// MARK: - Actions

extension HabitDetailScreen {
    /// Persist first, then a quiet haptic and a receipt that can take it back.
    /// A slip is a fact about a day, so nothing here buzzes like failure.
    private func answer(_ option: HabitDayOption, on cell: HabitDetailDayCell) {
        Task {
            guard await viewModel.set(option, on: cell.date) else {
                Haptic.fail.play()
                return
            }
            switch option {
            case .done, .small, .clean: Haptic.commit.play()
            case .skipped: Haptic.pick.play()
            case .slip, .notDone: Haptic.decline.play()
            }
            notifyMutation()
        }
    }

    private func logSlip() {
        Task {
            guard await viewModel.logSlip() else {
                Haptic.fail.play()
                return
            }
            Haptic.decline.play()
            notifyMutation()
        }
    }

    private func log(_ change: HabitAmountChange) async -> Bool {
        let saved = await viewModel.log(change)
        if saved { notifyMutation() }
        return saved
    }

    /// Archiving is reversible, so it runs at once and offers Undo instead of
    /// asking first.
    private func showArchived() {
        notifyMutation()
        archiveReceipt = SnackbarData(
            message: String(localized: "Archived \u{201C}\(viewModel.row.title)\u{201D}"),
            actions: viewModel.canRestoreFromArchive ? [
                SnackbarAction(title: "Undo") {
                    viewModel.restoreFromArchive { if $0 { showRestored() } }
                }
            ] : []
        )
    }

    private func showRestored() {
        notifyMutation()
        archiveReceipt = SnackbarData(message: String(localized: "Habit restored"))
    }

    private func notifyMutation() {
        let onMutation = onMutation
        Task { @MainActor in onMutation() }
    }
}

enum HabitDetailAccessibilityID {
    static let view = "habitDetail.view"
    static let grid = "habitDetail.grid"
    static let contextPrimary = "habitDetail.context.primary"
    static let contextSecondary = "habitDetail.context.secondary"
    static let detailsDisclosure = "habitDetail.detailsDisclosure"
    static let autosaveFailure = "habitDetail.autosaveFailure"
    static let bestStreakMetric = "habitDetail.metric.bestStreak"
    static let totalCountMetric = "habitDetail.metric.totalCount"
    static let heroRing = "habitDetail.hero.ring"
}

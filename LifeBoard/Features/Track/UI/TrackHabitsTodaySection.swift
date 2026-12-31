import LifeBoardDomain
import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// The habits due today, first on Track because they are what most visits are
/// for.
struct TrackHabitsTodaySection: View {
    let router: AppRouter
    @Binding var pinnedReceipt: TrackHabitPinnedReceipt?
    @Environment(\.homeHabitsToday) private var habitsToday

    var body: some View {
        if let habitsToday, habitsToday.isAvailable() {
            TrackHabitsTodayList(router: router, pinnedReceipt: $pinnedReceipt, viewModel: habitsToday.makeViewModel())
        }
    }
}

private struct TrackHabitsTodayList: View {
    let router: AppRouter
    @Binding var pinnedReceipt: TrackHabitPinnedReceipt?
    @StateObject private var viewModel: HabitBoardViewModel
    @State private var showsNewHabit = false
    @State private var amountEntry: HabitAmountEntryContext?
    @State private var slipCandidate: HabitBoardRowPresentation?
    /// First-seen order, so logging a habit never slides rows under the finger.
    @State private var order: [UUID] = []
    /// Paused habits are not in the board's rows. Nil until they are counted.
    @State private var pausedCount: Int?
    @Environment(\.habitRunReader) private var habitRunReader

    init(
        router: AppRouter,
        pinnedReceipt: Binding<TrackHabitPinnedReceipt?>,
        viewModel: @autoclosure @escaping () -> HabitBoardViewModel
    ) {
        self.router = router
        _pinnedReceipt = pinnedReceipt
        _viewModel = StateObject(wrappedValue: viewModel())
    }

    var body: some View {
        let split = HomeHabitsTodayOrder.split(
            HomeHabitsTodayOrder.stable(viewModel.boardRows, order: order)
        ) { viewModel.homeKind(for: $0) == .quitLapseOnly }
        VStack(alignment: .leading, spacing: 12) {
            header(due: split.due)
            switch TrackHabitsTodayState.resolve(
                rowCount: split.due.count + split.notDue.count,
                habitCount: viewModel.libraryRows.count,
                pausedCount: pausedCount ?? 0,
                hasLoaded: viewModel.hasLoadedOnce && pausedCount != nil,
                isLoading: viewModel.isLoading,
                hasError: viewModel.errorMessage != nil
            ) {
            case .loading: EmptyView()
            case .none: noHabits
            case .allPaused: allPaused
            case .failed: loadFailure
            case .list:
                if split.due.isEmpty == false { dueHabits(split.due) }
                if split.notDue.isEmpty == false { notDue(split.notDue) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.habitsToday")
        .onChange(of: viewModel.logReceipt) { _, receipt in
            pinnedReceipt = receipt.map { TrackHabitPinnedReceipt(receipt: $0, viewModel: viewModel) }
        }
        // Keep the sheet on the list, since saving replaces the empty card.
        // The board composer owns this fresh draft. Routed drafts continue to
        // use the shell's capture and restoration path.
        .sheet(isPresented: $showsNewHabit) {
            HabitBoardNewHabitSheet { created in
                showsNewHabit = false
                if created { viewModel.refresh() }
            }
        }
        .sheet(item: $amountEntry) { context in
            HabitAmountEntrySheet(context: context) { value in
                await viewModel.log(habitID: context.habitID, change: .set(value))
            }
        }
        .confirmationDialog(
            HomeHabitCopy.slipConfirmTitle,
            isPresented: Binding(get: { slipCandidate != nil }, set: { if $0 == false { slipCandidate = nil } }),
            titleVisibility: .visible,
            presenting: slipCandidate
        ) { row in
            Button(HomeHabitCopy.slipConfirmAction) { Task { await logSlip(row) } }
                .accessibilityIdentifier("home.habitsToday.slip.confirm")
            Button("Cancel", role: .cancel) { slipCandidate = nil }
        } message: { _ in
            Text(HomeHabitCopy.slipConfirmMessage)
        }
        .task { viewModel.loadIfNeeded() }
        // Loading ends after every change, so a habit just paused counts too.
        .task(id: viewModel.isLoading) { await countPaused() }
        .onChange(of: viewModel.boardRows.map(\.habitID)) { _, ids in
            order = HomeHabitsTodayOrder.merged(order, with: ids)
        }
        .onReceive(NotificationCenter.default.publisher(for: .homeHabitMutation)) { _ in viewModel.refresh() }
    }

    private func header(due: [HabitBoardRowPresentation]) -> some View {
        SectionHeader(TrackHabitsTodayProgress(due.map(answer)).title, trailing: {
            Button { router.navigate(.habitBoard, in: .track) } label: {
                HStack(spacing: 4) {
                    Text(HomeHabitCopy.allHabits)
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "chevron.right").accessibilityHidden(true)
                }
                .lifeboardFont(.buttonSmall)
                .nightSkyAwareForeground(Color(SemanticColorTokens.inkPrimary))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.habitsToday.board")
        })
    }

    private func answer(_ row: HabitBoardRowPresentation) -> TrackHabitsTodayProgress.Habit {
        let kind = viewModel.homeKind(for: row.habitID)
        // A weekly goal already reached asks for nothing more.
        let reachedPeriod = viewModel.periodProgress(for: row.habitID)?.isMet ?? false
        return .init(
            isDone: row.isDoneToday || reachedPeriod,
            asksToday: row.isSkippedToday == false && kind != .quitLapseOnly
        )
    }

    // MARK: States

    private var noHabits: some View {
        AdaptiveStack {
            Text("No habits yet")
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            Spacer(minLength: 8)
            Button("New habit") {
                Haptic.pick.play()
                showsNewHabit = true
            }
            .buttonStyle(.lifeBoardChip)
            .frame(minHeight: 44)
            .accessibilityIdentifier("track.habits.new")
        }
        .trackClayCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("track.habits.empty")
    }

    private var allPaused: some View {
        AdaptiveStack {
            Text("All habits paused")
                .lifeboardFont(.headline)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            Spacer(minLength: 8)
            Button("Manage habits") {
                Haptic.pick.play()
                router.navigate(.habitLibrary, in: .track)
            }
            .buttonStyle(.lifeBoardPrimaryCompact)
            .frame(minHeight: 44)
            .accessibilityIdentifier("track.habits.manage")
        }
        .trackClayCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("track.habits.allPaused")
    }

    /// Only asked when there is no active habit to show.
    private func countPaused() async {
        guard viewModel.isLoading == false else { return }
        guard viewModel.libraryRows.isEmpty, let habitRunReader else {
            pausedCount = 0
            return
        }
        let habits = try? await habitRunReader.habitRepository.fetchAllAsync()
        guard Task.isCancelled == false else { return }
        let policies = (try? await habitRunReader.policies?()) ?? []
        guard Task.isCancelled == false else { return }
        let away = Set(policies.filter { $0.resumeDate(after: Date()) != nil }.map(\.habitID))
        pausedCount = habits?.filter { $0.archivedAt == nil && ($0.isPaused || away.contains($0.id)) }.count ?? 0
    }

    private var loadFailure: some View {
        AdaptiveStack {
            Text("Couldn’t load habits.")
                .lifeboardFont(.headline)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            Spacer(minLength: 8)
            Button("Try again") { viewModel.refresh() }
                .buttonStyle(.lifeBoardChip)
                .frame(minHeight: 44)
        }
        .trackClayCard()
    }

    // MARK: Rows

    private func dueHabits(_ rows: [HabitBoardRowPresentation]) -> some View {
        OpenRowGroup(rows) { row in habitRow(row) }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home.habitsToday.row")
    }

    /// Swipe right logs the small version, swipe left skips today. Both are in
    /// the habit's own menu or screen too.
    private func habitRow(_ row: HabitBoardRowPresentation) -> some View {
        let model = viewModel.ringModel(for: row)
        return SwipeActionRow(leading: smallAction(model), trailing: skipAction(model, row: row)) {
            HabitLogRow(
                model: model,
                fact: fact(for: row, model: model),
                ringIdentifier: "home.habitsToday.ring.",
                onOpen: { open(row.habitID) },
                onLog: { change in await viewModel.log(habitID: row.habitID, change: change) },
                onEnterAmount: model.target.map { target in
                    {
                        amountEntry = HabitAmountEntryContext(
                            habitID: row.habitID, title: row.title, target: target, current: model.amount
                        )
                    }
                },
                onLogSlip: {
                    Haptic.pick.play()
                    slipCandidate = row
                },
                onUndoSlip: {
                    Task {
                        if await viewModel.clearToday(habitID: row.habitID) { Haptic.pick.play() } else { Haptic.fail.play() }
                    }
                }
            )
            .padding(.vertical, 4)
        }
    }

    private func fact(for row: HabitBoardRowPresentation, model: HabitRingModel) -> String? {
        if model.slippedToday { return HomeHabitCopy.slipStatus }
        if row.isSkippedToday { return String(localized: "Skipped today") }
        return HabitFact.line(
            amount: model.leadReading(),
            period: viewModel.periodProgress(for: row.habitID),
            streak: model.streak,
            isQuit: model.kind.isQuit
        ) ?? (model.isDone ? String(localized: "Done") : nil)
    }

    private func smallAction(_ model: HabitRingModel) -> SwipeAction? {
        guard let small = model.smallAmount, model.amount < small else { return nil }
        return SwipeAction(title: String(localized: "Small"), systemImage: "leaf", haptic: nil) {
            let saved = await viewModel.log(habitID: model.habitID, change: .set(small))
            (saved ? Haptic.commit : Haptic.fail).play()
        }
    }

    private func skipAction(_ model: HabitRingModel, row: HabitBoardRowPresentation) -> [SwipeAction] {
        guard model.isDone == false, row.isSkippedToday == false, model.kind != .quitLapseOnly else { return [] }
        return [SwipeAction(title: String(localized: "Skip today"), systemImage: "forward.end", haptic: nil) {
            let saved = await viewModel.skipToday(habitID: model.habitID)
            (saved ? Haptic.pick : Haptic.fail).play()
        }]
    }

    private func open(_ habitID: UUID) {
        router.navigate(.habitDetail(habitID), in: .track)
    }

    private func logSlip(_ row: HabitBoardRowPresentation) async {
        slipCandidate = nil
        if await viewModel.logSlip(habitID: row.habitID) { Haptic.decline.play() } else { Haptic.fail.play() }
    }

    private func notDue(_ rows: [HabitBoardRowPresentation]) -> some View {
        CountedDisclosureRow(
            title: String(localized: "Not due today"),
            count: rows.count,
            storageKey: "track.habits.notDue.expanded",
            isExpandedByDefault: false
        ) {
            OpenRowGroup(rows) { row in
                OpenRow(
                    title: row.title,
                    metadata: HomeHabitCopy.showsStreakBadge(
                        kind: viewModel.homeKind(for: row.habitID), streak: row.currentStreak
                    ) ? HomeHabitCopy.streakAccessibility(row.currentStreak) : nil,
                    open: {
                        Haptic.pick.play()
                        open(row.habitID)
                    }
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .lifeBoardClaySurface(.resting, cornerRadius: Radius.card)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.habitsToday.notDue")
    }
}

/// Insights, from where the history behind it is read.
struct TrackInsightsRow: View {
    let router: AppRouter

    var body: some View {
        Button { router.select(.insights) } label: {
            TrackModuleRow(
                String(localized: "Insights"),
                detail: String(localized: "Patterns across your days"),
                symbol: Destination.insights.systemImage
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("track.history.insights")
    }
}

import SwiftUI

/// What a completed habit's receipt may add, never more than one line.
///
/// Milestones are noted, not celebrated; a return after a lapse is welcomed;
/// a miss is never mentioned (PRD: no pressure, no shame).
enum HabitResilienceCopy {
    static let milestones: Set<Int> = [7, 30, 100, 365]

    static func note(streak: Int, previousStreak: Int, recoveredFromLapse: Bool) -> String? {
        if milestones.contains(streak), streak > previousStreak {
            return String(localized: "\(streak)-day streak")
        }
        if recoveredFromLapse, streak == 1 {
            return String(localized: "Back at it")
        }
        return nil
    }

    static func receipt(title: String, note: String?) -> String {
        note.map { note in String(localized: "\(title) done · \(note)") } ?? String(localized: "\(title) done")
    }
}

/// Today's habits, loggable where they are listed.
///
/// A horizontal row of cards, one per habit due today, each in the habit's own
/// colour. Their rings log by the one gesture rule; quit habits show their
/// clean count and record a slip only when there is one. The row
/// scrolls edge to edge so the next card always peeks, and ends at the Board.
/// At accessibility text sizes the cards stack instead of truncating.
struct HomeHabitsTodaySection: View {
    let router: AppRouter
    let palette: DaypartPalette
    /// The tab a habit opens on, so Back returns to where it was tapped.
    let destination: Destination
    @StateObject private var viewModel: HabitBoardViewModel
    @State private var amountEntry: HabitAmountEntryContext?
    @State private var slipCandidate: HabitBoardRowPresentation?
    /// First-seen order. Completing a habit re-sorts the board's rows; here
    /// that would slide cards under the finger mid-interaction.
    @State private var order: [UUID] = []
    @State private var showsNotDue = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.lifeboardLayoutClass) private var layoutClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        router: AppRouter,
        palette: DaypartPalette,
        destination: Destination = .home,
        viewModel: @autoclosure @escaping () -> HabitBoardViewModel
    ) {
        self.router = router
        self.palette = palette
        self.destination = destination
        _viewModel = StateObject(wrappedValue: viewModel())
    }

    private var splitRows: (due: [HabitBoardRowPresentation], notDue: [HabitBoardRowPresentation]) {
        HomeHabitsTodayOrder.split(HomeHabitsTodayOrder.stable(viewModel.boardRows, order: order)) { habitID in
            viewModel.homeKind(for: habitID) == .quitLapseOnly
        }
    }

    private var todayRows: [HabitBoardRowPresentation] { splitRows.due }

    /// Every habit due today is done, skipped, reached, or (for a quit habit)
    /// still clean.
    private var allHandled: Bool {
        let due = todayRows
        return due.isEmpty == false && due.allSatisfy { row in
            if row.isSkippedToday { return true }
            switch viewModel.homeKind(for: row.habitID) {
            case .quitLapseOnly:
                guard let today = row.cells.last(where: \.isToday) else { return true }
                if case .missed = today.state { return false }
                return true
            case .buildAmount:
                if row.isDoneToday { return true }
                guard let target = viewModel.amountTarget(for: row.habitID),
                      let goal = HabitAmountRule.target(for: target) else { return row.isDoneToday }
                return (viewModel.todayAmounts[row.habitID] ?? 0) >= goal
            case .buildCheckIn, .quitCheckIn:
                // A weekly goal already reached asks for nothing more.
                return row.isDoneToday || viewModel.periodProgress(for: row.habitID)?.isMet == true
            }
        }
    }

    var body: some View {
        // A VStack rather than a Group: an empty Group never appears, so a
        // section waiting for its first load would never trigger that load.
        VStack(alignment: .leading, spacing: 0) {
            let rows = splitRows
            if rows.due.isEmpty == false || rows.notDue.isEmpty == false {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    if rows.due.isEmpty == false {
                        cards(rows.due, endsAtBoard: true, identifier: "home.habitsToday.row")
                    }
                    if rows.notDue.isEmpty == false {
                        notDueRow(count: rows.notDue.count)
                        if showsNotDue {
                            cards(rows.notDue, endsAtBoard: false, identifier: "home.habitsToday.notDue.row")
                                .transition(.opacity)
                        }
                    }
                    if let receipt = viewModel.logReceipt {
                        HabitLogReceiptBar(
                            receipt: receipt,
                            undo: { await viewModel.undo($0) },
                            onDismiss: { viewModel.logReceipt = nil }
                        )
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .accessibilityElement(children: .contain)
                .padding(.top, 20)
                .accessibilityIdentifier("home.habitsToday")
            }
        }
        .animation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion), value: viewModel.logReceipt == nil)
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
            Button(HomeHabitCopy.slipConfirmAction) {
                Task { await logSlip(row) }
            }
            .accessibilityIdentifier("home.habitsToday.slip.confirm")
            Button("Cancel", role: .cancel) { slipCandidate = nil }
        } message: { _ in
            Text(HomeHabitCopy.slipConfirmMessage)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { viewModel.loadIfNeeded() }
        .onChange(of: viewModel.boardRows.map(\.habitID)) { _, ids in
            order = HomeHabitsTodayOrder.merged(order, with: ids)
        }
        .onReceive(NotificationCenter.default.publisher(for: .homeHabitMutation)) { _ in viewModel.refresh() }
    }

    @ViewBuilder
    private func cards(_ rows: [HabitBoardRowPresentation], endsAtBoard: Bool, identifier: String) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 12) {
                ForEach(rows) { row in card(for: row, width: nil) }
                if endsAtBoard { HomeHabitsAllHabitsCard(fixedWidth: nil, action: openBoard) }
            }
        } else if layoutClass.isPad {
            // At iPad and Mac widths every habit fits on screen, so they wrap
            // into a grid. A sideways carousel there hid cards past the edge
            // that a mouse wheel cannot reach.
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: HomeHabitCard.width, maximum: 240), spacing: 12, alignment: .top)],
                alignment: .leading,
                spacing: 12
            ) {
                ForEach(rows) { row in card(for: row, width: nil) }
                if endsAtBoard { HomeHabitsAllHabitsCard(fixedWidth: nil, action: openBoard) }
            }
            .accessibilityIdentifier(identifier)
        } else {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(rows) { row in
                        card(for: row, width: HomeHabitCard.width)
                            .transition(.scale(scale: 0.94).combined(with: .opacity))
                    }
                    if endsAtBoard { HomeHabitsAllHabitsCard(action: openBoard) }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            // Edge to edge, with the first card on Home's reading margin: the
            // next card always peeks past the screen edge, so the row visibly
            // continues.
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollClipDisabled()
            .padding(.horizontal, -20)
            .accessibilityIdentifier(identifier)
        }
    }

    /// Habits resting today, counted in one line and listed on request.
    private func notDueRow(count: Int) -> some View {
        Button {
            Haptic.pick.play()
            withAnimation(MotionProfile.localState.animation(reduceMotion: reduceMotion)) { showsNotDue.toggle() }
        } label: {
            HStack(spacing: 8) {
                Text("\(count) not due")
                    .lifeboardFont(.meta)
                Image(systemName: "chevron.down")
                    .lifeboardFont(.meta)
                    .rotationEffect(.degrees(showsNotDue ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .nightSkyAwareForeground(Color(SemanticColorTokens.inkPrimary))
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(showsNotDue ? Text("Expanded") : Text("Collapsed"))
        .accessibilityIdentifier("home.habitsToday.notDue")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(HomeHabitCopy.sectionTitle)
                    .lifeboardFont(.sectionTitle)
                    // On the scene, not a card: plain ink vanished at night.
                    .nightSkyAwareForeground(Color(SemanticColorTokens.inkPrimary))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button(HomeHabitCopy.allHabits, action: openBoard)
                    .lifeboardFont(.buttonSmall)
                    .buttonStyle(.plain)
                    .nightSkyAwareForeground(Color(SemanticColorTokens.inkPrimary))
                    .frame(minHeight: 44)
                    .accessibilityHint("Opens all habits")
                    .accessibilityIdentifier("home.habitsToday.board")
            }
            if allHandled {
                Text(HomeHabitCopy.allHandled)
                    .lifeboardFont(.meta)
                    .nightSkyAwareForeground(Color(SemanticColorTokens.inkPrimary))
                    .transition(.opacity)
                    .accessibilityIdentifier("home.habitsToday.allHandled")
            }
        }
        .animation(MotionProfile.localState.animation(reduceMotion: reduceMotion), value: allHandled)
    }

    private func card(for row: HabitBoardRowPresentation, width: CGFloat?) -> some View {
        let target = viewModel.amountTarget(for: row.habitID)
        return HomeHabitCard(
            model: viewModel.ringModel(for: row),
            period: viewModel.periodProgress(for: row.habitID),
            fixedWidth: width,
            // Opens on this tab's own stack, like a task does: the habit is
            // the subject, and Back returns to the day it was tapped from.
            onOpen: { router.navigate(.habitDetail(row.habitID), in: destination) },
            onLog: { change in await viewModel.log(habitID: row.habitID, change: change) },
            onEnterAmount: target.map { target in
                {
                    amountEntry = HabitAmountEntryContext(
                        habitID: row.habitID,
                        title: row.title,
                        target: target,
                        current: viewModel.todayAmounts[row.habitID] ?? 0
                    )
                }
            },
            onLogSlip: {
                Haptic.pick.play()
                slipCandidate = row
            },
            onUndoSlip: { Task { await undoSlip(row) } }
        )
    }

    private func openBoard() {
        router.navigate(.habitBoard, in: .track)
    }

    /// Persistence first, then a quiet haptic and a receipt that can take it
    /// back. A slip is a fact about a day, so nothing here buzzes like failure.
    private func logSlip(_ row: HabitBoardRowPresentation) async {
        slipCandidate = nil
        if await viewModel.logSlip(habitID: row.habitID) { Haptic.decline.play() } else { Haptic.fail.play() }
    }

    private func undoSlip(_ row: HabitBoardRowPresentation) async {
        if await viewModel.clearToday(habitID: row.habitID) { Haptic.pick.play() } else { Haptic.fail.play() }
    }
}

extension HabitBoardRowPresentation {
    /// Whether today's cell already counts as done.
    var isDoneToday: Bool {
        guard let today = cells.last(where: \.isToday) else { return false }
        if case .done = today.state { return true }
        return false
    }

    /// Skipping is an answer for today, so it asks for nothing more.
    var isSkippedToday: Bool {
        guard let today = cells.last(where: \.isToday) else { return false }
        if case .bridge(_, .skipped) = today.state { return true }
        return false
    }
}

/// Keeps Home's habit tiles where the person last saw them.
enum HomeHabitsTodayOrder {
    static func merged(_ order: [UUID], with ids: [UUID]) -> [UUID] {
        order.filter(ids.contains) + ids.filter { order.contains($0) == false }
    }

    static func stable(_ rows: [HabitBoardRowPresentation], order: [UUID]) -> [HabitBoardRowPresentation] {
        rows.sorted { lhs, rhs in
            let left = order.firstIndex(of: lhs.habitID) ?? Int.max
            let right = order.firstIndex(of: rhs.habitID) ?? Int.max
            return left < right
        }
    }

    /// Today's habits, and the ones whose schedule rests today. Rows that do not
    /// reach today are in neither. A slips-only quit habit has no off days.
    static func split(
        _ rows: [HabitBoardRowPresentation],
        isAlwaysDue: (UUID) -> Bool = { _ in false }
    ) -> (due: [HabitBoardRowPresentation], notDue: [HabitBoardRowPresentation]) {
        var due: [HabitBoardRowPresentation] = []
        var notDue: [HabitBoardRowPresentation] = []
        for row in rows {
            guard let today = row.cells.last(where: \.isToday) else { continue }
            switch today.state {
            case .future: continue
            case .bridge(_, .notScheduled) where isAlwaysDue(row.habitID) == false: notDue.append(row)
            case .done, .missed, .todayPending, .bridge: due.append(row)
            }
        }
        return (due, notDue)
    }

    /// Today follows a miss that itself followed real progress. A habit's
    /// first-ever completion is not a return.
    static func isReturnAfterLapse(_ cells: [HabitBoardCell]) -> Bool {
        let past = cells.filter { $0.isToday == false }
        guard let lastPast = past.last, case .missed = lastPast.state else { return false }
        return past.dropLast().contains { if case .done = $0.state { return true }; return false }
    }
}

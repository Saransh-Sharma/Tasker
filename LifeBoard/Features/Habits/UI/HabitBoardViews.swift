import SwiftUI
import UIKit

enum HabitBoardAccessibilityID {
    static let view = "habitBoard.view"
    static let rangeTitle = "habitBoard.rangeTitle"
    static let rangeSubtitle = "habitBoard.rangeSubtitle"
    static let previousWindow = "habitBoard.window.previous"
    static let nextWindow = "habitBoard.window.next"
    static let pinnedHeader = "habitBoard.pinned.header"
    static let loadingState = "habitBoard.state.loading"
    static let emptyState = "habitBoard.state.empty"
    static let errorState = "habitBoard.state.error"
    static let retryButton = "habitBoard.state.retry"
    static let createButton = "habitBoard.state.create"
    static let homeOpenBoard = "home.habits.openBoard"
    static let homeAddHabit = "home.habits.addHabit"
    static func row(_ habitID: UUID) -> String { "habitBoard.row.\(habitID.uuidString)" }
    static func pinnedTitle(_ habitID: UUID) -> String { "habitBoard.pinnedTitle.\(habitID.uuidString)" }
    static func dayHeader(_ date: Date) -> String { "habitBoard.dayHeader.\(date.habitBoardAccessibilityStamp)" }
    static func dayCell(_ habitID: UUID, date: Date) -> String {
        "habitBoard.cell.\(habitID.uuidString).\(date.habitBoardAccessibilityStamp)"
    }
}

enum HabitBoardStripMode: Equatable {
    case compact
    case expanded
    case board
    case homeList

    var isMatrixLike: Bool {
        switch self {
        case .board, .homeList:
            return true
        case .compact, .expanded:
            return false
        }
    }

    var cellSize: CGFloat {
        switch self {
        case .compact: return 14
        case .expanded: return 15
        case .board: return 16
        case .homeList: return 15
        }
    }

    var spacing: CGFloat {
        switch self {
        case .compact: return 0
        case .expanded: return 0
        case .board: return 0
        case .homeList: return 0
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .compact: return 2
        case .expanded: return 1
        case .board: return 3
        case .homeList: return 1
        }
    }

    var columnWidth: CGFloat {
        cellSize
    }
}

struct HabitBoardStripView: View {
    let cells: [HabitBoardCell]
    let family: HabitColorFamily
    let mode: HabitBoardStripMode
    var cellSizeOverride: CGFloat? = nil
    var cellWidthOverride: CGFloat? = nil
    var cellHeightOverride: CGFloat? = nil

    private var resolvedCellSize: CGFloat {
        cellSizeOverride ?? mode.cellSize
    }

    var body: some View {
        HStack(spacing: mode.spacing) {
            ForEach(Array(zip(cells, HabitDayLine.lines(through: cells.map { $0.markKind() }))), id: \.0.date) { cell, line in
                HabitBoardCellView(
                    cell: cell,
                    family: family,
                    mode: mode,
                    cellSizeOverride: resolvedCellSize,
                    cellWidthOverride: cellWidthOverride,
                    cellHeightOverride: cellHeightOverride,
                    line: line
                )
            }
        }
        .accessibilityHidden(true)
    }
}

struct HabitHistoryStripView: View {
    let marks: [HabitDayMark]
    let cadence: HabitCadenceDraft
    var periodGoal: HabitPeriodGoal?
    var scheduleAnchor: Date?
    var createdAt: Date?
    let family: HabitColorFamily

    private var boardCells: [HabitBoardCell] {
        HabitBoardPresentationBuilder.buildCells(
            marks: marks,
            cadence: cadence,
            referenceDate: marks.last?.date ?? Date(),
            dayCount: max(marks.count, 14),
            periodGoal: periodGoal,
            scheduleAnchor: scheduleAnchor,
            createdAt: createdAt
        )
    }

    var body: some View {
        HabitBoardStripView(
            cells: boardCells,
            family: family,
            mode: .compact
        )
    }
}

struct HabitHomeSectionCard: View {
    let title: String
    let summaryLine: String
    let rows: [HomeHabitRow]
    let onOpenBoard: (() -> Void)?
    let onPrimaryAction: (HomeHabitRow) -> Void
    let onSecondaryAction: (HomeHabitRow) -> Void
    let onRowAction: (HomeHabitRow) -> Void
    let onLastCellAction: (HomeHabitRow) -> Void
    let onOpenHabit: ((HomeHabitRow) -> Void)?
    let onAddHabit: (() -> Void)?

    @Environment(\.lifeboardTokens) private var tokens

    private var spacing: SemanticSpacingTokens { tokens.spacing }

    init(
        title: String,
        summaryLine: String,
        rows: [HomeHabitRow],
        onOpenBoard: (() -> Void)?,
        onPrimaryAction: @escaping (HomeHabitRow) -> Void,
        onSecondaryAction: @escaping (HomeHabitRow) -> Void,
        onRowAction: @escaping (HomeHabitRow) -> Void,
        onLastCellAction: @escaping (HomeHabitRow) -> Void,
        onOpenHabit: ((HomeHabitRow) -> Void)? = nil,
        onAddHabit: (() -> Void)? = nil
    ) {
        self.title = title
        self.summaryLine = summaryLine
        self.rows = rows
        self.onOpenBoard = onOpenBoard
        self.onPrimaryAction = onPrimaryAction
        self.onSecondaryAction = onSecondaryAction
        self.onRowAction = onRowAction
        self.onLastCellAction = onLastCellAction
        self.onOpenHabit = onOpenHabit
        self.onAddHabit = onAddHabit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing.s8) {
            HStack(alignment: .center, spacing: spacing.s8) {
                Text(title)
                    .font(.lifeboard(.headline))
                    .foregroundStyle(Color.lifeboard.textPrimary)
                    .lineLimit(1)

                Text(summaryLine)
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color.lifeboard.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: spacing.s4)

                HabitBoardStripView(
                    cells: aggregatePreviewCells,
                    family: .gray,
                    mode: .compact
                )
                .layoutPriority(1)

                if let onOpenBoard {
                    Button { onOpenBoard() } label: {
                        Label("Board", systemImage: "square.grid.3x3")
                            .labelStyle(.iconOnly)
                            .lifeboardFont(.buttonSmall)
                    }
                        .foregroundStyle(Color.lifeboard.textPrimary)
                        .frame(width: 44, height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: Radius.compact, style: .continuous)
                                .fill(ClayColorTokens.whiteStroke.opacity(0.7))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: Radius.compact, style: .continuous)
                                .stroke(Color.lifeboard.strokeHairline.opacity(0.55), lineWidth: 1)
                        )
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(HabitBoardAccessibilityID.homeOpenBoard)
                        .accessibilityLabel("Open habits")
                }
            }
            .padding(.horizontal, spacing.s16)

            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    HomeHabitRowView(
                        row: row,
                        onPrimaryAction: { onPrimaryAction(row) },
                        onSecondaryAction: { onSecondaryAction(row) },
                        onRowAction: { onRowAction(row) },
                        onOpenDetail: {
                            onOpenHabit?(row)
                        },
                        onLastCellAction: { onLastCellAction(row) }
                    )

                    if index < rows.count - 1 {
                        Divider()
                            .padding(.leading, spacing.s16)
                    }
                }

                if let onAddHabit {
                    if rows.isEmpty == false {
                        Divider()
                            .padding(.leading, spacing.s16)
                    }

                    Button {
                        onAddHabit()
                    } label: {
                        HStack(spacing: spacing.s8) {
                            Image(systemName: "plus.circle.fill")
                                .lifeboardFont(.title2)
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(Color.lifeboard.accentPrimary)

                            Text("Add habit")
                                .font(.lifeboard(.bodyStrong))
                                .foregroundStyle(Color.lifeboard.textPrimary)

                            Spacer(minLength: spacing.s8)

                            Image(systemName: "chevron.right")
                                .lifeboardFont(.eyebrow)
                                .foregroundStyle(Color.lifeboard.textTertiary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, spacing.s16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .scaleOnPress()
                    .background(Color.lifeboard.surfaceSecondary.opacity(0.42))
                    .overlay(
                        RoundedRectangle(cornerRadius: 0, style: .continuous)
                            .stroke(Color.lifeboard.strokeHairline.opacity(0.28), lineWidth: 1)
                    )
                    .accessibilityIdentifier(HabitBoardAccessibilityID.homeAddHabit)
                    .accessibilityLabel("Add habit")
                }
            }
        }
        .padding(.vertical, spacing.s12)
        .background(HabitBoardSurfaceBackground(cornerRadius: 0))
        .clipShape(RoundedRectangle(cornerRadius: 0, style: .continuous))
    }

    private var aggregatePreviewCells: [HabitBoardCell] {
        let presentations = rows.map { row in
            HabitBoardRowPresentation(
                habitID: row.habitID,
                title: row.title,
                iconSymbolName: row.iconSymbolName,
                accentHex: row.accentHex,
                colorFamily: HabitColorFamily.family(for: row.accentHex),
                currentStreak: row.currentStreak,
                bestStreak: row.bestStreak,
                cells: row.boardCellsCompact,
                metrics: HabitBoardRowMetrics(
                    currentStreak: row.currentStreak,
                    bestStreak: row.bestStreak,
                    totalCount: row.boardCellsCompact.filter(\.isSuccess).count,
                    weekCount: row.boardCellsCompact.filter(\.isSuccess).count,
                    monthCount: row.boardCellsCompact.filter(\.isSuccess).count,
                    yearCount: row.boardCellsCompact.filter(\.isSuccess).count
                )
            )
        }
        let aggregateDays = HabitBoardPresentationBuilder.aggregateDays(
            from: presentations,
            dayCount: min(5, rows.first?.boardCellsCompact.count ?? 0)
        )
        return aggregateDays.map { day in
            HabitBoardCell(
                date: day.date,
                state: day.completedCount > 0 ? .done(depth: min(day.completedCount, 8)) : .missed,
                isToday: day.isToday,
                isWeekend: Calendar.current.isDateInWeekend(day.date)
            )
        }
    }
}

struct HabitBoardScreen: View {
    @Environment(\.habitViewModelFactory) private var habitViewModelFactory
    enum PresentationStyle { case modal, pushed }

    /// Owned: a route rebuilds this screen on every redraw above it.
    @StateObject var viewModel: HabitBoardViewModel
    let presentationStyle: PresentationStyle
    let onManageHabits: () -> Void
    @State private var selectedHabitRow: HabitLibraryRow?
    @State private var amountEntry: HabitAmountEntryContext?
    @State var showsNewHabit = false
    @State private var containerWidth: CGFloat = 0
    @State private var mode: HabitBoardMode = .week
    @State private var grouping: HabitBoardGrouping = .timeOfDay
    @Namespace private var modeNamespace
    @Environment(\.dismiss) private var dismiss
    @Environment(\.lifeboardLayoutClass) private var layoutClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.lifeboardTokens) private var tokens

    var spacing: SemanticSpacingTokens { tokens.spacing }
    private var layoutMetrics: HabitBoardLayoutMetrics {
        HabitBoardLayoutMetrics.forContainerWidth(resolvedBoardWidth, dynamicTypeSize: dynamicTypeSize)
    }
    /// The card's width, read from the scroll container. Reading it from the
    /// card fed an overflowing board its own overflow.
    private var resolvedBoardWidth: CGFloat {
        containerWidth > 1 ? containerWidth - spacing.s16 * 2 : 320
    }

    init(
        viewModel: @autoclosure @escaping () -> HabitBoardViewModel, presentationStyle: PresentationStyle = .modal,
        onManageHabits: @escaping () -> Void
    ) {
        _viewModel = StateObject(wrappedValue: viewModel())
        self.presentationStyle = presentationStyle
        self.onManageHabits = onManageHabits
    }

    @ViewBuilder
    var body: some View {
        if presentationStyle == .modal {
            NavigationStack { content.toolbar { closeToolbar } }
        } else {
            content
        }
    }

    private var content: some View {
        board
            .habitLogReceipt($viewModel.logReceipt, clearsShell: presentationStyle == .pushed) { await viewModel.undo($0) }
            .sheet(isPresented: $showsNewHabit) {
                HabitBoardNewHabitSheet { created in
                    showsNewHabit = false
                    if created { viewModel.refresh() }
                }
            }
    }

    private var board: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing.s16) {
                lensBar
                    .enhancedStaggeredAppearance(index: 0)

                if viewModel.boardRows.isEmpty == false {
                    HabitBoardScoreHeader(score: viewModel.weekScore)
                        .enhancedStaggeredAppearance(index: 1)
                }

                // A failed log on a board that has rows used to say nothing:
                // the error state only replaced an empty board.
                if viewModel.errorMessage != nil, viewModel.boardRows.isEmpty == false {
                    HabitBoardInlineError(
                        onRetry: { viewModel.clearError(); viewModel.refresh() },
                        onDismiss: { viewModel.clearError() }
                    )
                }

                modeContent
                    .enhancedStaggeredAppearance(index: 2)

                HabitBoardPausedSection(habits: viewModel.pausedHabits) { selectedHabitRow = $0 }
            }
            .padding(.horizontal, spacing.s16)
            .padding(.top, spacing.s12)
            .padding(.bottom, spacing.s24)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
        .modifier(HabitBoardStreaks(viewModel: viewModel))
        .background(Color.lifeboard.bgCanvas)
        .accessibilityIdentifier(HabitBoardAccessibilityID.view)
        .navigationTitle("Habits")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: layoutMetrics) {
            viewModel.configureViewport(columnCount: layoutMetrics.visibleColumns, historySpan: layoutMetrics.historySpan)
            viewModel.loadIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: .homeHabitMutation)) { _ in
            if viewModel.hasLoadedOnce { viewModel.refresh() }
        }
        .onChange(of: mode) { _, newValue in
            if newValue == .graph { viewModel.loadGraphIfNeeded() }
        }
        .sheet(item: $selectedHabitRow) { row in
            HabitDetailScreen(
                viewModel: habitViewModelFactory.makeHabitDetailViewModel(row: row),
                onMutation: { viewModel.refresh() }
            )
        }
        .sheet(item: $amountEntry) { context in
            HabitAmountEntrySheet(context: context) { value in
                await viewModel.log(habitID: context.habitID, change: .set(value))
            }
        }
    }

    /// Day / Week / Graph lens picker plus the Group-by menu — the parity control
    /// row. Regular-glass chrome per DESIGN.md; group-by only applies to Day/Graph.
    private var lensBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: spacing.s8) {
                lensSelector
                Spacer(minLength: 0)
                groupMenu
            }
            VStack(alignment: .leading, spacing: spacing.s8) {
                ScrollView(.horizontal, showsIndicators: false) { lensSelector }
                groupMenu
            }
        }
        .lifeBoardMotion(.selection, value: mode)
    }

    private var lensSelector: some View {
        HabitBoardModeSelector(mode: $mode, namespace: modeNamespace, reduceMotion: reduceMotion)
    }

    @ViewBuilder
    private var groupMenu: some View {
        if mode != .week {
            HabitBoardGroupMenu(grouping: $grouping)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.92)))
        }
    }

    @ViewBuilder
    private var modeContent: some View {
        switch mode {
        case .week:
            boardSurface
        case .day:
            HabitBoardDayLens(
                sections: groupedSections(from: viewModel.currentRows),
                viewModel: viewModel,
                onSelect: selectHabit(_:),
                onEnterAmount: { amountEntry = $0 }
            )
        case .graph:
            HabitBoardGraphLens(
                sections: groupedSections(from: viewModel.graphRows),
                isLoading: viewModel.graphRows.isEmpty && viewModel.boardRows.isEmpty == false,
                onSelect: selectHabit(_:)
            )
        }
    }

    private func selectHabit(_ habitID: UUID) {
        if let libraryRow = viewModel.row(for: habitID) {
            PerformanceTrace.event("HabitDetailTapReceived")
            selectedHabitRow = libraryRow
        }
    }

    /// Partitions presentation rows into the active group-by buckets, preserving
    /// the view model's streak ordering inside each bucket.
    private func groupedSections(from rows: [HabitBoardRowPresentation]) -> [HabitBoardGroupedSection] {
        HabitBoardGroupedSection.build(
            rows: rows,
            grouping: grouping,
            libraryRow: { viewModel.libraryRow(for: $0) }
        )
    }

    @ToolbarContentBuilder
    private var closeToolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
    }

    private var boardSurface: some View {
        VStack(alignment: .leading, spacing: 0) {
            boardHeader

            Rectangle()
                .fill(Color.lifeboard.strokeHairline.opacity(0.16))
                .frame(height: 1)

            if (viewModel.isLoading || viewModel.hasLoadedOnce == false) && viewModel.boardRows.isEmpty {
                boardLoadingState
            } else if let errorMessage = viewModel.errorMessage, viewModel.boardRows.isEmpty {
                boardErrorState(message: errorMessage)
            } else if viewModel.boardRows.isEmpty {
                boardEmptyState
            } else {
                boardMatrix

                Rectangle()
                    .fill(Color.lifeboard.strokeHairline.opacity(0.16))
                    .frame(height: 1)

                HabitBoardLegend()
                    .padding(.horizontal, spacing.s16)
                    .padding(.vertical, spacing.s12)
            }
        }
        .background(HabitBoardFlatSurfaceBackground(cornerRadius: 24))
    }

    private func boardPagerButton(
        systemName: String,
        accessibilityIdentifier: String,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            withAnimation(MotionProfile.localState.animation(reduceMotion: reduceMotion)) {
                action()
            }
        } label: {
            Image(systemName: systemName)
                .lifeboardFont(.meta)
                .foregroundStyle(Color.lifeboard.textPrimary)
                .frame(width: 44, height: 44)
                .background(Color.lifeboard.surfacePrimary.opacity(0.98))
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.lifeboard.strokeHairline.opacity(0.55), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityIdentifier)
        .accessibilityLabel(accessibilityLabel)
    }
}

extension HabitBoardScreen {
    private var boardHeader: some View {
        HStack(alignment: .center, spacing: spacing.s12) {
            boardPagerButton(
                systemName: "chevron.left",
                accessibilityIdentifier: HabitBoardAccessibilityID.previousWindow,
                accessibilityLabel: String(localized: "Previous \(viewModel.viewportColumnCount) days")
            ) {
                viewModel.moveWindow(byDays: -viewModel.viewportColumnCount)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(rangeTitle)
                    .font(.lifeboard(.bodyStrong))
                    .foregroundStyle(Color.lifeboard.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)
                    .accessibilityIdentifier(HabitBoardAccessibilityID.rangeTitle)

                Text("\(viewModel.viewportColumnCount) days")
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color.lifeboard.textSecondary)
                    .lineLimit(1)
                    .accessibilityIdentifier(HabitBoardAccessibilityID.rangeSubtitle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            boardPagerButton(
                systemName: "chevron.right",
                accessibilityIdentifier: HabitBoardAccessibilityID.nextWindow,
                accessibilityLabel: String(localized: "Next \(viewModel.viewportColumnCount) days")
            ) {
                viewModel.moveWindow(byDays: viewModel.viewportColumnCount)
            }
            .disabled(viewModel.canMoveForward == false)
            .opacity(viewModel.canMoveForward ? 1 : 0.4)
        }
        .padding(.horizontal, spacing.s16)
        .padding(.vertical, spacing.s12)
    }

    private var boardMatrix: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HabitBoardPinnedColumnHeader(layoutMetrics: layoutMetrics)

                Divider()
                    .overlay(Color.lifeboard.strokeHairline.opacity(0.12))

                LazyVStack(spacing: 0) {
                    ForEach(viewModel.boardRows) { row in
                        HabitBoardPinnedRowView(
                            row: row,
                            layoutMetrics: layoutMetrics,
                            onSelect: {
                                if let libraryRow = viewModel.row(for: row.habitID) {
                                    PerformanceTrace.event("HabitDetailTapReceived")
                                    selectedHabitRow = libraryRow
                                }
                            }
                        )

                        Divider()
                            .overlay(Color.lifeboard.strokeHairline.opacity(0.1))
                    }
                }
            }
            .background(Color.lifeboard.surfaceSecondary.opacity(0.16))
            .frame(width: layoutMetrics.pinnedRailWidth, alignment: .leading)

            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    HabitBoardDayHeaderRow(days: viewModel.aggregateDays, layoutMetrics: layoutMetrics)

                    Divider()
                        .overlay(Color.lifeboard.strokeHairline.opacity(0.12))

                    LazyVStack(spacing: 0) {
                        ForEach(viewModel.boardRows) { row in
                            HabitBoardMatrixRowView(
                                row: row,
                                layoutMetrics: layoutMetrics,
                                isSmallToday: viewModel.ringModel(for: row).isSmallToday
                            )

                            Divider()
                                .overlay(Color.lifeboard.strokeHairline.opacity(0.1))
                        }
                    }
                }
                .frame(
                    minWidth: max(layoutMetrics.gridViewportWidth, layoutMetrics.contentWidth(dayCount: viewModel.aggregateDays.count)),
                    alignment: .leading
                )
            }
            .frame(width: layoutMetrics.gridViewportWidth, alignment: .leading)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        .padding(layoutMetrics.boardPadding)
    }

    private var rangeTitle: String {
        guard let start = viewModel.aggregateDays.first?.date,
              let end = viewModel.aggregateDays.last?.date else {
            return String(localized: "Last \(viewModel.viewportColumnCount) days")
        }
        return HabitBoardRangeTitle.text(from: start, to: end, now: Date(), calendar: .current, locale: .current)
    }
}

private struct HabitBoardPinnedRowView: View {
    let row: HabitBoardRowPresentation
    let layoutMetrics: HabitBoardLayoutMetrics
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(alignment: .center, spacing: layoutMetrics.iconToTextSpacing) {
                Image(systemName: row.iconSymbolName)
                    .lifeboardFont(.buttonSmall)
                    .foregroundStyle(HabitEverydayPalette.familyPreview(row.colorFamily))
                    .frame(width: layoutMetrics.iconSlotWidth, height: layoutMetrics.rowHeight, alignment: .center)

                Text(row.title)
                    .font(.lifeboard(.caption1).weight(.medium))
                    .foregroundStyle(Color.lifeboard.textPrimary)
                    // As many lines as the row is tall.
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, maxHeight: layoutMetrics.rowHeight, alignment: .leading)
                    .accessibilityIdentifier(HabitBoardAccessibilityID.pinnedTitle(row.habitID))
            }
            .frame(width: layoutMetrics.leadingRailWidth, alignment: .leading)
            .frame(minHeight: layoutMetrics.rowHeight, alignment: .center)
            .padding(.leading, 2)
            .padding(.trailing, layoutMetrics.railTrailingPadding)
            .overlay(alignment: .trailing) {
                Rectangle()
                    .fill(Color.lifeboard.strokeHairline.opacity(0.16))
                    .frame(width: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Button(action: onSelect) {
                Text(row.title)
            }
            .accessibilityIdentifier(HabitBoardAccessibilityID.row(row.habitID))
            .accessibilityLabel(row.title)
            .accessibilityHint("Opens habit")
        }
    }
}

private struct HabitBoardPinnedColumnHeader: View {
    let layoutMetrics: HabitBoardLayoutMetrics

    var body: some View {
        ZStack {
            Text("Habits")
                .font(.lifeboard(.support).weight(.semibold))
                .foregroundStyle(Color.lifeboard.textSecondary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(width: layoutMetrics.leadingRailWidth, height: layoutMetrics.headerHeight, alignment: .center)
        .padding(.trailing, layoutMetrics.railTrailingPadding)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Color.lifeboard.strokeHairline.opacity(0.16))
                .frame(width: 1)
        }
        .accessibilityIdentifier(HabitBoardAccessibilityID.pinnedHeader)
    }
}

private struct HabitBoardDayHeaderRow: View {
    let days: [HabitBoardAggregateDay]
    let layoutMetrics: HabitBoardLayoutMetrics

    var body: some View {
        HStack(spacing: layoutMetrics.cellGap) {
            ForEach(Array(days.enumerated()), id: \.element.date) { index, day in
                HabitBoardHeaderDayCell(
                    day: day,
                    showsMonthMarker: index == 0 || !Calendar.current.isDate(day.date, equalTo: days[index - 1].date, toGranularity: .month),
                    layoutMetrics: layoutMetrics
                )
            }
        }
        .frame(height: layoutMetrics.headerHeight, alignment: .bottom)
    }
}

private struct HabitBoardHeaderDayCell: View {
    let day: HabitBoardAggregateDay
    let showsMonthMarker: Bool
    let layoutMetrics: HabitBoardLayoutMetrics
    @Environment(\.colorScheme) private var colorScheme

    private var weekdayLabel: String {
        let symbol = day.date.formatted(.dateTime.weekday(layoutMetrics.showsFullWeekday ? .abbreviated : .wide))
        // The formatter already returns the locale's own casing. Forcing upper
        // case was hierarchy-by-shouting, and in several locales it is simply
        // wrong.
        if layoutMetrics.usesCompressedWeekday {
            return String(symbol.prefix(1))
        }
        return layoutMetrics.showsFullWeekday ? symbol : String(symbol.prefix(3))
    }

    var body: some View {
        VStack(spacing: 3) {
            monthMarker
                .frame(maxWidth: .infinity, alignment: .center)

            Text(day.date.formatted(.dateTime.day()))
                .fontWeight(.semibold)
                .monospacedDigit()
                .lifeboardFont(.title3)
                .lineLimit(1)
                .foregroundStyle(day.isToday ? HabitEverydayPalette.todayStroke(colorScheme: colorScheme) : Color.lifeboard.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 28)
                .background(todayBackground)

            Text(weekdayLabel)
                .fontWeight(.semibold)
                .lifeboardFont(.caption1)
                .foregroundStyle(day.isToday ? Color.lifeboard.textPrimary : Color.lifeboard.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        // A seventh of a phone is all a day has, so its text stops growing
        // where the column does. VoiceOver still reads the full date.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        // Inside the row's height: padding added outside it pushed the month
        // above the scroll view, which clipped it.
        .padding(.bottom, 8)
        .frame(width: layoutMetrics.dayColumnWidth, height: layoutMetrics.headerHeight, alignment: .bottom)
        .background(headerBackground)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier(HabitBoardAccessibilityID.dayHeader(day.date))
        .accessibilityLabel(day.date.formatted(date: .complete, time: .omitted))
        .accessibilityValue(day.isToday ? "Today" : "")
    }

    @ViewBuilder
    private var todayBackground: some View {
        if day.isToday {
            RoundedRectangle(cornerRadius: Radius.compact, style: .continuous)
                .fill(HabitEverydayPalette.todayHalo(colorScheme: colorScheme))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.compact, style: .continuous)
                        .stroke(HabitEverydayPalette.todayStroke(colorScheme: colorScheme), lineWidth: 1.4)
                )
                .padding(.horizontal, 1)
        } else {
            Color.clear
        }
    }

    private var headerBackground: some View {
        RoundedRectangle(cornerRadius: layoutMetrics.cellCornerRadius, style: .continuous)
            .fill(day.isToday ? Color.lifeboard.surfaceSecondary.opacity(0.42) : (Calendar.current.isDateInWeekend(day.date) ? Color.lifeboard.surfaceSecondary.opacity(0.3) : Color.clear))
    }

    @ViewBuilder
    private var monthMarker: some View {
        if showsMonthMarker {
            Text(day.date.formatted(.dateTime.month(.abbreviated)))
                .fontWeight(.semibold)
                .lifeboardFont(.caption1)
                .foregroundStyle(Color.lifeboard.textSecondary)
                .lineLimit(1)
        } else {
            Color.clear
                .frame(height: 13)
        }
    }
}

struct HabitStatBadgeView: View {
    let value: String
    let family: HabitColorFamily
    let highlighted: Bool

    var body: some View {
        Group {
            if highlighted {
                Text(value)
                    .font(.lifeboard(.caption1).weight(.semibold))
                    .foregroundStyle(HabitEverydayPalette.familyPreview(family))
                    .frame(width: 28, height: 28)
                    .background(Color.lifeboard.surfacePrimary.opacity(0.94))
                    .overlay(
                        Circle()
                            .stroke(HabitEverydayPalette.familyPreview(family), lineWidth: 2)
                    )
                    .clipShape(Circle())
            } else {
                Text(value)
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color.lifeboard.textSecondary)
                    .frame(minWidth: 28, alignment: .leading)
            }
        }
    }
}

struct HabitBoardFlatSurfaceBackground: View {
    let cornerRadius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.lifeboard.surfacePrimary)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.lifeboard.strokeHairline.opacity(0.2), lineWidth: 1)
            )
    }
}

private struct HabitBoardSurfaceBackground: View {
    let cornerRadius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.lifeboard.surfacePrimary.opacity(0.96))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.lifeboard.strokeHairline.opacity(0.58), lineWidth: 1)
            )
    }
}

enum HabitEverydayPalette {
    static func depthColor(for family: HabitColorFamily, depth: Int, colorScheme: ColorScheme) -> Color {
        let index = max(0, min(depth - 1, 7))
        let hex = (colorScheme == .dark ? darkRamps : lightRamps)[family]?[index] ?? family.canonicalHex
        return Color(uiColor: UIColor(lifeboardHex: hex))
    }

    static func familyPreview(_ family: HabitColorFamily) -> Color {
        Color(uiColor: UIColor(lifeboardHex: lightRamps[family]?[4] ?? family.canonicalHex))
    }

    /// Today is marked with the focus ring — the app's "this one" color —
    /// rather than Eva's violet; green stays reserved for completion.
    static func todayStroke(colorScheme _: ColorScheme) -> Color {
        Color(SemanticColorTokens.foundationFocusRing)
    }

    static func todayHalo(colorScheme: ColorScheme) -> Color {
        todayStroke(colorScheme: colorScheme).opacity(colorScheme == .dark ? 0.28 : 0.18)
    }

    private static let lightRamps: [HabitColorFamily: [String]] = [
        .green: ["#B6E59F", "#8EEA5D", "#63DF2E", "#43C618", "#30A511", "#247E0D", "#1A620A", "#124807"],
        .blue: ["#CBEAFF", "#95DAFF", "#62C3FF", "#3EA5FF", "#287FFF", "#1E5EEA", "#1641C7", "#102DA5"],
        .orange: ["#F7E8A5", "#F8D65B", "#F7BF2B", "#F4A70F", "#E98A08", "#D96A05", "#BC5304", "#984103"],
        .coral: ["#F7C9BE", "#F2A08D", "#EA7A66", "#DE6250", "#CA5342", "#B04638", "#973B2F", "#7C3027"],
        .purple: ["#E2C8EC", "#D09EE3", "#BB79D6", "#A250C2", "#892FAE", "#701E92", "#5A1377", "#450D5D"],
        .teal: ["#CFEDEC", "#9DDFDD", "#72CBCA", "#51B7B7", "#3A9EA0", "#2D8285", "#22686A", "#194F51"],
        .gray: ["#EDEDED", "#DADADA", "#C6C6C6", "#AEAEAE", "#939393", "#787878", "#616161", "#4D4D4D"]
    ]

    private static let darkRamps: [HabitColorFamily: [String]] = [
        .green: ["#89D962", "#76D64E", "#63C93F", "#52B530", "#429B24", "#347B1B", "#295F16", "#214B11"],
        .blue: ["#8ECFFF", "#6ABEFF", "#4DA7FF", "#3A8EFF", "#2C74F0", "#275DCE", "#2149AC", "#1A387F"],
        .orange: ["#F5CF74", "#F0B64B", "#E59E30", "#DA850F", "#C56E09", "#A95A07", "#8A4A07", "#703D06"],
        .coral: ["#F0A692", "#E2836D", "#D56E57", "#C35A48", "#AD493A", "#913B2F", "#763026", "#5F261E"],
        .purple: ["#CFAAE0", "#BB8AD2", "#A56BC1", "#8F4DAD", "#783696", "#60277A", "#4B1E5E", "#391747"],
        .teal: ["#9ED6D2", "#7DC8C4", "#62B7B2", "#4DA3A0", "#3B8E8A", "#2F7471", "#245957", "#1C4644"],
        .gray: ["#C2C2C2", "#AFAFAF", "#9A9A9A", "#868686", "#727272", "#626262", "#545454", "#474747"]
    ]
}

private extension HabitBoardCell {
    var isSuccess: Bool {
        if case .done = state {
            return true
        }
        return false
    }
}

private extension Date {
    var habitBoardAccessibilityStamp: String {
        HabitBoardDateFormatter.accessibilityStamp.string(from: self)
    }
}

private enum HabitBoardDateFormatter {
    static let accessibilityStamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = Calendar.current.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

// MARK: - Lens bar controls

/// Segmented Day / Week / Graph selector with a matched-geometry selection pill.
private struct HabitBoardModeSelector: View {
    @Binding var mode: HabitBoardMode
    let namespace: Namespace.ID
    let reduceMotion: Bool

    var body: some View {
        HStack(spacing: 4) {
            ForEach(HabitBoardMode.allCases) { candidate in
                let isSelected = candidate == mode
                Button {
                    guard candidate != mode else { return }
                    HabitBoardHaptics.selection()
                    mode = candidate
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: candidate.symbolName)
                            .font(.lifeboard(.caption1).weight(.semibold))
                        Text(candidate.title)
                            .font(.lifeboard(.caption1).weight(.semibold))
                    }
                    // A lens name is one word and stays on one line.
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(isSelected ? Color.lifeboard.textPrimary : Color.lifeboard.textSecondary)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 44)
                    .background {
                        if isSelected {
                            Capsule(style: .continuous)
                                .fill(Color.lifeboard.surfacePrimary)
                                .overlay(Capsule(style: .continuous).stroke(Color.lifeboard.strokeHairline.opacity(0.55), lineWidth: 1))
                                .matchedGeometryEffect(id: "habitModePill", in: namespace)
                        }
                    }
                    .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(candidate.title)
                .accessibilityValue(isSelected ? "Selected" : "")
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                .accessibilityIdentifier("habitBoard.lens.\(candidate.rawValue)")
            }
        }
        .padding(3)
        .background(
            Capsule(style: .continuous)
                .fill(Color.lifeboard.surfaceSecondary.opacity(0.35))
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("View")
    }
}

/// Group-by menu (regular-glass chrome) for the Day and Graph lenses.
private struct HabitBoardGroupMenu: View {
    @Binding var grouping: HabitBoardGrouping

    var body: some View {
        Menu {
            Picker("Group by", selection: $grouping) {
                ForEach(HabitBoardGrouping.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.lifeboard(.caption1).weight(.semibold))
                Text(grouping.title)
                    .font(.lifeboard(.caption1).weight(.semibold))
                    .lineLimit(1)
            }
            .fixedSize()
            .foregroundStyle(Color.lifeboard.textPrimary)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.lifeboard.surfacePrimary)
                    .overlay(Capsule(style: .continuous).stroke(Color.lifeboard.strokeHairline.opacity(0.55), lineWidth: 1))
            )
        }
        .accessibilityLabel("Group habits by")
        .accessibilityValue(grouping.title)
    }
}

// MARK: - Rolling score header

/// A calm "this week" ring: days done over days due, and no percentage when
/// nothing was due.
private struct HabitBoardScoreHeader: View {
    let score: HabitBoardWeekScore
    @Environment(\.lifeboardLayoutClass) private var layoutClass
    @Environment(\.lifeboardTokens) private var tokens

    private var spacing: SemanticSpacingTokens { tokens.spacing }

    private var hasSignal: Bool { score.due > 0 }

    var body: some View {
        HStack(spacing: spacing.s16) {
            ZStack {
                Circle()
                    .stroke(Color.lifeboard.surfaceSecondary.opacity(0.5), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: score.fraction)
                    .stroke(
                        hasSignal ? ClayColorTokens.role(.routine).deep : Color.lifeboard.textTertiary,
                        style: StrokeStyle(lineWidth: 6, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                Text(score.percent.map { "\($0)%" } ?? "–")
                    .font(.lifeboard(.caption1).weight(.bold))
                    .foregroundStyle(Color.lifeboard.textPrimary)
            }
            .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 2) {
                Text(score.title)
                    .font(.lifeboard(.bodyStrong))
                    .foregroundStyle(Color.lifeboard.textPrimary)
                Text(score.text)
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color.lifeboard.textSecondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)
        }
        .padding(spacing.s16)
        .background(HabitBoardFlatSurfaceBackground(cornerRadius: 20))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(score.accessibilityText)
    }
}

/// Says a log did not save, on a board that still has rows to show.
private struct HabitBoardInlineError: View {
    let onRetry: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(Color.lifeboard.statusDanger)
                .accessibilityHidden(true)
            Text("Couldn’t save. Try again.")
                .font(.lifeboard(.support))
                .foregroundStyle(Color.lifeboard.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Try again", action: onRetry)
                .font(.lifeboard(.buttonSmall))
                .minimumHitTarget()
            Button("Dismiss", systemImage: "xmark", action: onDismiss)
                .labelStyle(.iconOnly)
                .minimumHitTarget()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("habitBoard.inlineError")
    }
}

// MARK: - Haptics

private enum HabitBoardHaptics {
    @MainActor
    static func selection() {
        #if os(iOS)
        Haptic.pick.play()
        #endif
    }
}

import SwiftUI
import UIKit

struct PlanWeekSection: View {
    let store: PlanStore
    @Binding var lens: PlanLens
    @FocusState.Binding var focusedWeekTaskID: UUID?
    let onOpenTask: (UUID) -> Void
    let onOpenWeeklyPlanner: () -> Void
    let onOpenWeeklyReview: () -> Void
    /// The backlog is on screen beside the week, whose board then takes two
    /// rows: every day stays in view to drop on.
    var isBesideBacklog = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var boardWidth: CGFloat = 0

    /// Seven 120-point columns and six 12-point gaps.
    private static let minimumFlexibleBoardWidth: CGFloat = 7 * 120 + 6 * 12
    /// Titles a day column shows before "+N more": enough to read the day's
    /// shape without letting one heavy day stretch the whole board.
    private static let columnTaskLimit = 5

    private var usesSevenDayBoard: Bool {
        horizontalSizeClass == .regular && dynamicTypeSize.isAccessibilitySize == false && voiceOverEnabled == false
    }

    /// True only when the board's flexible columns are on screen, since only
    /// they list each day's tasks. `boardWidth` is last measured while the
    /// board was mounted, so it is gated on the board being in use at all.
    private var showsTasksInColumns: Bool {
        usesSevenDayBoard && (isBesideBacklog || boardWidth >= Self.minimumFlexibleBoardWidth)
    }

    var body: some View {
        @Bindable var observed = store
        // The parent's `LazyVStack(spacing: 16)` no longer applies to these
        // children once they live inside a struct, so the spacing is restated
        // here or the section silently tightens.
        VStack(spacing: 16) {
            if store.isLoading && store.weekSnapshot == nil {
                StatusSurface(
                    state: .loading,
                    title: String(localized: "Loading…"),
                    message: ""
                )
            } else if let errorMessage = store.errorMessage, store.weekSnapshot == nil {
                StatusSurface(
                    state: .recoverableError,
                    title: String(localized: "Couldn’t load week"),
                    message: errorMessage,
                    actionTitle: String(localized: "Try again"),
                    action: { Task { await store.load() } }
                )
            } else if let snapshot = store.weekSnapshot {
                WeeklyDoorCard(onReview: onOpenWeeklyReview, onPlan: onOpenWeeklyPlanner)
                PlanReceiptRow(store: store, identifier: "plan.week.receipt")
                if usesSevenDayBoard {
                    // Seven stable day columns that share the width they are
                    // given. A fixed 176 each needed 1300 points, so every iPad
                    // but a 13-inch in landscape scrolled the week sideways
                    // with the indicator hidden. Below 7 × 120 it still scrolls.
                    Group {
                        if isBesideBacklog {
                            twoRowBoard(snapshot.days)
                        } else if showsTasksInColumns {
                            HStack(alignment: .top, spacing: 12) {
                                ForEach(snapshot.days) { dayColumn($0) }
                            }
                            .padding(.vertical, 4)
                        } else {
                            ScrollView(.horizontal) {
                                HStack(alignment: .top, spacing: 12) {
                                    ForEach(snapshot.days) { day in
                                        dayCard(day)
                                            .frame(width: 176)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .scrollIndicators(.automatic)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boardWidth = $0 }
                    .accessibilityIdentifier("plan.week.sevenDayBoard")
                } else {
                    PlanWeekDayList(
                        store: store,
                        snapshot: snapshot,
                        focusedWeekTaskID: $focusedWeekTaskID,
                        onOpenDay: open,
                        onOpenTask: onOpenTask
                    )
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("plan.week.compactList")
                }
                // The columns already list and move these tasks, and so does the
                // day list. The scrolling board's cards carry only the load, so
                // it keeps a list of its own.
                if usesSevenDayBoard, showsTasksInColumns == false {
                    ForEach(snapshot.days) { day in
                        let tasks = PlanWeekLayout.ordered(store.plannedTasks(on: day.day), on: day.day)
                        if tasks.isEmpty == false {
                            PlanSectionHeader(PlanSectionCopy.shortDayTitle(day.day), systemImage: "calendar", count: tasks.count)
                            ForEach(tasks) { task in
                                PlanWeekTaskRow(
                                    store: store,
                                    task: task,
                                    day: day.day,
                                    focusedWeekTaskID: $focusedWeekTaskID,
                                    onOpenTask: onOpenTask
                                )
                            }
                        }
                    }
                }
                if snapshot.unplannedTasks.isEmpty == false { withoutADay(snapshot.unplannedTasks.count) }
            }
        }
        .animation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion), value: store.receipt)
        .sheet(item: $observed.weekMoveQuestion) { question in
            PresentationScaffold(mode: .utility, readableWidth: 520) {
                MoveSheet(taskIDs: [question.taskID], initialQuestion: question, onMoved: { result in
                    store.adoptMove(result)
                    Task { await store.load() }
                }, onClose: { store.weekMoveQuestion = nil })
            }
            .presentationDetents([.medium, .large])
        }
        // Today counts from now, so the week is counted when it is shown.
        .task { await store.load() }
    }

    private func twoRowBoard(_ days: [PlanWeekDaySummary]) -> some View {
        VStack(spacing: 16) {
            ForEach(PlanPaneLayout.boardRows(days), id: \.first?.id) { row in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(row) { dayColumn($0) }
                    // The short row keeps the full row's column width.
                    ForEach(row.count..<PlanPaneLayout.boardColumns, id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    /// Each day's work sits in its own column, so the week reads as a board and
    /// a task moves by dragging it to another day.
    private func dayColumn(_ day: PlanWeekDaySummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            dayCard(day)
            dayColumnTasks(day)
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func open(_ day: PlanningDay) {
        lens = .day
        Task { await store.select(day: day) }
    }

    /// The week's closing row: work with no day, waiting in the Backlog.
    private func withoutADay(_ count: Int) -> some View {
        Button {
            Haptic.pick.play()
            lens = .backlog
        } label: {
            HStack(spacing: 8) {
                Text("Without a day")
                    .lifeboardFont(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: "\(count)")
                    .lifeboardFont(.support)
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .lifeboardFont(.caption2)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .lifeBoardClaySurface(.resting, cornerRadius: Radius.card)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens Backlog")
        .accessibilityIdentifier("plan.week.openBacklog")
    }

    private func dayCard(_ day: PlanWeekDaySummary) -> some View {
        Button {
            lens = .day
            Task { await store.select(day: day.day) }
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(PlanSectionCopy.shortDayTitle(day.day)).font(.headline)
                    Spacer()
                    if day.mustDoCount > 0 {
                        Label("\(day.mustDoCount)", systemImage: "exclamationmark.circle.fill")
                            .font(.caption.weight(.semibold))
                    }
                }
                ProgressView(value: PlanSectionCopy.loadFraction(day.capacity))
                    .tint(PlanSectionCopy.loadColor(day.capacity))
                VStack(alignment: .leading, spacing: 4) {
                    Text(PlanSectionCopy.loadLabel(day.capacity)).lineLimit(2)
                    // A day with nothing due says nothing, rather than "0 due".
                    if day.deadlineCount > 0 {
                        Text("\(day.deadlineCount) due")
                    }
                }
                .font(.caption)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            .frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
            .foundationClayCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .dropDestination(for: String.self) { values, _ in
            moveDroppedTask(values, to: day)
        } isTargeted: { _ in }
        .accessibilityLabel(
            "\(PlanSectionCopy.shortDayTitle(day.day)), \(PlanSectionCopy.loadLabel(day.capacity))"
                + (day.deadlineCount > 0 ? ", \(day.deadlineCount) due" : "")
        )
        .accessibilityHint("Opens the day")
        .accessibilityIdentifier("plan.week.\(day.day.year)-\(day.day.month)-\(day.day.day)")
    }

    private func moveDroppedTask(_ values: [String], to day: PlanWeekDaySummary) -> Bool {
        guard let taskID = values.lazy.compactMap(UUID.init(uuidString:)).first,
              let task = store.task(for: taskID), task.dependenciesReady else { return false }
        Task { await store.move(task, to: day.day) }
        return true
    }

    /// The day's planned tasks under its card in the seven-column board. The
    /// titles sit outside the card's button so each one opens its own task
    /// rather than the day.
    @ViewBuilder
    private func dayColumnTasks(_ day: PlanWeekDaySummary) -> some View {
        let tasks = store.plannedTasks(on: day.day)
        if !tasks.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(tasks.prefix(Self.columnTaskLimit)) { task in
                    columnTaskButton(task)
                }
                if tasks.count > Self.columnTaskLimit {
                    // The overflow opens the day, where every task is listed;
                    // the separate week list is hidden while columns show.
                    Button {
                        lens = .day
                        Task { await store.select(day: day.day) }
                    } label: {
                        Text("+\(tasks.count - Self.columnTaskLimit) more")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hoverEffect(.highlight)
                    .accessibilityHint("Opens the day")
                    .accessibilityIdentifier("plan.week.column.more.\(day.day.year)-\(day.day.month)-\(day.day.day)")
                }
            }
            .padding(.horizontal, 4)
            // Dropping onto a column's list moves the task as the card does,
            // so a long column is a target along its whole height.
            .dropDestination(for: String.self) { values, _ in
                moveDroppedTask(values, to: day)
            } isTargeted: { _ in }
        }
    }

    private func columnTaskButton(_ task: PlanningTaskSummary) -> some View {
        Button {
            onOpenTask(task.id)
        } label: {
            Text(task.title)
                .font(.caption)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .draggable(task.id.uuidString)
        .contextMenu { PlanMoveButton(taskIDs: [task.id]) }
        // The hidden week list carried keyboard redistribution; the column
        // title keeps it so a hardware keyboard can still move work by a day.
        .focusable()
        .focused($focusedWeekTaskID, equals: task.id)
        .onKeyPress(.leftArrow) {
            moveTask(task, by: -1)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            moveTask(task, by: 1)
            return .handled
        }
        .accessibilityAction(named: "1 day earlier") { moveTask(task, by: -1) }
        .accessibilityAction(named: "1 day later") { moveTask(task, by: 1) }
        .accessibilityHint("Opens the task")
        .accessibilityIdentifier("plan.week.column.task.\(task.id.uuidString)")
        .lifeBoardTransitionSource("route.task.\(task.id.uuidString)")
    }

    private func moveTask(_ task: PlanningTaskSummary, by offset: Int) {
        guard let day = task.metadata.planningDay,
              let moved = PlanSectionCopy.shifted(day, by: offset) else { return }
        Task { await store.move(task, to: moved, asShift: true) }
    }
}

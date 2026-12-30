import SwiftUI

/// The week on iPhone: one section per day from today on, each with one fact
/// and its tasks. Days already gone fold into one counted row.
struct PlanWeekDayList: View {
    let store: PlanStore
    let snapshot: PlanWeekSnapshot
    @FocusState.Binding var focusedWeekTaskID: UUID?
    let onOpenDay: (PlanningDay) -> Void
    let onOpenTask: (UUID) -> Void

    var body: some View {
        let today = PlanningDay(date: Date())
        let days = PlanWeekLayout.split(snapshot.days, today: today)
        VStack(spacing: 12) {
            ForEach(days.shown) { day in section(day, today: today) }
            if days.earlier.isEmpty == false {
                CountedDisclosureRow(
                    title: String(localized: "Earlier this week"),
                    count: days.earlier.count,
                    storageKey: "lifeboard.plan.week.earlier.v1",
                    isExpandedByDefault: false
                ) {
                    ForEach(days.earlier) { day in section(day, today: today) }
                        .padding(.bottom, 12)
                }
                .padding(.horizontal, 16)
                .lifeBoardClaySurface(.resting, cornerRadius: Radius.card)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("plan.week.earlier")
            }
        }
    }

    private func section(_ day: PlanWeekDaySummary, today: PlanningDay) -> some View {
        PlanWeekDaySection(
            store: store,
            day: day,
            today: today,
            focusedWeekTaskID: $focusedWeekTaskID,
            onOpenDay: onOpenDay,
            onOpenTask: onOpenTask
        )
    }
}

private struct PlanWeekDaySection: View {
    let store: PlanStore
    let day: PlanWeekDaySummary
    let today: PlanningDay
    @FocusState.Binding var focusedWeekTaskID: UUID?
    let onOpenDay: (PlanningDay) -> Void
    let onOpenTask: (UUID) -> Void

    private var isToday: Bool { day.day.isSameDay(as: today) }
    private var isPast: Bool { isToday == false && day.day < today }

    var body: some View {
        let tasks = PlanWeekLayout.ordered(store.plannedTasks(on: day.day), on: day.day)
        VStack(alignment: .leading, spacing: 0) {
            header(taskCount: tasks.count)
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
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(SemanticColorTokens.foundationSurfaceRecessed),
            in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
        )
        .dropDestination(for: String.self) { values, _ in drop(values) } isTargeted: { _ in }
    }

    private func header(taskCount: Int) -> some View {
        let fact = dayFact(taskCount: taskCount)
        let date = PlanSectionCopy.shortDayTitle(day.day)
        return Button {
            Haptic.pick.play()
            onOpenDay(day.day)
        } label: {
            AdaptiveStack(alignment: .firstTextBaseline, spacing: 8, stackedSpacing: 4) {
                Text(isToday ? String(localized: "Today") : date)
                    .lifeboardFont(.headline)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                if isToday {
                    Text(date)
                        .lifeboardFont(.support)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
                Spacer(minLength: 8)
                if let fact {
                    Text(fact)
                        .lifeboardFont(.support)
                        .monospacedDigit()
                        .foregroundStyle(Color(day.capacity.overloadDuration > 0
                            ? SemanticColorTokens.inkPrimary
                            : SemanticColorTokens.inkSecondary))
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel([isToday ? String(localized: "Today") : nil, date, fact].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Opens the day")
        .accessibilityIdentifier("plan.week.\(day.day.year)-\(day.day.month)-\(day.day.day)")
    }

    /// Room ahead for days still to come. "4 hr open" says nothing true about
    /// a day that is over, so a past day counts what is still open on it.
    private func dayFact(taskCount: Int) -> String? {
        guard isPast else { return PlanCapacityCopy.openLabel(day.capacity) }
        guard taskCount > 0 else { return nil }
        return taskCount == 1 ? String(localized: "1 task") : String(localized: "\(taskCount) tasks")
    }

    private func drop(_ values: [String]) -> Bool {
        guard let id = values.lazy.compactMap(UUID.init(uuidString:)).first,
              let task = store.task(for: id), task.dependenciesReady else { return false }
        Task { await store.move(task, to: day.day) }
        return true
    }
}

/// One task on one day of the week: complete it, open it, or move it to
/// another day of the week.
struct PlanWeekTaskRow: View {
    let store: PlanStore
    let task: PlanningTaskSummary
    let day: PlanningDay
    @FocusState.Binding var focusedWeekTaskID: UUID?
    let onOpenTask: (UUID) -> Void
    @Environment(\.homeStartFocus) private var startFocusNow

    var body: some View {
        HStack(spacing: 4) {
            if V2FeatureFlags.lifeBoardDailyLoopV1Enabled {
                CompletionControl(
                    isComplete: false,
                    title: task.title,
                    isEnabled: task.dependenciesReady,
                    onCommit: { _ in await store.setCompletion(task, to: true) }
                )
                // Its mark, not its target, lines up with the day's name.
                .padding(.leading, -12)
            }
            Button {
                onOpenTask(task.id)
            } label: {
                AdaptiveStack(spacing: 8, stackedSpacing: 4) {
                    Text(task.title)
                        .lifeboardFont(.body)
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(timeText)
                        .lifeboardFont(.support)
                        .monospacedDigit()
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .fixedSize()
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .draggable(task.id.uuidString)
                .contextMenu { actions }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("plan.week.task.\(task.id.uuidString)")
            .accessibilityHint("Opens the task")
            Menu {
                actions
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Actions for \(task.title)")
            .accessibilityIdentifier("plan.weekTaskMenu.\(task.id.uuidString)")
        }
        .hoverEffect(.highlight)
        .focusable()
        .focused($focusedWeekTaskID, equals: task.id)
        .accessibilityAction(named: "1 day earlier") { shift(by: -1) }
        .accessibilityAction(named: "1 day later") { shift(by: 1) }
        .onKeyPress(.leftArrow) {
            shift(by: -1)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            shift(by: 1)
            return .handled
        }
        .lifeBoardTransitionSource("route.task.\(task.id.uuidString)")
    }

    private var timeText: String {
        PlanWeekLayout.time(of: task, on: day).map(PlanSectionCopy.time) ?? String(localized: "Anytime")
    }

    @ViewBuilder
    private var actions: some View {
        if let startFocusNow {
            Button("Start focus", systemImage: "timer") {
                Task { _ = await startFocusNow.start(task.id, PlanQuickFocus.hint(for: task)) }
            }
        }
        PlanMoveButton(taskIDs: [task.id])
    }

    private func move(to day: PlanningDay) {
        Task { await store.move(task, to: day, asShift: true) }
    }

    private func shift(by offset: Int) {
        guard let moved = PlanSectionCopy.shifted(day, by: offset) else { return }
        move(to: moved)
    }
}

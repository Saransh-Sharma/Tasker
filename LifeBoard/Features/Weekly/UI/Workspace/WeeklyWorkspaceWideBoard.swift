import SwiftUI

// MARK: - Wide week board

struct WeeklyWorkspaceWideBoard: View {
    let store: PlanStore
    let meetingOverrides: [String: WeeklyMeetingIntent]
    let pendingPlacements: [UUID: PlanningDay]
    let namespace: Namespace.ID
    @Binding var targetedDay: PlanningDay?
    @Binding var calendarHandoff: CalendarEventHandoff?
    @FocusState.Binding var composerFocused: Bool
    let onSelect: (PlanningDay) -> Void
    let onPlace: (Set<UUID>, PlanningDay) -> Void
    let onUnplace: (PlanningTaskSummary) -> Void
    let onMove: ((Set<UUID>) -> Void)?
    let onDropHover: (PlanningDay, Bool) -> Void
    let onChooseMeetingIntent: (WeeklyMeetingIntent, WeeklyWorkspaceDayMeeting) -> Void

    var body: some View {
        GeometryReader { geometry in
            let columnWidth = max(110, (geometry.size.width - 48) / 7)
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(WeeklyWorkspaceSectionCopy.allDays(store: store), id: \.self) { day in
                        WeeklyWorkspaceWideDayColumn(
                            store: store,
                            day: day,
                            meetingOverrides: meetingOverrides,
                            pendingPlacements: pendingPlacements,
                            namespace: namespace,
                            targetedDay: $targetedDay,
                            calendarHandoff: $calendarHandoff,
                            composerFocused: $composerFocused,
                            onSelect: onSelect,
                            onPlace: onPlace,
                            onUnplace: onUnplace,
                            onMove: onMove,
                            onDropHover: onDropHover,
                            onChooseMeetingIntent: onChooseMeetingIntent
                        )
                        .frame(width: columnWidth)
                    }
                }
                .frame(minHeight: max(520, geometry.size.height), alignment: .top)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .accessibilityIdentifier("plan.week.workspace.wideBoard")
    }
}

struct WeeklyWorkspaceWideDayColumn: View {
    let store: PlanStore
    let day: PlanningDay
    let meetingOverrides: [String: WeeklyMeetingIntent]
    let pendingPlacements: [UUID: PlanningDay]
    let namespace: Namespace.ID
    @Binding var targetedDay: PlanningDay?
    @Binding var calendarHandoff: CalendarEventHandoff?
    @FocusState.Binding var composerFocused: Bool
    let onSelect: (PlanningDay) -> Void
    let onPlace: (Set<UUID>, PlanningDay) -> Void
    let onUnplace: (PlanningTaskSummary) -> Void
    let onMove: ((Set<UUID>) -> Void)?
    let onDropHover: (PlanningDay, Bool) -> Void
    let onChooseMeetingIntent: (WeeklyMeetingIntent, WeeklyWorkspaceDayMeeting) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let dayMetrics = WeeklyWorkspaceSectionCopy.metrics(
            store: store,
            overrides: meetingOverrides,
            pendingPlacements: pendingPlacements,
            for: day
        )
        let selected = day == store.selectedDay
        let canReceive = WeeklyPlanningHorizon.canReceivePlacement(
            day,
            today: store.todayPlanningDay()
        )
        let tasks = WeeklyWorkspaceSectionCopy.plannedTasks(
            store: store,
            pendingPlacements: pendingPlacements,
            on: day
        )
        let dayMeetings = WeeklyWorkspaceSectionCopy.meetings(
            store: store,
            overrides: meetingOverrides,
            on: day
        )
        return VStack(alignment: .leading, spacing: 0) {
            Button { onSelect(day) } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(WeeklyWorkspaceSectionCopy.shortDayName(store: store, day))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    Text("\(day.day)")
                        .lifeboardFont(.title3)
                    WeeklyWorkspaceLoadBar(metrics: dayMetrics)
                    Text(dayMetrics.summary)
                        .font(.caption2)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(minHeight: 92, alignment: .top)
            .padding(.horizontal, 12)
            .padding(.top, 12)

            if dayMeetings.isEmpty == false {
                WeeklyWorkspaceHairline().padding(.horizontal, 8)
                ForEach(dayMeetings, id: \.occurrenceKey) { meeting in
                    WeeklyWorkspaceWideMeetingRow(
                        store: store,
                        meeting: meeting,
                        calendarHandoff: $calendarHandoff,
                        onChooseMeetingIntent: onChooseMeetingIntent
                    )
                }
            }

            if tasks.isEmpty && dayMeetings.isEmpty {
                Text("Nothing planned")
                    .font(.caption)
                    .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 18)
            } else {
                ForEach(tasks) { task in
                    WeeklyWorkspaceHairline().padding(.leading, 12)
                    WeeklyWorkspaceWideTaskRow(
                        store: store,
                        task: task,
                        namespace: namespace,
                        onUnplace: onUnplace,
                        onMove: onMove
                    )
                }
            }

            if canReceive {
                Button {
                    onSelect(day)
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(80))
                        composerFocused = true
                    }
                } label: {
                    Label("Add", systemImage: "plus")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .accessibilityLabel("Add to \(WeeklyWorkspaceSectionCopy.shortDayName(store: store, day))")
            }
            Spacer(minLength: 12)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            RoundedRectangle(cornerRadius: targetedDay == day ? 24 : 18, style: .continuous)
                .fill(
                    selected
                        ? Color(SemanticColorTokens.foundationSurfaceSelected).opacity(0.72)
                        : Color(SemanticColorTokens.foundationSurfaceSolid).opacity(0.72)
                )
        }
        .overlay {
            RoundedRectangle(cornerRadius: targetedDay == day ? 24 : 18, style: .continuous)
                .stroke(
                    targetedDay == day
                        ? Color(SemanticColorTokens.foundationApricotAccent)
                        : Color(SemanticColorTokens.foundationHairline),
                    lineWidth: targetedDay == day ? 1.5 : 0.7
                )
        }
        .padding(.vertical, targetedDay == day ? 0 : 6)
        .animation(reduceMotion ? nil : LifeBoardAnimation.directManipulation, value: targetedDay)
        .dropDestination(for: String.self) { items, _ in
            guard canReceive else { return false }
            let ids = Set(items.compactMap(UUID.init(uuidString:)))
            guard ids.isEmpty == false else { return false }
            onPlace(ids, day)
            return true
        } isTargeted: { targeted in
            targetedDay = targeted && canReceive ? day : nil
            onDropHover(day, targeted && canReceive)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan.week.workspace.column.\(day.year)-\(day.month)-\(day.day)")
    }
}

/// A board row is dragged between columns, but a drag is not the only way
/// to move it: pointer users get the day lane's context menu, VoiceOver the
/// same action, both from `weeklyWorkspaceMoveAction`.
struct WeeklyWorkspaceWideTaskRow: View {
    let store: PlanStore
    let task: PlanningTaskSummary
    let namespace: Namespace.ID
    let onUnplace: (PlanningTaskSummary) -> Void
    let onMove: ((Set<UUID>) -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "circle")
                .font(.caption)
                .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
                .padding(.top, 2)
            Text(task.title)
                .font(.caption)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .hoverEffect(.highlight)
        .matchedGeometryEffect(id: task.id, in: namespace, isSource: false)
        .draggable(task.id.uuidString)
        .contextMenu {
            Button("Remove from day", systemImage: "tray.and.arrow.up") {
                onUnplace(task)
            }
            Divider()
            weeklyWorkspaceMoveAction([task.id], onMove: onMove)
        }
        .accessibilityLabel(task.title)
        .accessibilityActions {
            weeklyWorkspaceMoveAction([task.id], onMove: onMove)
            Button("Remove from day") { onUnplace(task) }
        }
    }
}

struct WeeklyWorkspaceWideMeetingRow: View {
    let store: PlanStore
    let meeting: WeeklyWorkspaceDayMeeting
    @Binding var calendarHandoff: CalendarEventHandoff?
    let onChooseMeetingIntent: (WeeklyMeetingIntent, WeeklyWorkspaceDayMeeting) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 5) {
            VStack(alignment: .leading, spacing: 2) {
                Text(WeeklyWorkspaceSectionCopy.timeLabel(store: store, meeting.commitment))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
                Text(meeting.commitment.title)
                    .font(.caption)
                    .foregroundStyle(
                        meeting.intent == .skipping
                            ? Color(SemanticColorTokens.inkTertiary)
                            : Color(SemanticColorTokens.inkPrimary)
                    )
                    .strikethrough(meeting.intent == .skipping)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            Menu {
                Button("In my week") { onChooseMeetingIntent(.attending, meeting) }
                Button("Skip this week") { onChooseMeetingIntent(.skipping, meeting) }
                if WeeklyMeetingPolicy.offersCalendarHandoff(
                    participation: meeting.commitment.participation ?? .unknown
                ), let eventID = meeting.commitment.seriesID {
                    Button("Respond in Calendar") {
                        calendarHandoff = CalendarEventHandoff(
                            eventID: eventID,
                            title: meeting.commitment.title
                        )
                    }
                }
            } label: {
                Image(systemName: meeting.intent == .skipping ? "minus.circle" : "checkmark.circle")
                    .font(.caption)
                    .frame(width: 24, height: 24)
                    .minimumHitTarget()
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
    }
}

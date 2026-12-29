import SwiftUI

// MARK: - Day lane

struct WeeklyWorkspaceDayLane: View {
    let store: PlanStore
    let meetingOverrides: [String: WeeklyMeetingIntent]
    let pendingPlacements: [UUID: PlanningDay]
    let pendingMutationIDs: Set<UUID>
    let landingTrigger: Int
    let namespace: Namespace.ID
    @Binding var hoveredTaskID: UUID?
    @Binding var composerText: String
    @Binding var calendarHandoff: CalendarEventHandoff?
    @FocusState.Binding var composerFocused: Bool
    let onPlace: (Set<UUID>, PlanningDay) -> Void
    let onDropBefore: (UUID, UUID) -> Void
    let onNudge: (PlanningTaskSummary, Int) -> Void
    let onTimeBox: (PlanningTaskSummary) -> Void
    let onUnplace: (PlanningTaskSummary) -> Void
    let onMove: ((Set<UUID>) -> Void)?
    let onCommitComposer: () -> Void
    let onChooseMeetingIntent: (WeeklyMeetingIntent, WeeklyWorkspaceDayMeeting) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                let metrics = WeeklyWorkspaceSectionCopy.metrics(
                    store: store,
                    overrides: meetingOverrides,
                    pendingPlacements: pendingPlacements,
                    for: store.selectedDay
                )
                HStack(alignment: .firstTextBaseline) {
                    Text(WeeklyWorkspaceSectionCopy.longDayLabel(store: store, store.selectedDay))
                        .lifeboardFont(.title3)
                    Spacer()
                    Text(metrics.summary)
                        .font(.caption)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .multilineTextAlignment(.trailing)
                }
                if let hint = metrics.overloadHint {
                    Label(hint, systemImage: "exclamationmark.circle")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color(SemanticColorTokens.foundationApricotInk))
                        .accessibilityIdentifier("plan.week.workspace.overloadHint")
                        .padding(.top, 8)
                }

                let meetings = WeeklyWorkspaceSectionCopy.meetings(
                    store: store,
                    overrides: meetingOverrides,
                    on: store.selectedDay
                )
                if meetings.isEmpty == false {
                    ForEach(meetings, id: \.commitment.id) { meeting in
                        WeeklyWorkspaceMeetingRow(
                            store: store,
                            meeting: meeting,
                            calendarHandoff: $calendarHandoff,
                            onChooseMeetingIntent: onChooseMeetingIntent
                        )
                        WeeklyWorkspaceHairline().padding(.leading, 34)
                    }
                }

                let placed = WeeklyWorkspaceSectionCopy.plannedTasks(
                    store: store,
                    pendingPlacements: pendingPlacements,
                    on: store.selectedDay
                )
                if placed.isEmpty && meetings.isEmpty {
                    Text("Nothing planned")
                        .font(.subheadline)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .padding(.vertical, 18)
                } else {
                    ForEach(placed) { task in
                        WeeklyWorkspacePlacedRow(
                            store: store,
                            task: task,
                            meetingOverrides: meetingOverrides,
                            pendingMutationIDs: pendingMutationIDs,
                            namespace: namespace,
                            hoveredTaskID: $hoveredTaskID,
                            onDropBefore: onDropBefore,
                            onNudge: onNudge,
                            onTimeBox: onTimeBox,
                            onUnplace: onUnplace,
                            onMove: onMove
                        )
                        if task.id != placed.last?.id {
                            WeeklyWorkspaceHairline().padding(.leading, 34)
                        }
                    }
                }

                WeeklyWorkspaceComposer(
                    store: store,
                    composerText: $composerText,
                    composerFocused: $composerFocused,
                    onCommit: onCommitComposer
                )
                .padding(.top, 8)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                        .fill(Color(SemanticColorTokens.foundationSurfaceSolid).opacity(0.86))
                    Color.clear
                        .lifeboardTaskLandingCaustic(trigger: landingTrigger)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .stroke(Color(SemanticColorTokens.foundationHairline), lineWidth: 0.7)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .scrollDismissesKeyboard(.interactively)
        .dropDestination(for: String.self) { items, _ in
            let ids = items.compactMap(UUID.init(uuidString:))
            guard ids.isEmpty == false else { return false }
            onPlace(Set(ids), store.selectedDay)
            return true
        }
        .accessibilityIdentifier("plan.week.workspace.dayLane")
    }
}

struct WeeklyWorkspacePlacedRow: View {
    let store: PlanStore
    let task: PlanningTaskSummary
    let meetingOverrides: [String: WeeklyMeetingIntent]
    let pendingMutationIDs: Set<UUID>
    let namespace: Namespace.ID
    @Binding var hoveredTaskID: UUID?
    let onDropBefore: (UUID, UUID) -> Void
    let onNudge: (PlanningTaskSummary, Int) -> Void
    let onTimeBox: (PlanningTaskSummary) -> Void
    let onUnplace: (PlanningTaskSummary) -> Void
    let onMove: ((Set<UUID>) -> Void)?

    private var hasFreeWindows: Bool {
        WeeklyWorkspaceSectionCopy
            .selectedDayAvailability(store: store, overrides: meetingOverrides)
            .freeWindows
            .isEmpty == false
    }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                Task { await store.setCompletion(task, to: true) }
            } label: {
                Image(systemName: "circle")
                    .font(.title3)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .minimumHitTarget()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Complete \(task.title)")

            Text(task.title)
                .font(.subheadline)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            Spacer(minLength: 8)
            if let estimate = task.estimatedDuration, estimate > 0 {
                Text(WeeklyWorkspaceLoad.durationPhrase(Int(estimate / 60)))
                    .font(.caption2)
                    .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
            }
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                .fill(
                    hoveredTaskID == task.id
                        ? Color(SemanticColorTokens.foundationSurfaceSelected).opacity(0.55)
                        : Color.clear
                )
        }
        .opacity(pendingMutationIDs.contains(task.id) ? 0.68 : 1)
        .matchedGeometryEffect(id: task.id, in: namespace, isSource: false)
        .draggable(task.id.uuidString)
        .onHover { hovering in hoveredTaskID = hovering ? task.id : nil }
        // Dropping onto a row means "put it here", which is reorder when the
        // dragged task is already on this day and placement when it is not.
        // One gesture, two readings, both the obvious one.
        .dropDestination(for: String.self) { items, _ in
            guard let dropped = items.compactMap(UUID.init(uuidString:)).first, dropped != task.id else {
                return false
            }
            onDropBefore(dropped, task.id)
            return true
        }
        .contextMenu {
            if hasFreeWindows {
                Button("Add time block", systemImage: "calendar.badge.clock") {
                    onTimeBox(task)
                }
            }
            Button("Remove from day", systemImage: "tray.and.arrow.up") {
                onUnplace(task)
            }
            Divider()
            weeklyWorkspaceMoveAction([task.id], onMove: onMove)
        }
        .accessibilityActions {
            weeklyWorkspaceMoveAction([task.id], onMove: onMove)
            Button("Move up") { onNudge(task, -1) }
            Button("Move down") { onNudge(task, 1) }
            if hasFreeWindows {
                Button("Add time block") { onTimeBox(task) }
            }
        }
        .accessibilityIdentifier("plan.week.workspace.placed.\(task.id.uuidString)")
    }
}

/// The composer stays on screen and stays focused: return commits the line
/// and clears the field without dismissing the keyboard, so a burst of five
/// tasks is five lines and not five round trips through a sheet.
struct WeeklyWorkspaceComposer: View {
    let store: PlanStore
    @Binding var composerText: String
    @FocusState.Binding var composerFocused: Bool
    let onCommit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            let hint = WeeklyWorkspaceCopy.placementHint(
                dayName: WeeklyWorkspaceSectionCopy.shortDayName(store: store, store.selectedDay)
            )
            TextField(hint, text: $composerText,
                      prompt: Text(hint).foregroundColor(Color(SemanticColorTokens.inkSecondary)),
                      axis: .vertical)
            .font(.subheadline)
            .focused($composerFocused)
            // `onSubmit` never fires on a vertical-axis field, so Return used to
            // insert a newline. A pasted block still keeps its lines (commit
            // splits them into tasks); a typed Return commits.
            .returnKey(.next, text: $composerText) { onCommit() }
            .accessibilityIdentifier("plan.week.workspace.composer")
            if composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                Button("Add") { onCommit() }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeBoardClaySurface(.well)
    }
}

struct WeeklyWorkspaceMeetingRow: View {
    let store: PlanStore
    let meeting: WeeklyWorkspaceDayMeeting
    @Binding var calendarHandoff: CalendarEventHandoff?
    let onChooseMeetingIntent: (WeeklyMeetingIntent, WeeklyWorkspaceDayMeeting) -> Void

    var body: some View {
        let commitment = meeting.commitment
        let badge = (commitment.participation ?? .unknown).badge
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(WeeklyWorkspaceSectionCopy.timeLabel(store: store, commitment))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
                Text(commitment.title)
                    .font(.subheadline)
                    .foregroundStyle(
                        meeting.intent == .skipping
                            ? Color(SemanticColorTokens.inkTertiary)
                            : Color(SemanticColorTokens.inkPrimary)
                    )
                    .strikethrough(meeting.intent == .skipping)
                if badge.isEmpty == false {
                    // The real RSVP, stated as fact. It is never a control:
                    // EventKit exposes attendee status read-only, so a button
                    // here would promise a reply LifeBoard cannot send.
                    Text(badge)
                        .font(.caption2)
                        .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
                }
            }
            Spacer(minLength: 8)
            Menu {
                Button {
                    onChooseMeetingIntent(.attending, meeting)
                } label: {
                    Label("In my week", systemImage: "checkmark.circle")
                }
                Button {
                    onChooseMeetingIntent(.skipping, meeting)
                } label: {
                    Label("Skip this week", systemImage: "minus.circle")
                }
                if WeeklyMeetingPolicy.offersCalendarHandoff(
                    participation: commitment.participation ?? .unknown
                ), let eventID = commitment.seriesID {
                    Divider()
                    Button {
                        calendarHandoff = CalendarEventHandoff(
                            eventID: eventID,
                            title: commitment.title
                        )
                    } label: {
                        Label("Respond in Calendar", systemImage: "calendar.badge.clock")
                    }
                }
            } label: {
                Label(
                    WeeklyWorkspaceSectionCopy.meetingDecisionLabel(meeting.intent),
                    systemImage: WeeklyWorkspaceSectionCopy.meetingDecisionSymbol(meeting.intent)
                )
                .font(.caption.weight(.semibold))
                .labelStyle(.titleAndIcon)
                .frame(minHeight: 36)
            }
            .buttonStyle(.lifeBoardChip)
            .accessibilityIdentifier("plan.week.workspace.meetingIntent.\(meeting.occurrenceKey)")
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(commitment.title), \(WeeklyWorkspaceSectionCopy.timeLabel(store: store, commitment)), \(badge.isEmpty ? "no reply status" : badge), \(meeting.intent.title)")
    }
}

import SwiftUI
import UIKit

/// A task row.
///
/// This is the highest-leverage of the section extractions: it is rendered once
/// per task, so as a computed property it inlined its whole view value into the
/// parent's frame N times over. As a struct each row gets its own frame.
struct PlanTaskCard: View {
    let store: PlanStore
    let task: PlanningTaskSummary
    let lens: PlanLens
    @Binding var selectedTaskIDs: Set<UUID>
    @Binding var pendingBacklogDeletionTaskIDs: Set<UUID>
    @Binding var showsBacklogDeletionConfirmation: Bool
    @Binding var pendingFocusSetup: FocusSetupContext?
    let onOpenTask: (UUID) -> Void
    @Environment(\.homeStartFocus) private var startFocusNow
    @Environment(PlanCanvasDrag.self) private var canvasDrag: PlanCanvasDrag?

    private var supportingFact: String? {
        var row = task
        // The live marker already gives the deadline. Keep the scheduled
        // time, duration and dependency in the ordinary metadata line.
        if FolioUrgency.timedDeadline(row.dueDate) != nil { row.dueDate = nil }
        return PlanTaskFact.text(for: row, namesToday: lens == .backlog)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
            if V2FeatureFlags.lifeBoardDailyLoopV1Enabled {
                // `tasks` comes from `fetchOpenPlanningTasks()`, so a row on
                // screen is always incomplete; the control's job here is to
                // make it complete, and the row leaves on the next load.
                CompletionControl(
                    isComplete: false,
                    title: task.title,
                    isEnabled: task.dependenciesReady,
                    onCommit: { _ in await store.setCompletion(task, to: true) }
                )
                .padding(.leading, -11)
            } else {
                Image(systemName: task.dependenciesReady ? "circle" : "lock.circle")
                    .foregroundStyle(
                        task.dependenciesReady
                            ? Color(SemanticColorTokens.inkTertiary)
                            : Color(SemanticColorTokens.foundationApricotInk)
                    )
            }
            // The body opens the task. It previously did nothing at all: the card
            // was a plain `VStack`, the menu offered no Open, and `onOpenTask` was
            // reachable only from the task-library sheet — so Plan could not reach
            // the canonical task route despite the Stage 2 ledger claiming every
            // row did. Being a real control is also what lets the backlog test's
            // `app.buttons["plan.task.*"]` query resolve.
            Button {
                onOpenTask(task.id)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    AdaptiveStack(spacing: 8, stackedSpacing: 4) {
                        Text(task.title)
                            .lifeboardFont(.bodyEmphasis)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if task.metadata.commitmentLevel == .mustDo {
                            // Sentence case: `DESIGN.md` bars uppercase for
                            // hierarchy, and shouting at a task is not warmth.
                            Text("Must do").font(Typography.metadata()).padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Color(SemanticColorTokens.foundationApricotAccent).opacity(0.22), in: Capsule())
                        }
                    }
                    if let due = FolioUrgency.timedDeadline(task.dueDate) {
                        FolioUrgency(due: due)
                    }
                    if let fact = supportingFact {
                        Text(fact)
                            .font(.caption).foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    }
                }
                // The row's full height: a tap just above or below the words
                // landed on nothing.
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                // On the label, not the row: around the row, their presses
                // competed with this button for every tap.
                .onDrag { PlanCanvasDrag.provider(for: task, in: canvasDrag) }
                .contextMenu { taskActions }
                .accessibilityActions { taskActions }
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .accessibilityIdentifier("plan.task.\(task.id.uuidString)")
            .accessibilityHint("Opens the task")
            Menu {
                taskActions
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Actions for \(task.title)")
            .accessibilityIdentifier("plan.taskMenu.\(task.id.uuidString)")
            }
            if let suggestion = store.calibrationSuggestions[task.id] {
                PlanCalibrationSuggestionRow(store: store, suggestion: suggestion)
                    .padding(.bottom, 12)
            }
        }
        // An open row, not a card. DESIGN.md reserves cards for one decision,
        // one summary, or one independently movable widget; a task row is none
        // of those, and a ten-task day rendered as ten raised cards leaves no
        // canvas at all — the exact "card wall" the redesign calls out.
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color(SemanticColorTokens.foundationHairline))
                .frame(height: 1)
        }
        // Pairs with the `lifeBoardZoomDestination` already on the canonical task
        // route, so opening a task grows out of the card you tapped rather than
        // sliding in from the edge as an unrelated screen.
        .lifeBoardTransitionSource("route.task.\(task.id.uuidString)")
    }

    @ViewBuilder
    private var taskActions: some View {
        if let startFocusNow {
            Button("Start focus", systemImage: "timer") {
                Task { _ = await startFocusNow.start(task.id, PlanQuickFocus.hint(for: task)) }
            }
        }
        if lens == .backlog {
            Button(selectedTaskIDs.contains(task.id) ? "Deselect" : "Select", systemImage: selectedTaskIDs.contains(task.id) ? "checkmark.circle.fill" : "circle") {
                if selectedTaskIDs.contains(task.id) { selectedTaskIDs.remove(task.id) }
                else { selectedTaskIDs.insert(task.id) }
            }
        }
        PlanMoveButton(taskIDs: [task.id])
        Button(task.metadata.commitmentLevel == .mustDo ? "Make standard" : "Mark must do", systemImage: "exclamationmark.circle") {
            Task { await store.updateTask(task, preserveDay: true, commitment: task.metadata.commitmentLevel == .mustDo ? .standard : .mustDo) }
        }
        if task.metadata.unscheduledDisposition == .archived {
            Button("Restore to inbox", systemImage: "tray.and.arrow.up") {
                Task { await store.bulkUpdate([task.id], disposition: .inbox) }
            }
        }
        if lens == .backlog {
            Divider()
            Button("Delete task", systemImage: "trash", role: .destructive) {
                pendingBacklogDeletionTaskIDs = [task.id]
                showsBacklogDeletionConfirmation = true
            }
        }
        Button("Focus options…", systemImage: "slider.horizontal.3") {
            Haptic.settle.play()
            pendingFocusSetup = PlanQuickFocus.setup(for: task)
        }
    }
}

/// The fact under a task's title in Plan: `RowFact`, plus the two things only
/// Plan's lists have to say. At most two facts.
enum PlanTaskFact {
    /// - Parameter namesToday: true where the list mixes days (Backlog), so work
    ///   planned for today says so. `RowFact` leaves it out for today's lists.
    static func text(
        for task: PlanningTaskSummary,
        namesToday: Bool,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String? {
        var facts = RowFact.text(for: task, now: now, calendar: calendar)?
            .components(separatedBy: RowFact.separator) ?? []
        if namesToday, isUntimedToday(task, now: now, calendar: calendar) {
            facts.insert(String(localized: "Today"), at: 0)
        } else if namesToday, isOnlyDueToday(task, calendar: calendar, now: now) {
            facts.append(String(localized: "due today"))
        }
        // Why it cannot start yet outranks how long it takes.
        if let reason = holdReason(task) { facts.insert(reason, at: 0) }
        return facts.isEmpty ? nil : facts.prefix(2).joined(separator: RowFact.separator)
    }

    private static func holdReason(_ task: PlanningTaskSummary) -> String? {
        if task.dependenciesReady == false { return String(localized: "Waiting on another task") }
        return task.metadata.availability == .actionable ? nil : task.metadata.availability.displayName
    }

    /// No day of its own and a date-only deadline of today. `RowFact` adds a
    /// deadline that has a time.
    private static func isOnlyDueToday(_ task: PlanningTaskSummary, calendar: Calendar, now: Date) -> Bool {
        PlanDayProjectionInputs.effectivePlanningDay(for: task, calendar: calendar) == nil
            && task.dueDate == calendar.startOfDay(for: now)
    }

    private static func isUntimedToday(_ task: PlanningTaskSummary, now: Date, calendar: Calendar) -> Bool {
        guard let day = PlanDayProjectionInputs.effectivePlanningDay(for: task, calendar: calendar)?
            .startDate(calendar: calendar), calendar.isDate(day, inSameDayAs: now) else { return false }
        guard let start = task.scheduledStartAt, calendar.isDate(start, inSameDayAs: now) else { return true }
        // Stored with only a due day: the start is that same midnight.
        return start == task.dueDate && start == calendar.startOfDay(for: start)
    }
}

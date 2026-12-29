import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// One goal: its name, one fact, and the next thing to do about it.
struct GoalCard: View {
    let goal: GoalDefinition
    let store: TrackFoundationStore
    let sources: any TypedSourcePickerRepository
    let router: AppRouter?
    let actions: GoalCardActions

    private enum Sheet: String, Identifiable {
        case progress, date
        var id: String { rawValue }
    }

    @State private var sheet: Sheet?

    private var progress: GoalProgressSnapshot? { store.goalProgress(goal) }
    private var isOpen: Bool { goal.effectiveStatus == .active || goal.effectiveStatus == .revised }
    private var isUnplanned: Bool {
        GoalFact.isUnplanned(goal, links: store.goalLinks, progress: progress)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                heading
                GoalMenu(goal: goal, setProgress: { sheet = .progress }, changeDate: { sheet = .date }, actions: actions)
            }
            if let fraction = progress?.progressFraction {
                ProgressView(value: fraction)
                    .tint(Color(SemanticColorTokens.foundationFocusRing))
                    .accessibilityHidden(true)
            }
            if let why = goal.whyItMatters, why.isEmpty == false {
                Text(why)
                    .font(.lifeboard(.support))
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            }
            if isOpen { buttons }
        }
        .padding(16)
        .lifeBoardClaySurface(.raised, cornerRadius: Radius.largeCard)
        .accessibilityElement(children: .contain)
        .sheet(item: $sheet) { sheetContent($0) }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: Sheet) -> some View {
        switch sheet {
        case .progress:
            GoalProgressSheet(goal: goal, current: progress?.currentValue) { value in
                Task { await store.setProgress(value, for: goal) }
            }
        case .date:
            GoalDateSheet(goal: goal) { date in Task { await store.setTargetDate(date, for: goal) } }
        }
    }

    @ViewBuilder
    private var heading: some View {
        if let open = actions.open {
            Button(action: open) { headingText }.buttonStyle(.plain)
        } else {
            headingText
        }
    }

    private var headingText: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(goal.title)
                .font(.lifeboard(.headline))
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            Text([GoalFact.line(goal, links: store.goalLinks, progress: progress), GoalFact.due(goal)]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.lifeboard(.support))
                .monospacedDigit()
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var buttons: some View {
        if isUnplanned || GoalFact.isMeasured(goal) {
            OptionFlow(spacing: 8) {
                measureButton
                if isUnplanned {
                    if let router {
                        GoalPlanTaskButton(goal: goal, store: store, sources: sources, captures: router.captureRouter)
                    }
                    Button("Pause") { actions.transition(.paused) }
                    Button(goal.targetDate == nil ? "Add date" : "Change date") { sheet = .date }
                }
            }
            .buttonStyle(.lifeBoardChip)
        }
    }

    @ViewBuilder
    private var measureButton: some View {
        if goal.type == .count {
            Button("+1") { Task { await store.addOne(to: goal) } }
                .accessibilityLabel("Add 1 to \(goal.title)")
                .accessibilityIdentifier("goal.addOne.\(goal.id.uuidString)")
        } else if GoalFact.isMeasured(goal) {
            Button("Set progress") { sheet = .progress }
                .accessibilityIdentifier("goal.setProgress.\(goal.id.uuidString)")
        }
    }
}

/// What the screen around a goal card does for it.
struct GoalCardActions {
    /// `nil` where the card has no page to open.
    var open: (() -> Void)?
    let link: () -> Void
    let edit: () -> Void
    /// Marks the goal revised, then opens it to change.
    let revise: () -> Void
    let transition: (GoalStatus) -> Void
    let delete: () -> Void
}

private struct GoalMenu: View {
    let goal: GoalDefinition
    let setProgress: () -> Void
    let changeDate: () -> Void
    let actions: GoalCardActions

    var body: some View {
        Menu {
            if GoalFact.isMeasured(goal) {
                Button("Set progress", systemImage: "number", action: setProgress)
            }
            Button("Link progress", systemImage: "link.badge.plus", action: actions.link)
            Button("Edit goal", systemImage: "pencil", action: actions.edit)
            Button(goal.targetDate == nil ? "Add date" : "Change date", systemImage: "calendar", action: changeDate)
            statusActions
            Button("Delete goal", systemImage: "trash", role: .destructive, action: actions.delete)
        } label: {
            Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
        }
        .accessibilityLabel("Actions for \(goal.title)")
    }

    @ViewBuilder
    private var statusActions: some View {
        switch goal.effectiveStatus {
        case .active, .revised:
            Button("Pause goal", systemImage: "pause.circle") { actions.transition(.paused) }
            Button("Complete goal", systemImage: "checkmark.circle") { actions.transition(.completed) }
            reviseButton
        case .paused:
            Button("Resume goal", systemImage: "play.circle") { actions.transition(.active) }
            reviseButton
        case .completed, .archived:
            Button("Reactivate goal", systemImage: "arrow.uturn.backward.circle") { actions.transition(.active) }
        }
        if goal.effectiveStatus != .archived {
            Button("Archive goal", systemImage: "archivebox") { actions.transition(.archived) }
        }
    }

    private var reviseButton: some View {
        Button("Revise goal", systemImage: "arrow.triangle.2.circlepath", action: actions.revise)
    }
}

/// Opens the task sheet, then links the task it made to the goal.
private struct GoalPlanTaskButton: View {
    let goal: GoalDefinition
    let store: TrackFoundationStore
    let sources: any TypedSourcePickerRepository
    let captures: CaptureRouter

    /// The sheet this button opened, and the tasks there were before it.
    @State private var opened: (request: UUID, tasks: Set<UUID>)?

    var body: some View {
        Button("Plan a task") { Task { await open() } }
            .accessibilityIdentifier("goal.planTask.\(goal.id.uuidString)")
            .onChange(of: captures.activeRequest?.id) { _, active in
                guard let opened, active != opened.request else { return }
                self.opened = nil
                Task { await link(since: opened.tasks) }
            }
    }

    private func open() async {
        let tasks = (try? await sources.candidates(for: .task, query: "")) ?? []
        let request = CaptureRequest(kind: .task, source: .shell)
        opened = (request.id, Set(tasks.map(\.id)))
        if captures.request(request) == false { opened = nil }
    }

    private func link(since before: Set<UUID>) async {
        let tasks = (try? await sources.candidates(for: .task, query: "")) ?? []
        guard let task = GoalManualProgress.plannedTask(before: before, after: tasks.map(\.id)) else { return }
        await store.saveGoalLink(goalID: goal.id, source: .task, sourceID: task)
    }
}

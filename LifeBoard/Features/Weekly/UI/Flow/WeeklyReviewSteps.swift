import LifeBoardDomain
import LifeBoardUI
import SwiftUI

/// Step 1: what the week holds, each line opening its records in place.
struct WeeklyLookBackStep: View {
    @Bindable var store: WeeklyFlowStore
    let onOpenTask: (UUID) -> Void

    var body: some View {
        if store.lines.isEmpty {
            Text("Nothing recorded")
                .lifeboardFont(.support)
                .foregroundStyle(Color.lifeboard(.textSecondary))
        } else {
            WeeklyReflectionLinesView(lines: store.lines, onOpenTask: onOpenTask)
        }
        if store.goals.isEmpty == false { goals }
        WeeklyFlowField(title: String(localized: "What went well"), text: $store.wins, identifier: "weekly.flow.wins")
        WeeklyFlowField(title: String(localized: "What got in the way"), text: $store.blockers, identifier: "weekly.flow.blockers")
        WeeklyMoreSection(store: store, onOpenTask: onOpenTask)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    BriefingButton(kind: .week)
                }
            }
    }

    private var goals: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Goals")
                .lifeboardFont(.headline)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .accessibilityAddTraits(.isHeader)
            ForEach(store.goals) { goal in
                WeeklyGoalRow(goal: goal) { store.setStatus($0, for: goal.id) }
            }
        }
        .padding(16)
        .lifeBoardClaySurface(.resting, cornerRadius: Radius.card)
    }
}

struct WeeklyReflectionLinesView: View {
    let lines: [WeeklyReflectionLine]
    let onOpenTask: (UUID) -> Void
    @State private var openLines: Set<WeeklyReflectionLine.Kind> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(lines) { line in
                header(line)
                if openLines.contains(line.kind) {
                    ForEach(line.records) { record in row(record) }
                        .transition(.opacity)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .lifeBoardClaySurface(.resting, cornerRadius: Radius.card)
        .lifeBoardMotion(.localState, value: openLines)
    }

    private func header(_ line: WeeklyReflectionLine) -> some View {
        let isOpen = openLines.contains(line.kind)
        return Button {
            Haptic.pick.play()
            if isOpen { openLines.remove(line.kind) } else { openLines.insert(line.kind) }
        } label: {
            HStack(spacing: 8) {
                Text(verbatim: "\(line.kind.title) · \(line.fact)")
                    .lifeboardFont(.headline)
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.down")
                    .lifeboardFont(.caption2)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(line.kind.title), \(line.fact)"))
        .accessibilityValue(isOpen ? String(localized: "expanded") : String(localized: "collapsed"))
        .accessibilityIdentifier("weekly.line.\(line.kind.rawValue)")
    }

    @ViewBuilder
    private func row(_ record: WeeklyReflectionLine.Record) -> some View {
        if let taskID = record.taskID {
            Button { onOpenTask(taskID) } label: { rowLabel(record) }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the task")
        } else {
            rowLabel(record)
        }
    }

    private func rowLabel(_ record: WeeklyReflectionLine.Record) -> some View {
        WeeklyFactRow(title: record.title, fact: record.detail)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("weekly.record.\(record.id.uuidString)")
    }
}

/// A name and its one fact, stacked when the text is large.
struct WeeklyFactRow: View {
    let title: String
    let fact: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(title)
                .lifeboardFont(.body)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let fact {
                Text(fact)
                    .lifeboardFont(.support)
                    .monospacedDigit()
                    .foregroundStyle(Color.lifeboard(.textSecondary))
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

private struct WeeklyGoalRow: View {
    let goal: WeeklyGoal
    let onSelect: (WeeklyOutcomeStatus) -> Void

    var body: some View {
        Menu {
            ForEach(WeeklyOutcomeStatus.allCases, id: \.self) { status in
                Button {
                    Haptic.pick.play()
                    onSelect(status)
                } label: {
                    if status == goal.status {
                        Label(status.displayTitle, systemImage: "checkmark")
                    } else {
                        Text(status.displayTitle)
                    }
                }
            }
        } label: {
            WeeklyFactRow(title: goal.title, fact: fact)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(goal.title), \(fact)")
        .accessibilityIdentifier("weekly.goal.\(goal.id.uuidString)")
    }

    /// What the person says about a goal comes before what its tasks say.
    private var fact: String {
        guard goal.status == .planned || goal.status == .inProgress, goal.taskCount > 0 else {
            return goal.status.displayTitle
        }
        return goal.taskCount == 1
            ? String(localized: "\(goal.tasksDone) of 1 task")
            : String(localized: "\(goal.tasksDone) of \(goal.taskCount) tasks")
    }
}

/// Step 2: where each unfinished task goes, then one button for all of it.
struct WeeklySortStep: View {
    @Bindable var store: WeeklyFlowStore
    let onOpenTask: (UUID) -> Void

    var body: some View {
        if store.couldNotSave {
            Text(store.refreshedTasks ? "Tasks changed. Check your choices." : "Couldn’t save review. Try again.")
                .lifeboardFont(.support)
                .foregroundStyle(Color.lifeboard(.statusDanger))
                .accessibilityIdentifier("weekly.flow.error")
        }
        heading
        ForEach(store.tasks) { task in
            WeeklySortRow(
                task: task,
                notice: store.notice(for: task.id),
                decision: Binding(
                    get: { store.decision(for: task.id) },
                    set: { value in if let value { store.choose(value, for: task.id) } }
                ),
                onOpen: { onOpenTask(task.id) }
            )
        }
        .disabled(store.flow.step == .commit)
        WeeklyFlowField(title: String(localized: "Focus next week"), text: $store.focus, identifier: "weekly.flow.focus")
            .disabled(store.flow.step == .commit)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(headingText)
                .lifeboardFont(.headline)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            if store.tasks.isEmpty == false {
                AdaptiveStack(spacing: 8, stackedSpacing: 4) {
                    bulk("All next week", .carry, id: "allToNextWeek")
                    bulk("All to Later", .later, id: "allToLater")
                    bulk("All to Someday", .drop, id: "allToSomeday")
                }
                .disabled(store.flow.step == .commit)
            }
        }
    }

    private func bulk(_ title: LocalizedStringKey, _ decision: WeeklyReviewTaskDisposition, id: String) -> some View {
        Button {
            Haptic.pick.play()
            store.all(decision)
        } label: {
            Text(title).frame(minHeight: 44)
        }
        .buttonStyle(.lifeBoardChip)
        .accessibilityIdentifier("weekly.flow.\(id)")
    }

    private var headingText: String {
        store.tasks.isEmpty ? String(localized: "Nothing unfinished") : String(localized: "\(store.tasks.count) unfinished")
    }
}

private struct WeeklySortRow: View {
    let task: PlanningTaskSummary
    let notice: String?
    @Binding var decision: WeeklyReviewTaskDisposition?
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onOpen) {
                WeeklyFactRow(title: task.title, fact: RowFact.text(for: task))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the task")
            if let due = FolioUrgency.timedDeadline(task.dueDate) {
                FolioUrgency(due: due)
            }
            if let notice {
                Text(notice)
                    .lifeboardFont(.support)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .accessibilityIdentifier("weekly.sort.notice.\(task.id.uuidString)")
            }
            OptionRail(
                task.title,
                selection: $decision,
                values: WeeklyReviewTaskDisposition.allCases.map(Optional.some),
                identifierPrefix: "weekly.sort.\(task.id.uuidString)",
                title: { $0?.sortTitle ?? "" },
                showsLabel: false
            )
        }
        .padding(16)
        .lifeBoardClaySurface(.resting, cornerRadius: Radius.card)
    }
}

extension WeeklyReviewTaskDisposition {
    /// Where the review sends a task.
    var sortTitle: String {
        switch self {
        case .carry: String(localized: "Next week")
        case .later: String(localized: "Later")
        case .drop: DecisionDestination.someday.title
        }
    }
}

/// One optional line. Its label is its placeholder until something is typed.
struct WeeklyFlowField: View {
    let title: String
    @Binding var text: String
    let identifier: String

    var body: some View {
        TextField(
            title,
            text: $text,
            prompt: Text(title).foregroundColor(Color(SemanticColorTokens.inkSecondary)),
            axis: .vertical
        )
        .lifeboardFont(.body)
        .lineLimit(1...4)
        .returnKeyEndsEditing(text: $text)
        .padding(12)
        .frame(minHeight: 44)
        .lifeBoardClaySurface(.well, cornerRadius: Radius.field)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
    }
}

import SwiftUI

/// Everything about a task that is not in the chips, notes or steps.
struct TaskEditorMoreSection: View {
    @Bindable var editor: TaskEditorStore
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if isExpanded {
                TaskEditorChips(editor: editor, fields: TaskEditorChipCopy.moreFields)
                details.taskEditorSurface()
                TaskEditorRelationsSection(editor: editor, content: .dependencies)
                dates
            }
        }
        .lifeBoardMotion(.cardReflow, value: isExpanded)
    }

    private var header: some View {
        Button {
            Haptic.pick.play()
            isExpanded.toggle()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("More")
                        .lifeboardFont(.headline)
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    if isExpanded == false {
                        Text(summary)
                            .lifeboardFont(.support)
                            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
        .accessibilityIdentifier("task.editor.more")
    }

    /// The values that are set, or what is inside while none are.
    private var summary: String {
        let tags = editor.tags.filter { editor.draft.tagIDs.contains($0.id) }.map(\.name)
        let values = [
            editor.draft.priority == .low ? nil : editor.draft.priority.displayName,
            tags.isEmpty ? nil : tags.map { "#\($0)" }.joined(separator: " "),
            editor.draft.context == .anywhere ? nil : editor.draft.context.displayName,
            editor.draft.dependencies.isEmpty ? nil : String(localized: "Waiting on \(editor.draft.dependencies.count)")
        ].compactMap { $0 }
        return values.isEmpty ? String(localized: "Priority, tags, context") : values.joined(separator: ", ")
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            choice("Energy", TaskEnergy.allCases, selection: $editor.draft.energy, identifier: "energy") { $0.displayName }
            choice("Context", TaskContext.allCases, selection: $editor.draft.context, identifier: "context") { $0.displayName }
            choice("Category", TaskCategory.allCases, selection: $editor.draft.category, identifier: "category") { $0.displayName }
            choice("Type", TaskType.allCases, selection: $editor.draft.type, identifier: "type") { $0.displayName }
            choice("Weekly plan", TaskPlanningBucket.allCases, selection: planningBucket, identifier: "week") { $0.displayName }
            if editor.draft.weeklyOutcomeID != nil {
                LabeledContent("Weekly goal") {
                    Button("Remove") { editor.draft.weeklyOutcomeID = nil }
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Remove weekly goal")
                }
                .accessibilityIdentifier("task.editor.weekly-goal")
            }
            parentTask
        }
        .tint(Color(SemanticColorTokens.inkPrimary))
    }

    private func choice<Value: Hashable>(
        _ title: LocalizedStringKey,
        _ values: [Value],
        selection: Binding<Value>,
        identifier: String,
        name: @escaping (Value) -> String
    ) -> some View {
        LabeledContent(title) {
            Picker(title, selection: selection) {
                ForEach(values, id: \.self) { Text(name($0)).tag($0) }
            }
            .labelsHidden()
            .accessibilityIdentifier("task.editor.\(identifier)")
        }
    }

    /// A weekly goal belongs to this week, so it goes with any other choice.
    private var planningBucket: Binding<TaskPlanningBucket> {
        Binding(
            get: { editor.draft.planningBucket },
            set: { bucket in
                var draft = editor.draft
                draft.planningBucket = bucket
                if bucket != .thisWeek { draft.weeklyOutcomeID = nil }
                editor.draft = draft
            }
        )
    }

    private var parentTask: some View {
        LabeledContent("Step of") {
            Picker("Step of", selection: Binding(get: { editor.draft.parentTaskID }, set: { editor.draft.parentTaskID = $0 })) {
                Text("No task").tag(UUID?.none)
                ForEach(editor.parentCandidates, id: \.id) { task in
                    Text(task.title).tag(Optional(task.id))
                }
            }
            .labelsHidden()
            .accessibilityIdentifier("task.editor.parent")
        }
    }

    private var dates: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Added \(editor.draft.dateAdded.formatted(date: .abbreviated, time: .shortened))")
            if editor.draft.isComplete, let completed = editor.draft.dateCompleted {
                Text("Completed \(completed.formatted(date: .abbreviated, time: .shortened))")
            }
        }
        .lifeboardFont(.support)
        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
    }
}

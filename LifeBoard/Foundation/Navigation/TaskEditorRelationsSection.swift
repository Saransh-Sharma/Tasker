import SwiftUI
import UIKit

/// What the task links to: tags, steps, and the tasks it waits on.
struct TaskEditorRelationsSection: View {
    enum Content { case tags, steps, dependencies }

    @Bindable var editor: TaskEditorStore
    let content: Content
    /// Opens a step as a task of its own.
    var onOpenStep: (UUID) -> Void = { _ in }
    @State private var addsStep = false

    var body: some View {
        switch content {
        case .tags: tags
        case .steps: steps
        case .dependencies: dependencies(editor: $editor)
        }
    }

    private var tags: some View {
        VStack(alignment: .leading, spacing: 12) {
            if editor.tags.isEmpty == false {
                OptionFlow(spacing: 8) {
                    ForEach(editor.tags, id: \.id) { tag in
                        let isSelected = editor.draft.tagIDs.contains(tag.id)
                        CaptureOptionButton(title: tag.name, isSelected: isSelected) {
                            if isSelected {
                                editor.draft.tagIDs.removeAll { $0 == tag.id }
                            } else {
                                editor.draft.tagIDs.append(tag.id)
                            }
                        }
                    }
                }
            }
            TaskEditorNameField(
                prompt: "New tag",
                failure: String(localized: "Couldn’t add tag. Try again."),
                identifier: "task.editor.tag.new",
                onAdd: { await editor.addTag(named: $0) }
            )
        }
        .taskEditorSurface()
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TaskEditorControls.header("Steps", symbol: "list.bullet.indent")
                Spacer()
                Button {
                    Haptic.pick.play()
                    addsStep = true
                } label: {
                    Label("Add", systemImage: "plus")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Add step")
                .accessibilityIdentifier("task.editor.subtask.add")
            }
            ForEach(editor.steps, id: \.id) { stepRow($0) }
            if addsStep { newStep }
        }
        .taskEditorSurface()
        .lifeBoardMotion(.cardReflow, value: addsStep)
    }

    private func stepRow(_ step: TaskDefinition) -> some View {
        HStack(spacing: 8) {
            CompletionControl(
                isComplete: step.isComplete,
                title: step.title,
                density: .compact,
                onCommit: { await editor.setStep(step.id, isComplete: $0) }
            )
            Button { onOpenStep(step.id) } label: {
                Text(step.title)
                    .lifeboardFont(.body)
                    .strikethrough(step.isComplete)
                    .foregroundStyle(Color(step.isComplete ? SemanticColorTokens.inkSecondary : SemanticColorTokens.inkPrimary))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the step")
            Button {
                Haptic.pick.play()
                editor.toggleSubtask(step.id)
            } label: {
                Image(systemName: "minus.circle")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Remove step")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task.editor.subtask.\(step.id.uuidString)")
    }

    private var newStep: some View {
        VStack(alignment: .leading, spacing: 4) {
            TaskEditorNameField(
                prompt: "Step name",
                failure: String(localized: "Couldn’t add step. Try again."),
                identifier: "task.editor.subtask.name",
                takesFocus: true,
                onAdd: { await editor.addStep(titled: $0) }
            )
            if linkableSteps.isEmpty == false {
                Menu {
                    ForEach(linkableSteps, id: \.id) { candidate in
                        Button(candidate.title) { editor.toggleSubtask(candidate.id) }
                    }
                } label: {
                    Label("Use a task", systemImage: "link")
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("task.editor.subtask.link")
            }
        }
    }

    private var linkableSteps: [TaskDefinition] {
        editor.taskCandidates.filter {
            $0.parentTaskID == nil && $0.isComplete == false && editor.draft.subtasks.contains($0.id) == false
        }
    }

    private func dependencies(editor: Bindable<TaskEditorStore>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TaskEditorControls.header("Waiting on", symbol: "link")
                Spacer()
                Menu {
                    let linked = Set(
                        editor.wrappedValue.draft.dependencies.map(\.dependsOnTaskID)
                    )
                    let available = editor.wrappedValue.taskCandidates.filter {
                        linked.contains($0.id) == false
                    }
                    if available.isEmpty {
                        Text("No available tasks")
                    } else {
                        ForEach(available, id: \.id) { candidate in
                            Button(candidate.title) {
                                editor.wrappedValue.toggleDependency(on: candidate.id)
                            }
                        }
                    }
                } label: {
                    Label("Add", systemImage: "plus")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityIdentifier("task.editor.dependency.add")
            }

            if editor.wrappedValue.draft.dependencies.isEmpty {
                Text("Not waiting on anything")
                    .font(.subheadline)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            } else {
                ForEach(editor.wrappedValue.draft.dependencies, id: \.id) { link in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(taskTitle(link.dependsOnTaskID, editor: editor.wrappedValue))
                                .font(.subheadline.weight(.medium))
                            Text(link.kind == .blocks ? "Must finish first" : "Related")
                                .font(.caption)
                                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        }
                        Spacer()
                        Menu {
                            ForEach(TaskDependencyKind.allCases, id: \.self) { kind in
                                Button(kind == .blocks ? "Must finish first" : "Related") {
                                    guard let index = editor.wrappedValue.draft.dependencies
                                        .firstIndex(where: { $0.id == link.id }) else {
                                        return
                                    }
                                    editor.wrappedValue.draft.dependencies[index].kind = kind
                                }
                            }
                            Button("Remove", role: .destructive) {
                                editor.wrappedValue.toggleDependency(on: link.dependsOnTaskID)
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Link actions")
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier(
                        "task.editor.dependency.\(link.dependsOnTaskID.uuidString)"
                    )
                }
            }
        }
        .taskEditorSurface()
    }

    private func taskTitle(_ id: UUID, editor: TaskEditorStore) -> String {
        editor.taskCandidates.first(where: { $0.id == id })?.title ?? String(localized: "Unavailable task")
    }}

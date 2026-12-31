import SwiftUI
import UIKit

/// What the task links to: tags, steps, and the tasks it waits on.
struct TaskEditorRelationsSection: View {
    enum Content { case tags, steps, dependencies }

    @Bindable var editor: TaskEditorStore
    let content: Content
    /// Opens a step as a task of its own.
    var onOpenStep: (UUID) -> Void = { _ in }
    var onEditingStep: (Bool) -> Void = { _ in }
    @State private var addsStep = false
    @State private var showingSuggestion = false
    @State private var approvedStep: UUID?
    @State private var undoProblem: String?
    @State private var undoingStep = false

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
                if V2FeatureFlags.assistantBreakdownEnabled && !editor.draft.task.isComplete {
                    Button("Ask Eva", systemImage: "sparkles") { showingSuggestion = true }
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Ask Eva for a step")
                        .accessibilityIdentifier("task.editor.eva.step")
                }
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
            if addsStep { newStep.id("task.editor.newStep") }
            if let approvedStep {
                HStack {
                    Text(undoProblem ?? String(localized: "Step added")).font(.subheadline)
                    Spacer()
                    Button("Undo") {
                        undoingStep = true
                        Task {
                            defer { undoingStep = false }
                            do {
                                _ = try await editor.evaChecklist(.undo(taskID: editor.draft.task.id, approvalID: approvedStep))
                                self.approvedStep = nil
                            } catch EvaChecklistFailure.changed {
                                undoProblem = String(localized: "Step changed. Nothing removed.")
                            } catch {
                                undoProblem = String(localized: "Couldn’t undo. Try again.")
                            }
                        }
                    }
                    .disabled(undoingStep)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("task.editor.eva.undo")
                    Button("Dismiss", systemImage: "xmark") { self.approvedStep = nil }
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
        .sheet(isPresented: $showingSuggestion) {
            EvaStepReviewSheet(editor: editor) { id in
                approvedStep = id
                undoProblem = nil
            }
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
                onFocusChange: onEditingStep,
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


private struct EvaStepReviewSheet: View {
    let editor: TaskEditorStore
    let approved: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var review: EvaChecklistReview?
    @State private var text = ""
    @State private var problem: String?
    @State private var busy = false
    @State private var generating = false

    var body: some View {
        NavigationStack {
            Form {
                if let review {
                    Section {
                        TextField("Step name", text: $text, axis: .vertical)
                            .accessibilityIdentifier("task.editor.eva.wording")
                            .disabled(busy || generating)
                        if let name = TaskBreakdownRouteDecision.current().modelName,
                           !EvaModelSelection.isCloud(name) {
                            Button("Suggest another on this device") {
                                generating = true
                                Task {
                                    defer { generating = false }
                                    if let next = await TaskBreakdownService.shared.localStep(for: review.task.title) {
                                        text = next
                                    }
                                }
                            }
                            .disabled(busy || generating)
                        }
                    } header: {
                        Text(review.task.title).font(.headline).textCase(nil)
                    }
                }
                if let problem {
                    Text(problem).foregroundStyle(.secondary)
                }
                if let review {
                    if !review.steps.isEmpty {
                        Section("Current steps") {
                            ForEach(review.steps) { child in
                                Label(child.title, systemImage: child.isComplete ? "checkmark.circle" : "circle")
                            }
                        }
                    }
                    Button("Add to task") {
                        Task { await run(.approve(review, title: text)) }
                    }
                    .disabled(busy || generating || review.task.isComplete || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("task.editor.eva.approve")
                } else if busy {
                    ProgressView()
                } else {
                    Button("Try again") { Task { await load() } }
                }
            }
            .navigationTitle("Ask Eva")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(busy)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(busy)
        .task { await load() }
    }

    private func load() async {
        await editor.flushAutosave()
        guard !Task.isCancelled else { return }
        await run(.review(editor.draft.task.id))
    }

    private func run(_ request: EvaChecklistRequest) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            switch try await editor.evaChecklist(request) {
            case .review(let current):
                review = current
                text = TaskBreakdownService.firstStep(for: current.task.title)
                problem = nil
            case .changed(let current):
                review = current
                problem = current.task.isComplete
                    ? String(localized: "This task is complete.")
                    : String(localized: "The checklist changed. Review it before adding your step.")
            case .added(_, let id):
                approved(id)
                dismiss()
            case .undone:
                break
            }
        } catch {
            problem = String(localized: "Couldn’t check the task. Your step hasn’t been confirmed.")
        }
    }
}

import SwiftUI
import SwiftData
import UIKit
import VisionKit

struct TaskRouteView: View {
    let id: UUID
    let dependencies: PlanFeatureDependencies
    let router: AppRouter
    @Environment(\.planPaneEditor) private var planPaneEditor
    @State private var store: TaskEditorStore
    @State private var confirmsDelete = false
    @State private var showsMove = false
    @State private var editingStep = false
    @State private var dismissedReceiptID: UUID?
    /// Title and notes each get their own focus value — they shared one `Bool`,
    /// which gave "focus the notes" no defined target — so Return on the title
    /// can hand the keyboard to the notes.
    private enum EditorField: Hashable { case title, notes }
    @FocusState private var textFocus: EditorField?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.moveTasks) private var moves

    init(id: UUID, dependencies: PlanFeatureDependencies, router: AppRouter) {
        self.id = id
        self.dependencies = dependencies
        self.router = router
        _store = State(initialValue: TaskEditorStore(taskID: id, dependencies: dependencies))
    }

    var body: some View {
        observedScreen
            .moveSheet(taskIDs: [id], isPresented: $showsMove) { result in
                guard let moves else { return }
                Task { await adopt(result, moves: moves) }
            }
            .confirmationDialog(
                "Delete this task?",
                isPresented: $confirmsDelete,
                titleVisibility: .visible
            ) {
                Button("Delete task", role: .destructive) { deleteTask() }
                    .accessibilityIdentifier("task.editor.delete.confirm")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You can undo this.")
            }
    }

    private var observedScreen: some View {
        Group {
            switch store.loadState {
            case .loading:
                ProgressView("Loading…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .missing:
                StatusSurface(
                    state: .unavailable,
                    title: "Task not found",
                    message: String(localized: "It may have been deleted.")
                )
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn’t open task", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message).foregroundColor(Color(SemanticColorTokens.inkSecondary))
                } actions: {
                    Button("Try again") { Task { await store.load() } }
                }
            case .ready:
                editor
            }
        }
        .navigationTitle("Task")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .secondaryAction) {
                Menu {
                    // Reschedule to tomorrow in two taps from anywhere a task
                    // opens, keeping a time of day when the task has one.
                    Button(DecisionDestination.tomorrow.title, systemImage: DecisionDestination.tomorrow.systemImage) {
                        Task { await moveToTomorrow() }
                    }
                    .accessibilityIdentifier("task.editor.tomorrow")
                    if moves != nil {
                        Button("Move…", systemImage: "arrow.right.circle") {
                            Task { await askWhereToMove() }
                        }
                        .accessibilityIdentifier("task.editor.move")
                    }
                    // "Open in Plan" only switched tabs and left Plan on
                    // whatever day it was showing. It now lands on this task's
                    // day, and is offered only when the task has one.
                    if let day = plannedDay {
                        Button("Show in Plan", systemImage: "calendar") {
                            showInPlan(day)
                        }
                        .accessibilityIdentifier("task.editor.showInPlan")
                    }
                    Button("Archive", systemImage: "archivebox") {
                        Task {
                            let title = store.draft.task.title
                            await store.archive()
                            guard case .saved = store.mutationState else { return }
                            handOffReceipt(String(localized: "Archived \u{201C}\(title)\u{201D}"))
                            router.pop()
                        }
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        confirmsDelete = true
                    }
                    .accessibilityIdentifier("task.editor.delete")
                } label: {
                    // A titled label, not a bare image: the toolbar still draws
                    // only the icon, but on iPhone this item folds into the
                    // navigation bar's overflow menu, where an untitled menu
                    // was listed as a second, meaningless "More".
                    Label("Task actions", systemImage: "ellipsis.circle")
                }
                .accessibilityIdentifier("task.editor.actions")
            }
        }
        .task(id: id) { await load() }
        .onChange(of: store.draft) { old, new in
            var previous = old
            previous.title = new.title
            previous.details = new.details
            store.scheduleAutosave(textOnly: previous == new)
        }
        .onChange(of: textFocus) { _, focus in
            if focus == nil { Task { await store.flushAutosave() } }
        }
        .onAppear { planPaneEditor?.store = store }
        .onDisappear {
            if planPaneEditor?.store === store { planPaneEditor?.store = nil }
            Task { await store.flushAutosave() }
        }
        .safeAreaInset(edge: .bottom) {
            if store.loadState == .ready {
                VStack(spacing: 8) {
                    // Autosave is quiet while it works: a spinner on every pause
                    // in typing made the editor flicker. Only a failure speaks up,
                    // and it keeps the person's text and offers the retry.
                    if case .failed(let message) = store.mutationState {
                        HStack(spacing: 12) {
                            Text(message)
                                .lifeboardFont(.support)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button("Try again") { Task { await store.flushAutosave() } }
                                .lifeboardFont(.buttonSmall)
                                .frame(minHeight: 44)
                        }
                        .padding(.horizontal, 16)
                        .lifeBoardClaySurface(.floating, cornerRadius: Radius.card)
                    }
                    if !editingStep, textFocus == nil,
                       let receipt = store.activeReceipt, receipt.id != dismissedReceiptID {
                        // One bar that updates in place as edits save, on the
                        // shared receipt so Undo behaves as it does everywhere.
                        ReceiptBar(
                            ActionReceiptPresentation(id: receipt.id, message: "Task updated"),
                            undo: { Task { await store.undo() } },
                            destination: nil,
                            onDismiss: { dismissedReceiptID = receipt.id }
                        )
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion), value: store.activeReceipt?.id)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
        }
    }
}

extension TaskRouteView {
    private func deleteTask() {
        Task {
            let title = store.draft.task.title
            await store.delete()
            guard case .saved = store.mutationState else { return }
            handOffReceipt(String(localized: "Deleted \u{201C}\(title)\u{201D}"))
            router.pop()
        }
    }

    /// This screen pops after archiving or deleting, so its own receipt would
    /// vanish; the shell keeps the Undo reachable. The store stays alive inside
    /// the closure because its receipt is what reverses the change.
    private func handOffReceipt(_ message: String) {
        let store = store
        router.shellReceipt = ShellReceipt(message: message) {
            await store.undo()
            if case .failed = store.mutationState { return false }
            return true
        }
    }

    /// The day this task is planned for, timed or not.
    private var plannedDay: PlanningDay? {
        TaskEditorSchedule.day(of: store.draft).map { PlanningDay(date: $0) }
    }

    private func showInPlan(_ day: PlanningDay) {
        Haptic.pick.play()
        Task {
            await store.flushAutosave()
            if case .failed = store.mutationState {
                Haptic.fail.play()
                return
            }
            PlanDayHandoff.request(day)
            router.popToRoot(in: .plan)
            router.select(.plan)
        }
    }

    /// Saves what is being edited, then moves the task as every other screen
    /// does: same time of day, and a deadline still ahead stays.
    private func moveToTomorrow() async {
        await store.flushAutosave()
        if case .failed = store.mutationState {
            Haptic.fail.play()
            return
        }
        guard let moves else {
            Haptic.fail.play()
            return
        }
        do {
            await adopt(try await Self.moveToTomorrow(id, using: moves.useCase), moves: moves)
        } catch {
            logError(event: "task_editor_move_unsaved", message: "Could not move the task", fields: ["error": String(describing: error)])
            Haptic.fail.play()
            router.activeAlert = .init(title: "Couldn’t move task", message: String(localized: "Try again."))
        }
    }

    /// Saves what is being edited first, so the move starts from it.
    private func askWhereToMove() async {
        await store.flushAutosave()
        if case .failed = store.mutationState {
            Haptic.fail.play()
            return
        }
        showsMove = true
    }

    /// Shows a saved move and leaves its Undo with the shell.
    private func adopt(_ result: MoveResult, moves: MoveTaskCapability) async {
        // The bar for earlier edits would undo to a row this move replaced.
        dismissedReceiptID = store.activeReceipt?.id
        await store.load()
        Haptic.commit.play()
        guard let text = result.receiptText else { return }
        let editor = store
        router.shellReceipt = ShellReceipt(message: text) {
            guard await moves.undo(result) else { return false }
            await editor.load()
            return true
        }
    }

    static func moveToTomorrow(_ id: UUID, using moves: MoveTaskUseCase, now: Date = Date()) async throws -> MoveResult {
        try await moves.move(taskIDs: [id], to: .tomorrow, settlesInPlace: true, now: now)
    }

    private var editor: some View {
        @Bindable var editor = store
        return ScrollViewReader { proxy in
            ScrollView {
                editorContent(editor: $editor)
            }
            .onChange(of: editingStep) { _, active in
                if active { proxy.scrollTo("task.editor.newStep", anchor: .center) }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                if editingStep { proxy.scrollTo("task.editor.newStep", anchor: .center) }
            }
            .onChange(of: editor.draft.task.subtasks) { _, _ in
                if editingStep { proxy.scrollTo("task.editor.newStep", anchor: .center) }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background { FeatureScenicCanvas(.tasks) }
        .environment(\.projectDoor, ProjectDoor(router: router) { await store.flushAutosave() })
    }

    private func editorContent(editor binding: Bindable<TaskEditorStore>) -> some View {
        let editor = binding.wrappedValue
        return VStack(spacing: 14) {
                titleField(editor: binding)
                    .taskEditorSurface()

                if !editor.draft.isComplete, let due = FolioUrgency.timedDeadline(editor.draft.dueDate) {
                    FolioUrgency(due: due)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                TaskEditorChips(editor: editor, fields: TaskEditorChipCopy.fields)
                notesField(editor: binding)
                    .taskEditorSurface()
                TaskEditorRelationsSection(editor: editor, content: .steps, onOpenStep: openStep,
                                           onEditingStep: { editingStep = $0 })
                TaskEditorMoreSection(editor: editor)

                // Commit-first: the switch moves at once, the write follows, and a
                // failed write puts it back with `Haptic.fail`. The success
                // haptic plays only once the completion is persisted. Kept a
                // switch (not `CompletionControl`) because the UI suite reads
                // "task.editor.completion" as a switch with a 0/1 value.
                Toggle(isOn: Binding(
                    get: { editor.draft.isComplete },
                    set: { commitCompletion($0) }
                )) {
                    Label(
                        editor.draft.isComplete ? "Completed" : "Mark complete",
                        systemImage: editor.draft.isComplete ? "checkmark.circle.fill" : "circle"
                    )
                    .font(.headline)
                }
                .tint(Color(SemanticColorTokens.foundationSageInk))
                .accessibilityIdentifier("task.editor.completion")
                .taskEditorSurface()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .padding(.bottom, editingStep ? 24 : 70)
    }

    private func commitCompletion(_ isComplete: Bool) {
        let previous = store.draft
        store.draft.isComplete = isComplete
        store.draft.dateCompleted = isComplete ? Date() : nil
        Task {
            await store.flushAutosave()
            if case .failed = store.mutationState {
                store.draft.isComplete = previous.isComplete
                store.draft.dateCompleted = previous.dateCompleted
                Haptic.fail.play()
            } else if isComplete {
                Haptic.commit.play()
            } else {
                Haptic.pick.play()
            }
        }
    }

    private func titleField(editor: Bindable<TaskEditorStore>) -> some View {
        TextField(
            "Task name",
            text: editor.draft.title,
            prompt: Text("Task name").foregroundColor(Color(SemanticColorTokens.inkSecondary)),
            axis: .vertical
        )
        .font(.title2.weight(.semibold))
        .textInputAutocapitalization(.sentences)
        .focused($textFocus, equals: .title)
        // A title never holds a newline: Return moves on to notes.
        .returnKey(.next, text: editor.draft.title) { textFocus = .notes }
        .accessibilityIdentifier("task.editor.title")
    }

    private func notesField(editor: Bindable<TaskEditorStore>) -> some View {
        TextField(
            "Notes",
            text: Binding(
                get: { editor.wrappedValue.draft.details ?? "" },
                set: { editor.wrappedValue.draft.details = $0.isEmpty ? nil : $0 }
            ),
            // The default placeholder measured 1.7:1 on paper.
            prompt: Text("Notes").foregroundColor(Color(SemanticColorTokens.inkSecondary)),
            axis: .vertical
        )
        .lineLimit(3...)
        .focused($textFocus, equals: .notes)
        .keyboardBar(focus: $textFocus, equals: .notes)
        .accessibilityIdentifier("task.editor.notes")
    }

    private func openStep(_ stepID: UUID) {
        Haptic.pick.play()
        Task {
            await store.flushAutosave()
            if case .failed = store.mutationState {
                Haptic.fail.play()
                return
            }
            router.push(.taskDetail(stepID))
        }
    }

    private func load() async {
        await store.load()
    }
}

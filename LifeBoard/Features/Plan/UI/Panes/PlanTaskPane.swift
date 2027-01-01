import SwiftUI

@MainActor
final class PlanPaneEditor {
    weak var store: TaskEditorStore?
}

extension EnvironmentValues {
    @Entry var planPaneEditor: PlanPaneEditor? = nil
}

/// The task editor beside the day. The editor is the shell's own task screen;
/// this adds only what that screen's navigation bar holds when it is pushed.
struct PlanTaskPane: View {
    let taskID: UUID
    let selection: PlanPaneSelection
    let editor: @MainActor (UUID) -> AnyView
    let onOpenFull: (UUID) -> Void
    @State private var attached = PlanPaneEditor()
    @State private var expanding = false
    @AccessibilityFocusState private var titleHasFocus: Bool

    /// A new edition is a new editor, which reads the task again.
    private struct Edition: Hashable {
        let taskID: UUID
        let number: Int
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            editor(taskID)
                .environment(\.planPaneEditor, attached)
                .id(Edition(taskID: taskID, number: selection.edition))
        }
        .disabled(expanding)
        .planPane(String(localized: "Task"), identifier: "plan.pane.task")
        .task(id: taskID) { titleHasFocus = true }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text("Task")
                .lifeboardFont(.headline)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleHasFocus)
            Spacer(minLength: 8)
            PlanMoveButton(taskIDs: [taskID])
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            iconButton("Open full screen", systemImage: "arrow.up.left.and.arrow.down.right", identifier: "plan.pane.task.open", action: openFull)
            iconButton("Close", systemImage: "xmark", identifier: "plan.pane.task.close") {
                Haptic.pick.play()
                selection.close()
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
    }

    private func iconButton(
        _ title: LocalizedStringKey,
        systemImage: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .hoverEffect(.highlight)
        .accessibilityIdentifier(identifier)
    }

    /// The pushed editor reads from storage. Keep a failed save in the pane for retry.
    private func openFull() {
        guard !expanding, let store = attached.store, store.taskID == taskID else { return }
        Haptic.pick.play()
        expanding = true
        Task { @MainActor in
            defer { expanding = false }
            let saved = await selection.closeAfterSaving(taskID) {
                await store.flushAutosave()
                if case .failed = store.mutationState { return false }
                return attached.store === store && !store.hasUnsavedChanges
            }
            if saved { onOpenFull(taskID) }
        }
    }
}

import SwiftUI

/// One section, tag or template. Its name turns into a field in place; the
/// words stay until they are saved.
struct ProjectNameRow: View {
    let item: ProjectNameItem
    let identifier: String
    let onRename: @MainActor (String) async -> Bool
    let onDelete: @MainActor () async -> Void

    @State private var draft: String?
    @State private var isBusy = false
    @FocusState private var isFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 8) {
            if draft == nil { nameButton } else { field }
            menu
        }
        .disabled(isBusy)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(identifier).\(item.id.uuidString)")
    }

    private var nameButton: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        return Button(action: beginRename) {
            layout {
                Text(item.name)
                    .lifeboardFont(.body)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(ProjectOrganizeCopy.taskCount(item.taskCount))
                    .lifeboardFont(.support)
                    .monospacedDigit()
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Rename")
    }

    private var field: some View {
        HStack(spacing: 8) {
            TextField(
                "Name",
                text: Binding(get: { draft ?? item.name }, set: { draft = $0 }),
                prompt: Text("Name").foregroundColor(Color(SemanticColorTokens.inkSecondary))
            )
            .textInputAutocapitalization(.sentences)
            .submitLabel(.done)
            .focused($isFocused)
            .onSubmit(save)
            .onChange(of: isFocused) { _, focused in
                if focused == false { save() }
            }
            .frame(minHeight: 44)
            .accessibilityIdentifier("\(identifier).name")
            Button("Save", action: save)
                .lifeboardFont(.buttonSmall)
                .frame(minWidth: 44, minHeight: 44)
        }
        .onAppear { isFocused = true }
    }

    private var menu: some View {
        Menu {
            Button("Rename", systemImage: "pencil", action: beginRename)
            Button("Delete", systemImage: "trash", role: .destructive, action: delete)
        } label: {
            Image(systemName: "ellipsis.circle")
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Actions for \(item.name)")
    }

    private func beginRename() {
        Haptic.pick.play()
        draft = item.name
    }

    /// Return, Save and leaving the field all save. An empty or unchanged name
    /// puts the old one back.
    private func save() {
        guard let draft, isBusy == false else { return }
        let name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.isEmpty == false, name != item.name else {
            self.draft = nil
            return
        }
        isBusy = true
        Task {
            if await onRename(name) { self.draft = nil }
            isBusy = false
        }
    }

    private func delete() {
        guard isBusy == false else { return }
        draft = nil
        isBusy = true
        Task {
            await onDelete()
            isBusy = false
        }
    }
}

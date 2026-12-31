import SwiftUI

/// The closing row of a list whose archived records live one step away.
struct ArchivedCountRow: View {
    let count: Int
    let identifier: String
    let open: () -> Void

    var body: some View {
        if count > 0 {
            Button(action: open) {
                HStack(spacing: 12) {
                    Image(systemName: "archivebox")
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .accessibilityHidden(true)
                    Text("Archived · \(count)")
                        .font(.lifeboard(.headline))
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .accessibilityHidden(true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Archived, \(count)")
            .accessibilityIdentifier(identifier)
        }
    }
}

struct ArchivedItem: Identifiable, Equatable {
    let id: UUID
    let title: String
    let detail: String
}

/// Archived records, each with Restore. Closes itself once none are left.
struct ArchivedItemsSheet<Receipt: View>: View {
    let items: [ArchivedItem]
    let failure: String?
    let identifierPrefix: String
    let restore: (UUID) async -> Void
    @ViewBuilder let receipt: Receipt
    @Environment(\.dismiss) private var dismiss
    @State private var restoringID: UUID?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    receipt
                    if let failure {
                        Text(failure)
                            .font(.lifeboard(.support))
                            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    }
                    ForEach(items) { item in
                        ArchivedItemRow(
                            item: item,
                            isBusy: restoringID != nil,
                            identifier: "\(identifierPrefix).restore.\(item.id.uuidString)",
                            restore: { beginRestore(item.id) }
                        )
                    }
                }
                .padding(20)
                .lifeBoardMotion(.contentInsertion, value: items)
            }
            .accessibilityIdentifier("\(identifierPrefix).list")
            .background { GrainedCanvas() }
            .navigationTitle("Archived")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }
        }
        .onChange(of: items.isEmpty) { _, isEmpty in
            if isEmpty { dismiss() }
        }
    }

    private func beginRestore(_ id: UUID) {
        guard restoringID == nil else { return }
        restoringID = id
        Task {
            await restore(id)
            restoringID = nil
        }
    }
}

private struct ArchivedItemRow: View {
    let item: ArchivedItem
    let isBusy: Bool
    let identifier: String
    let restore: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.lifeboard(.headline))
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                Text(item.detail)
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button("Restore", action: restore)
                .buttonStyle(.lifeBoardChip)
                .frame(minHeight: 44)
                .disabled(isBusy)
                .accessibilityLabel("Restore \(item.title)")
                .accessibilityIdentifier(identifier)
        }
        .padding(16)
        .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
    }
}

/// "Routine archived" or "Routine restored", with Undo.
struct RoutineArchiveReceiptBar: View {
    let store: TrackFoundationStore

    var body: some View {
        if let receipt = store.routineArchive.shown {
            ReceiptBar(
                receipt.presentation,
                undo: { Task { await store.undoRoutineArchive() } },
                onDismiss: { store.routineArchive.hide() }
            )
            .accessibilityIdentifier("routines.archive.receipt")
        }
    }
}

struct ArchivedRoutinesSheet: View {
    let store: TrackFoundationStore

    var body: some View {
        ArchivedItemsSheet(
            items: store.archivedRoutines.map {
                ArchivedItem(id: $0.id, title: $0.title, detail: TrackSectionCopy.stepCount($0.steps.count))
            },
            failure: store.errorMessage,
            identifierPrefix: "routines.archived",
            restore: { id in
                guard let routine = store.archivedRoutines.first(where: { $0.id == id }) else { return }
                await store.restoreRoutine(routine)
            },
            receipt: { RoutineArchiveReceiptBar(store: store) }
        )
    }
}

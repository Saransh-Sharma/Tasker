import LifeBoardDomain
import LifeBoardUI
import SwiftUI

/// "Recently deleted · 3" for the journal's "…" menu. Absent when there is
/// nothing to find or the journal is locked; it shows a number and never a word that was written.
struct JournalRecentlyDeletedMenuItem: View {
    private let trash = JournalTrash.shared

    var body: some View {
        if trash.listedItems.isEmpty == false {
            Button("Recently deleted · \(trash.listedItems.count)", systemImage: "trash") { trash.requestList() }
                .accessibilityIdentifier("journal.recentlyDeleted.open")
        }
    }
}

/// What was deleted in the last thirty days, by the day it was deleted.
struct JournalTrashView: View {
    let store: JournalStore

    @State private var pendingDelete: PendingDelete?
    @State private var restored: ActionReceiptPresentation?
    @State private var isWorking = false
    @State private var restoreFailed = false
    @Environment(\.dismiss) private var dismiss

    private enum PendingDelete {
        case one(JournalTrashItem)
        case all(Int)

        var title: String {
            switch self {
            case .one(let item):
                return item.isEntry ? String(localized: "Delete this entry?") : String(localized: "Delete this day?")
            case .all(let count):
                return count == 1 ? String(localized: "Delete 1 item?") : String(localized: "Delete \(count) items?")
            }
        }
    }

    private var trash: JournalTrash { store.trash }

    private struct Group: Identifiable {
        let date: Date
        /// Newest deletion first, as `listedItems` is.
        let items: [JournalTrashItem]
        var id: Date { date }
    }

    private var groups: [Group] {
        Dictionary(grouping: trash.listedItems) { Calendar.current.startOfDay(for: $0.deletedAt) }
            .map { Group(date: $0.key, items: $0.value) }
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Recently deleted")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .safeAreaInset(edge: .bottom, spacing: 0) { receiptBar }
        }
        .task { store.settleTrash() }
        .confirmationDialog(
            pendingDelete?.title ?? "",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if $0 == false { pendingDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { pending in
            Button("Delete", role: .destructive) { delete(pending) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This can’t be undone.")
        }
        .alert("Couldn’t restore", isPresented: $restoreFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("It’s still here. Try again.")
        }
        // Journal words stay out of the app switcher.
        .privacySensitive()
    }

    @ViewBuilder
    private var content: some View {
        if trash.listedItems.isEmpty {
            StatusSurface(state: .empty, title: String(localized: "Nothing deleted"), message: "")
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(SemanticColorTokens.foundationCanvas).ignoresSafeArea())
        } else {
            List {
                Section {
                    Text("On \(DeviceNoun.this) · 30 days")
                        .font(.subheadline)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .listRowBackground(Color.clear)
                        .accessibilityIdentifier("journal.recentlyDeleted.scope")
                }
                ForEach(groups) { group in
                    Section("Deleted \(group.date.formatted(.dateTime.month(.abbreviated).day()))") {
                        ForEach(group.items) { item in
                            JournalTrashRow(
                                item: item,
                                daysLeft: item.daysLeft(at: trash.now),
                                isDisabled: isWorking,
                                onRestore: { restore(item) },
                                onDelete: { pendingDelete = .one(item) }
                            )
                        }
                    }
                }
            }
            .lifeBoardFormSurface()
            .accessibilityIdentifier("journal.recentlyDeleted")
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        ToolbarItem(placement: .primaryAction) {
            if trash.listedItems.isEmpty == false {
                Button("Delete all", role: .destructive) { pendingDelete = .all(trash.listedItems.count) }
                    .disabled(isWorking)
                    .accessibilityIdentifier("journal.recentlyDeleted.deleteAll")
            }
        }
    }

    @ViewBuilder
    private var receiptBar: some View {
        if let restored {
            ReceiptBar(restored, onDismiss: { self.restored = nil })
                .id(restored.id)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
    }

    private func restore(_ item: JournalTrashItem) {
        guard isWorking == false, trash.isUnlocked else { return }
        isWorking = true
        Task {
            let succeeded = await store.restoreFromList(item)
            isWorking = false
            guard succeeded else {
                // Said here; the journal's own alert would say it twice.
                store.errorMessage = nil
                store.errorRetry = nil
                restoreFailed = true
                Haptic.fail.play()
                return
            }
            Haptic.commit.play()
            // Its delete can no longer be undone twice.
            store.settleReceipts(in: .shared)
            restored = ActionReceiptPresentation(
                message: item.isEntry ? String(localized: "Entry restored") : String(localized: "Day restored")
            )
        }
    }

    private func delete(_ pending: PendingDelete) {
        guard trash.isUnlocked else { return }
        let succeeded: Bool
        switch pending {
        case .one(let item): succeeded = trash.remove(item.id)
        case .all: succeeded = trash.removeAll()
        }
        (succeeded ? Haptic.commit : Haptic.fail).play()
        store.settleReceipts(in: .shared)
    }
}

private struct JournalTrashRow: View {
    let item: JournalTrashItem
    let daysLeft: Int
    let isDisabled: Bool
    let onRestore: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                if let excerpt = JournalTrashExcerpt.text(for: item.day) {
                    Text(excerpt)
                        .font(.subheadline)
                        .lineLimit(2)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
                Text(daysLeft == 1 ? String(localized: "1 day left") : String(localized: "\(daysLeft) days left"))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            .accessibilityElement(children: .combine)
            AdaptiveStack(spacing: 12, stackedSpacing: 8) {
                Button("Restore", action: onRestore)
                    .buttonStyle(.lifeBoardPrimaryCompact)
                    .minimumHitTarget()
                    .accessibilityIdentifier("journal.recentlyDeleted.restore")
                Button("Delete now", role: .destructive, action: onDelete)
                    .buttonStyle(.lifeBoardChip)
                    .minimumHitTarget()
                    .accessibilityIdentifier("journal.recentlyDeleted.deleteNow")
            }
            .disabled(isDisabled)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private var title: String {
        let date = item.day.day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
        return item.isEntry ? String(localized: "Entry · \(date)") : date
    }
}

/// One line to recognise a deleted item by.
enum JournalTrashExcerpt {
    static func text(for day: JournalDayValue) -> String? {
        if let summary = day.summary, summary.isEmpty == false { return summary }
        let words = day.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
        if words.isEmpty == false { return String(words.prefix(120)) }
        if let mood = day.latestMood, mood != .none { return mood.displayName }
        if day.blocks.contains(where: { $0.kind == .audio }) { return String(localized: "Recording") }
        if day.blocks.contains(where: { $0.kind == .photo }) { return String(localized: "Photo") }
        return nil
    }
}

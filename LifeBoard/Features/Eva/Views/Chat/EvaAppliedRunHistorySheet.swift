import SwiftUI

/// What Eva applied, undid or left alone, by day. Each row names the change,
/// the cards that landed, and whether Undo is still open. Reads the store
/// that `MessageView` writes; nothing here mutates.
struct EvaAppliedRunHistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var days: [EvaAppliedRunHistoryDay] = []

    var body: some View {
        NavigationStack {
            Group {
                if days.isEmpty {
                    StatusSurface(
                        state: .noRecord,
                        title: String(localized: "Nothing applied yet"),
                        message: String(localized: "Changes you apply appear here.")
                    )
                    .padding(20)
                } else {
                    List(days) { day in
                        Section(day.title) {
                            ForEach(day.entries) { row($0) }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Applied changes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }
            }
        }
        .accessibilityIdentifier("eva.history.sheet")
        .onAppear { days = EvaAppliedRunHistoryDay.grouping(EvaAppliedRunHistoryStore.shared.entries()) }
    }

    private func row(_ entry: EvaAppliedRunHistoryEntry) -> some View {
        let isUndone = entry.undoneAt != nil
        return VStack(alignment: .leading, spacing: 4) {
            Text(entry.summary.isEmpty ? entry.prompt : entry.summary)
                .lifeboardFont(.body)
                .foregroundStyle(Color.lifeboard(isUndone ? .textSecondary : .textPrimary))
                .lineLimit(3)
            Text(entry.statusLine())
                .lifeboardFont(.meta)
                .foregroundStyle(Color.lifeboard(.textSecondary))
            // An undone change keeps its name but no longer lists what landed.
            if isUndone == false, entry.appliedCards.isEmpty == false {
                Text(entry.appliedCards.map(\.title).joined(separator: ", "))
                    .lifeboardFont(.caption1)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("eva.history.\(entry.runID.uuidString)")
    }
}

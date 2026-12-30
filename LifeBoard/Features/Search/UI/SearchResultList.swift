import LifeBoardUI
import SwiftUI

/// Results, then the locked journal, then anything that couldn’t be read.
struct SearchResultList: View {
    let results: SearchResults
    let scope: SearchScope
    let couldNotUnlock: Bool
    let onOpen: (SearchHit) -> Void
    let onUnlock: () -> Void
    let onSearchAll: () -> Void
    let onRetry: () -> Void

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            // First, because a lazy stack may never build what sits below.
            if results.hasJournal {
                Color.clear
                    .frame(height: 0)
                    .marksJournalContentVisible()
                    .accessibilityHidden(true)
            }
            if results.isIncomplete { failure }
            if results.hits.isEmpty, results.isIncomplete == false { empty }
            ForEach(results.hits) { hit in
                row(hit)
                if hit.id != results.hits.last?.id || results.showsLockedJournal {
                    OpenRowSeparator()
                }
            }
            if results.showsLockedJournal { lockedJournal }
        }
    }

    private func row(_ hit: SearchHit) -> some View {
        OpenRow(
            title: hit.title,
            metadata: hit.detail,
            accessibilityID: "search.result.\(hit.kind)",
            open: { onOpen(hit) }
        )
    }

    /// No count, and the same row whatever was typed.
    private var lockedJournal: some View {
        OpenRow(
            title: String(localized: "Journal"),
            metadata: couldNotUnlock
                ? String(localized: "Couldn’t unlock journal. Try again.")
                : String(localized: "Locked"),
            trailing: {
                Button("Unlock", action: onUnlock)
                    .buttonStyle(.lifeBoardChip)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Unlock journal")
                    .accessibilityIdentifier("search.journal.unlock")
            }
        )
        // Kept apart, so the row’s identifier does not replace the button’s.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search.journal.locked")
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: SwiftUITokens.spacing.s8) {
            Text(scope.emptyTitle)
                .lifeboardFont(.body)
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .accessibilityIdentifier("search.empty")
            if scope != .all {
                Button("Search all", action: onSearchAll)
                    .buttonStyle(.lifeBoardChip)
                    .accessibilityIdentifier("search.empty.searchAll")
            }
        }
        .padding(.vertical, SwiftUITokens.spacing.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var failure: some View {
        StatusSurface(
            state: .recoverableError,
            title: String(localized: "Couldn’t search."),
            message: "",
            density: .compact,
            actionTitle: String(localized: "Try again"),
            action: onRetry
        )
    }
}

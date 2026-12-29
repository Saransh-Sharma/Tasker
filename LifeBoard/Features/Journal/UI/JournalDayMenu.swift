import LifeBoardDomain
import SwiftUI

/// What a day's card can do, supplied by the journal screen.
struct JournalDayActions {
    let star: () -> Void
    let delete: () -> Void
    let addPhoto: () -> Void
    let addRecording: () -> Void
    let editPhoto: (JournalMediaValue) -> Void
    let moveBlock: (UUID, Int) -> Void
    let deleteBlock: (UUID) -> Void
    let editText: (UUID, String) async -> Bool
    /// Saves the day's title (`JournalDayValue.summary`); the host receipts it.
    let editTitle: (String) async -> Bool
    let setAIExclusion: ((JournalAIExclusion) -> Void)?
    let askEva: (() -> Void)?
}

/// The day's "…" menu as a list, so its order is one fact and not a layout.
enum JournalDayMenu {
    enum Item: String, Identifiable {
        case edit, addPhoto, addRecording, keepFromEva, hideFromSummaries, star, askEva, delete
        var id: String { rawValue }
    }

    static func items(
        exclusion: JournalAIExclusion, canSetExclusion: Bool, canAskEva: Bool
    ) -> [Item] {
        var items: [Item] = [.edit, .addPhoto, .addRecording]
        if canSetExclusion {
            items.append(.keepFromEva)
            // The stricter choice, once the day is already kept from Eva.
            if exclusion != .included { items.append(.hideFromSummaries) }
        }
        items.append(.star)
        if canAskEva, exclusion == .included { items.append(.askEva) }
        items.append(.delete)
        return items
    }

    static func keepingFromEva(_ isOn: Bool) -> JournalAIExclusion {
        isOn ? .excludedFromAI : .included
    }

    static func hidingFromSummaries(_ isOn: Bool) -> JournalAIExclusion {
        isOn ? .excludedFromAIAndReflection : .excludedFromAI
    }
}

/// The menu's rows, shared by the "…" button and the card header's
/// long-press menu so the two never offer different actions.
struct JournalDayMenuItems: View {
    let day: JournalDayValue
    let actions: JournalDayActions
    @Binding var isEditing: Bool

    var body: some View {
        ForEach(JournalDayMenu.items(
            exclusion: day.aiExclusion,
            canSetExclusion: actions.setAIExclusion != nil,
            canAskEva: actions.askEva != nil
        )) { item in
            row(item)
        }
    }

    @ViewBuilder
    private func row(_ item: JournalDayMenu.Item) -> some View {
        switch item {
        case .edit:
            Button(
                isEditing ? String(localized: "Done editing") : String(localized: "Edit"),
                systemImage: isEditing ? "checkmark" : "pencil"
            ) { isEditing.toggle() }
        case .addPhoto:
            Button("Add photo", systemImage: "photo", action: actions.addPhoto)
        case .addRecording:
            Button("Add recording", systemImage: "waveform", action: actions.addRecording)
        case .keepFromEva:
            Toggle("Keep from Eva", systemImage: "sparkles.slash", isOn: Binding(
                get: { day.aiExclusion != .included },
                set: { actions.setAIExclusion?(JournalDayMenu.keepingFromEva($0)) }
            ))
        case .hideFromSummaries:
            Toggle("Hide from summaries", systemImage: "eye.slash", isOn: Binding(
                get: { day.aiExclusion == .excludedFromAIAndReflection },
                set: { actions.setAIExclusion?(JournalDayMenu.hidingFromSummaries($0)) }
            ))
        case .star:
            Button(
                day.isStarred ? String(localized: "Unstar day") : String(localized: "Star day"),
                systemImage: day.isStarred ? "star.slash" : "star",
                action: actions.star
            )
        case .askEva:
            if let askEva = actions.askEva {
                Button("Ask Eva", systemImage: "bubble.left.and.text.bubble.right", action: askEva)
            }
        case .delete:
            Divider()
            // Runs at once; the host answers with a receipt and Undo.
            Button("Delete day", systemImage: "trash", role: .destructive, action: actions.delete)
        }
    }
}

struct JournalDayMenuButton: View {
    let day: JournalDayValue
    let actions: JournalDayActions
    @Binding var isEditing: Bool

    var body: some View {
        Menu {
            JournalDayMenuItems(day: day, actions: actions, isEditing: $isEditing)
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Day actions")
        .accessibilityIdentifier("journal.day.menu")
    }
}

/// The marks a day carries outside its menu: starred, and kept from Eva.
struct JournalDayMarks: View {
    let day: JournalDayValue

    var body: some View {
        if day.aiExclusion != .included {
            Label(
                day.aiExclusion == .excludedFromAI
                    ? String(localized: "Kept from Eva")
                    : String(localized: "Kept from Eva and summaries"),
                systemImage: "sparkles.slash"
            )
            .lifeboardFont(.meta)
            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            .accessibilityIdentifier("journal.day.exclusionBadge")
        }
    }
}

struct JournalDayStar: View {
    let isStarred: Bool

    var body: some View {
        if isStarred {
            Image(systemName: "star.fill")
                .font(.caption)
                .foregroundStyle(Color(SemanticColorTokens.foundationApricotInk))
                .accessibilityLabel("Starred")
        }
    }
}

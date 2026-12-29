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
    /// Opens Journal privacy, where Eva’s access is decided.
    var openPrivacy: (() -> Void)?
}

/// The day's "…" menu as a list, so its order is one fact and not a layout.
enum JournalDayMenu {
    enum Item: String, Identifiable {
        case edit, addPhoto, addRecording, keepFromEva, evaCannotRead, hideFromSummaries, star, askEva, delete
        var id: String { rawValue }
    }

    /// One row about Eva, never two: the day's own choice while Eva can read the
    /// journal, or the way to Journal privacy while no day is readable.
    static func items(
        exclusion: JournalAIExclusion, evaCanRead: Bool, canSetExclusion: Bool, canAskEva: Bool
    ) -> [Item] {
        var items: [Item] = [.edit, .addPhoto, .addRecording]
        if canSetExclusion {
            items.append(evaCanRead ? .keepFromEva : .evaCannotRead)
            // The stricter choice, once the day is already kept from Eva.
            if exclusion != .included { items.append(.hideFromSummaries) }
        }
        items.append(.star)
        if canAskEva, exclusion == .included { items.append(.askEva) }
        items.append(.delete)
        return items
    }

    /// The same gate Eva's own reads go through. Until the account has loaded,
    /// the choice stored on this device answers for the cloud.
    @MainActor
    static var evaCanRead: Bool {
        let access = EvaCloudAccessCoordinator.shared
        let hasGrant = EvaCloudAccountState.shared.consent?.grants.contains(.journal)
            ?? (access.hasConfirmedCloudConsent && access.selectedGrants.contains(.journal))
        return JournalEvaGate.resolve(
            policy: JournalPrivacyPolicyPersistence.load(from: JournalPrivacyPolicyPersistence.sharedDefaults),
            hasCloudJournalGrant: hasGrant
        ) == .open
    }

    static func receipt(from previous: JournalAIExclusion, to exclusion: JournalAIExclusion) -> String {
        switch exclusion {
        case .included: String(localized: "Visible to Eva")
        case .excludedFromAIAndReflection: String(localized: "Hidden from summaries")
        case .excludedFromAI:
            previous == .included ? String(localized: "Kept from Eva") : String(localized: "Shown in summaries")
        }
    }

    static func keepingFromEva(_ isOn: Bool) -> JournalAIExclusion {
        isOn ? .excludedFromAI : .included
    }

    static func hidingFromSummaries(_ isOn: Bool) -> JournalAIExclusion {
        isOn ? .excludedFromAIAndReflection : .excludedFromAI
    }
}

extension JournalStore {
    /// Saves who may read the day, then leaves a receipt whose Undo restores it.
    func changeEvaAccess(
        _ exclusion: JournalAIExclusion,
        for day: JournalDayValue,
        showReceipt: @escaping @MainActor (JournalReceipt?) -> Void
    ) async {
        let previous = (journalDay(id: day.id) ?? day).aiExclusion
        guard previous != exclusion else { return }
        guard await applyEvaAccess(exclusion, dayID: day.id) else {
            Haptic.fail.play()
            return
        }
        Haptic.commit.play()
        showReceipt(JournalReceipt(message: JournalDayMenu.receipt(from: previous, to: exclusion)) {
            await self.applyEvaAccess(previous, dayID: day.id)
        })
    }

    private func applyEvaAccess(_ exclusion: JournalAIExclusion, dayID: UUID) async -> Bool {
        guard let current = journalDay(id: dayID) else { return false }
        await setAIExclusion(exclusion, for: current)
        // A failed save leaves the loaded day as it was.
        return journalDay(id: dayID)?.aiExclusion == exclusion
    }
}

/// The menu's rows, shared by the "…" button and the card header's
/// long-press menu so the two never offer different actions. Plain buttons only:
/// a `Toggle` here takes the app's clay style and falls apart into dead rows.
struct JournalDayMenuItems: View {
    let day: JournalDayValue
    let actions: JournalDayActions
    @Binding var isEditing: Bool

    var body: some View {
        ForEach(JournalDayMenu.items(
            exclusion: day.aiExclusion,
            evaCanRead: JournalDayMenu.evaCanRead,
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
            choice(String(localized: "Keep from Eva"), symbol: "sparkles.slash", isOn: day.aiExclusion != .included) {
                actions.setAIExclusion?(JournalDayMenu.keepingFromEva($0))
            }
        case .evaCannotRead:
            // copy:allow(length) privacy: says that no day is readable
            Button("Eva can’t read your journal", systemImage: "lock.shield") { actions.openPrivacy?() }
        case .hideFromSummaries:
            choice(
                String(localized: "Hide from summaries"), symbol: "eye.slash",
                isOn: day.aiExclusion == .excludedFromAIAndReflection
            ) {
                actions.setAIExclusion?(JournalDayMenu.hidingFromSummaries($0))
            }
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
            // Runs at once; the host answers with a receipt and Undo.
            Button("Delete day", systemImage: "trash", role: .destructive, action: actions.delete)
        }
    }

    private func choice(
        _ title: String, symbol: String, isOn: Bool, set: @escaping (Bool) -> Void
    ) -> some View {
        Button(title, systemImage: isOn ? "checkmark" : symbol) { set(isOn == false) }
            .accessibilityAddTraits(isOn ? [.isSelected] : [])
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

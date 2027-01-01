import Foundation
import LifeBoardDomain
import LifeBoardUI
import SwiftUI

/// The lock item in a note's menu: "Lock note", or "Remove lock" once locked.
struct KnowledgeNoteLockButton: View {
    let note: KnowledgeNoteValue
    let store: KnowledgeStore

    var body: some View {
        if KnowledgeFeatureFlags.securityEnabled {
            if note.resolvedLockPolicy == .unlocked {
                Button("Lock note", systemImage: "lock") { Task { await store.lock(note) } }
            } else {
                Button("Remove lock", systemImage: "lock.open") { Task { await store.removeLock(note) } }
                    .accessibilityIdentifier("notes.lock.remove")
            }
        }
    }
}

extension KnowledgeStore {
    static var lockRemovedMessage: String { String(localized: "Lock removed") }

    /// Opens the note with the same authentication reading it asks for, then
    /// writes its content back unencrypted.
    func removeLock(_ note: KnowledgeNoteValue) async {
        do {
            let session = try await unlock(note)
            // The library's copy holds pins, favorites and moves made while
            // the note was locked; only its content comes from the sealed copy.
            var restored = note
            restored.title = session.note.title
            restored.blocks = session.note.blocks
            restored.tagIDs = session.note.tagIDs
            restored.contentVersion = session.note.contentVersion
            restored.lockPolicy = .unlocked
            restored.updatedAt = Date()
            try await writeUnlocked(restored, session: session)
            if let searchIndex {
                try? await KnowledgeIndexingService(repository: repository, searchIndex: searchIndex).upsert(restored)
            }
            await load()
            undoNotes = [restored]
            undoMessage = Self.lockRemovedMessage
            Haptic.commit.play()
        } catch { errorMessage = error.localizedDescription }
    }

    /// Locks the note again as it is now, not as it was when the lock came off.
    func undoLockRemoval() async {
        guard let removed = undoNotes.first else { return }
        await lock(notes.first { $0.id == removed.id } ?? removed)
        // A cancelled authentication leaves the note open, and Undo in place.
        guard notes.first(where: { $0.id == removed.id })?.resolvedLockPolicy != .unlocked else { return }
        undoNotes = []
        undoMessage = nil
    }

    /// The note is written last: until then it stays locked with its sealed
    /// copy intact, so a stop part way loses nothing. The sealed copy and its
    /// key are left alone; locking again replaces both.
    private func writeUnlocked(_ note: KnowledgeNoteValue, session: KnowledgeUnlockedNoteSession) async throws {
        let noteIDs = Set(try await repository.fetchKnowledgeNotes(search: nil, spaceID: nil).map(\.id))
        let links = session.links.filter {
            noteIDs.contains($0.sourceNoteID) && noteIDs.contains($0.destinationNoteID)
        }
        do {
            for attachment in session.attachments { try await repository.saveKnowledgeAttachment(attachment) }
            for link in links { try await repository.saveKnowledgeLink(link) }
            try await repository.restoreUnlockedKnowledgeNote(note, attachments: [])
        } catch {
            for attachment in session.attachments { try? await repository.deleteKnowledgeAttachment(id: attachment.id) }
            for link in links { try? await repository.deleteKnowledgeLink(id: link.id) }
            throw error
        }
    }
}

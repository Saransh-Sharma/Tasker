import LifeBoardContracts
import LifeBoardDomain
import LifeBoardPersistence
import Foundation
import Observation

extension KnowledgeStore {
    /// A removed lock intentionally retains the sealed copy. The current
    /// library row, rather than the existence of old ciphertext, controls access.
    static func mayInspect(_ note: KnowledgeNoteValue, in repository: any KnowledgeRepository) async throws -> Bool {
        guard note.resolvedLockPolicy == .unlocked else { return false }
        guard try await repository.fetchKnowledgeSecurePayload(noteID: note.id) != nil else { return true }
        let latest = try await repository.fetchKnowledgeNotes(search: nil, spaceID: note.spaceID)
        return latest.first(where: { $0.id == note.id })?.resolvedLockPolicy == .unlocked
    }

    func lock(_ note: KnowledgeNoteValue) async {
        guard let secureNotes else {
            errorMessage = String(localized: "Locked notes aren’t available.")
            return
        }
        do {
            guard try await Self.mayInspect(note, in: repository) else { throw CocoaError(.fileWriteNoPermission) }
            let attachments = try await repository.fetchKnowledgeAttachments(noteID: note.id)
            let encryptedLinks = links.filter {
                $0.sourceNoteID == note.id || $0.destinationNoteID == note.id
            }
            let envelope = try await secureNotes.lock(
                note: note,
                attachments: attachments,
                links: encryptedLinks,
                reason: "Lock “\(note.displayTitle)”"
            )
            var redacted = note
            redacted.title = ""
            redacted.blocks = []
            redacted.tagIDs = []
            redacted.lockPolicy = .deviceAuthentication
            redacted.updatedAt = Date()
            let payload = KnowledgeSecurePayloadValue(
                noteID: note.id,
                ciphertext: envelope.ciphertext,
                contentVersion: envelope.contentVersion,
                algorithmVersion: envelope.algorithmVersion,
                keyIdentifier: envelope.keyIdentifier
            )
            let secureAttachments = attachments.compactMap { attachment -> KnowledgeSecureAttachmentPayloadValue? in
                guard let ciphertext = envelope.attachmentCiphertexts[attachment.id] else { return nil }
                return .init(
                    noteID: note.id,
                    attachmentID: attachment.id,
                    ciphertext: ciphertext,
                    checksum: attachment.checksum,
                    byteCount: attachment.byteCount ?? Int64(attachment.payload.count)
                )
            }
            guard secureAttachments.count == attachments.count,
                  envelope.noteID == note.id else { throw CocoaError(.fileWriteUnknown) }
            let latest = try await repository.fetchKnowledgeNotes(search: nil, spaceID: note.spaceID)
            guard let current = latest.first(where: { $0.id == note.id }),
                  current.resolvedLockPolicy == .unlocked,
                  current.updatedAt == note.updatedAt else { throw CocoaError(.fileWriteNoPermission) }
            try await repository.lockKnowledgeNote(
                redacted: redacted,
                payload: payload,
                attachments: secureAttachments
            )
            try? await searchIndex?.remove(noteID: note.id)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func unlock(_ note: KnowledgeNoteValue) async throws -> KnowledgeUnlockedNoteSession {
        guard let secureNotes,
              let (payload, attachments) = try await repository.fetchKnowledgeSecurePayload(noteID: note.id) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        let envelope = KnowledgeSecureEnvelope(
            noteID: note.id,
            keyIdentifier: payload.keyIdentifier,
            algorithmVersion: payload.algorithmVersion,
            contentVersion: payload.contentVersion,
            ciphertext: payload.ciphertext,
            attachmentCiphertexts: Dictionary(uniqueKeysWithValues: attachments.map { ($0.attachmentID, $0.ciphertext) })
        )
        let unlocked = try await secureNotes.unlock(envelope, reason: "Unlock this note")
        return .init(
            note: unlocked.0,
            attachments: unlocked.1,
            links: unlocked.2,
            keyIdentifier: payload.keyIdentifier
        )
    }

    func saveLocked(_ session: KnowledgeUnlockedNoteSession) async throws {
        guard let secureNotes else { throw CocoaError(.featureUnsupported) }
        guard let (stored, _) = try await repository.fetchKnowledgeSecurePayload(noteID: session.note.id),
              stored.keyIdentifier == session.keyIdentifier,
              stored.contentVersion == (session.note.contentVersion ?? 1) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        var note = session.note
        note.lockPolicy = .deviceAuthentication
        note.updatedAt = Date()
        note.contentVersion = max(1, note.contentVersion ?? 1) + 1
        let envelope = try await secureNotes.reseal(
            note: note,
            attachments: session.attachments,
            links: session.links,
            keyIdentifier: session.keyIdentifier
        )
        var redacted = note
        redacted.title = ""
        redacted.blocks = []
        redacted.tagIDs = []
        let payload = KnowledgeSecurePayloadValue(
            noteID: note.id,
            ciphertext: envelope.ciphertext,
            contentVersion: envelope.contentVersion,
            algorithmVersion: envelope.algorithmVersion,
            keyIdentifier: envelope.keyIdentifier
        )
        let secureAttachments = session.attachments.compactMap { attachment -> KnowledgeSecureAttachmentPayloadValue? in
            guard let ciphertext = envelope.attachmentCiphertexts[attachment.id] else { return nil }
            return .init(
                noteID: note.id,
                attachmentID: attachment.id,
                ciphertext: ciphertext,
                checksum: attachment.checksum,
                byteCount: attachment.byteCount ?? Int64(attachment.payload.count)
            )
        }
        guard secureAttachments.count == session.attachments.count,
              envelope.contentVersion == note.contentVersion else { throw CocoaError(.fileWriteUnknown) }
        let latest = try await repository.fetchKnowledgeNotes(search: nil, spaceID: session.note.spaceID)
        guard latest.first(where: { $0.id == note.id })?.resolvedLockPolicy == .deviceAuthentication else {
            throw CocoaError(.fileWriteNoPermission)
        }
        try await repository.lockKnowledgeNote(redacted: redacted, payload: payload, attachments: secureAttachments)
    }
}


/// One writer per open protected note. A debounce can be cancelled without
/// cancelling a seal that is already in progress. Close joins the same write.
@MainActor
@Observable
final class LockedNoteWrites {
    private(set) var revision = 0
    private(set) var saved = 0
    private(set) var failure: String?
    private(set) var writing = false
    @ObservationIgnored private var active: Task<Bool, Never>?
    var dirty: Bool { revision != saved }

    func edited() {
        revision += 1
        failure = nil
    }

    func flush(_ persist: @escaping @MainActor () async throws -> Void) async -> Bool {
        if let active { return await active.value }
        guard dirty else { return true }
        writing = true
        failure = nil
        let task = Task { @MainActor in
            defer {
                self.active = nil
                self.writing = false
            }
            while self.dirty {
                let version = self.revision
                do {
                    try await persist()
                    self.saved = version
                } catch {
                    self.failure = String(localized: "Couldn’t save. Your edits are still here.")
                    return false
                }
            }
            return true
        }
        active = task
        return await task.value
    }
}

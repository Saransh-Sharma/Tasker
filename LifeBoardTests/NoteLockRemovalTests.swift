import LifeBoardDomain
import XCTest
@testable import KnowledgeFeature
@testable import LifeBoard

@MainActor
final class NoteLockRemovalTests: XCTestCase {
    /// Seals notes as plain JSON and refuses while `isAllowed` is false.
    private actor FakeSecureNotes: KnowledgeSecureNoteService {
        struct Refused: Error {}
        struct Sealed: Codable {
            var note: KnowledgeNoteValue
            var attachments: [KnowledgeAttachmentValue]
            var links: [KnowledgeLinkValue]
        }

        private var isAllowed = true
        private(set) var unlockRequests = 0

        func allow(_ value: Bool) { isAllowed = value }

        func lock(
            note: KnowledgeNoteValue, attachments: [KnowledgeAttachmentValue],
            links: [KnowledgeLinkValue], reason: String
        ) throws -> KnowledgeSecureEnvelope {
            guard isAllowed else { throw Refused() }
            return try seal(note, attachments, links)
        }

        func unlock(_ envelope: KnowledgeSecureEnvelope, reason: String) throws
            -> (KnowledgeNoteValue, [KnowledgeAttachmentValue], [KnowledgeLinkValue]) {
            unlockRequests += 1
            guard isAllowed else { throw Refused() }
            let sealed = try JSONDecoder().decode(Sealed.self, from: envelope.ciphertext)
            return (sealed.note, sealed.attachments, sealed.links)
        }

        func reseal(
            note: KnowledgeNoteValue, attachments: [KnowledgeAttachmentValue],
            links: [KnowledgeLinkValue], keyIdentifier: String
        ) throws -> KnowledgeSecureEnvelope {
            try seal(note, attachments, links)
        }

        func deleteKey(identifier: String) {}

        private func seal(
            _ note: KnowledgeNoteValue, _ attachments: [KnowledgeAttachmentValue], _ links: [KnowledgeLinkValue]
        ) throws -> KnowledgeSecureEnvelope {
            let sealed = Sealed(note: note, attachments: attachments, links: links)
            return KnowledgeSecureEnvelope(
                noteID: note.id, keyIdentifier: note.id.uuidString, algorithmVersion: 1, contentVersion: note.contentVersion ?? 1,
                ciphertext: try JSONEncoder().encode(sealed),
                attachmentCiphertexts: Dictionary(uniqueKeysWithValues: attachments.map { ($0.id, $0.payload) })
            )
        }
    }

    private let secure = FakeSecureNotes()

    /// A store holding one locked note with one attachment.
    private func makeLockedStore() async throws -> (store: KnowledgeStore, noteID: UUID) {
        let repository = try await TrackTestRepository.make()
        let store = KnowledgeStore(repository: repository, secureNotes: secure)
        await store.load()
        let spaceID = try XCTUnwrap(store.selectedSpaceID)
        let noteID = UUID()
        await store.save(KnowledgeNoteValue(
            id: noteID, spaceID: spaceID, title: "Safe code",
            blocks: [KnowledgeBlockValue(noteID: noteID, text: "4 9 2")]
        ))
        try await repository.saveKnowledgeAttachment(KnowledgeAttachmentValue(
            noteID: noteID, kind: "txt", fileName: "code.txt", payload: Data("492".utf8)
        ))
        await store.lock(try note(noteID, in: store))
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(try note(noteID, in: store).resolvedLockPolicy, .deviceAuthentication)
        return (store, noteID)
    }

    private func note(_ id: UUID, in store: KnowledgeStore) throws -> KnowledgeNoteValue {
        try XCTUnwrap(store.notes.first { $0.id == id })
    }

    func testStaleLockedSessionCannotReplaceNewerCiphertextOrCreatePlaintextDraft() async throws {
        let (store, id) = try await makeLockedStore()
        let placeholder = try note(id, in: store)
        var first = try await store.unlock(placeholder)
        var stale = first
        first.note.title = "Newest title"
        stale.note.title = "Old window"
        try await store.saveLocked(first)
        do {
            try await store.saveLocked(stale)
            XCTFail("Stale ciphertext replaced a newer revision")
        } catch {}
        do {
            try await store.repository.saveKnowledgeDraft(.init(noteID: id, snapshot: Data("Old window".utf8)))
            XCTFail("A stale editor must not write a plaintext draft")
        } catch {}
        let draft = try await store.repository.fetchKnowledgeDraft(noteID: id)
        XCTAssertNil(draft)
        let stored = try await store.unlock(placeholder)
        XCTAssertEqual(stored.note.title, "Newest title")
        XCTAssertEqual(stored.attachments.map(\.payload), [Data("492".utf8)])
        let visible = try await KnowledgeStore.mayInspect(stale.note, in: store.repository)
        XCTAssertFalse(visible)
    }

    func testReferenceAccessFollowsLockRemovalEvenWhenCiphertextRemains() async throws {
        let (store, id) = try await makeLockedStore()
        let placeholder = try note(id, in: store)
        await store.removeLock(placeholder)
        let sealed = try await store.repository.fetchKnowledgeSecurePayload(noteID: id)
        XCTAssertNotNil(sealed)
        let opened = try note(id, in: store)
        let authorized = try await KnowledgeStore.mayInspect(opened, in: store.repository)
        XCTAssertTrue(authorized)
        await store.lock(opened)
        let revoked = try await KnowledgeStore.mayInspect(opened, in: store.repository)
        XCTAssertFalse(revoked)
    }

    func testRemovingALockNeedsAuthentication() async throws {
        let (store, noteID) = try await makeLockedStore()

        await secure.allow(false)
        await store.removeLock(try note(noteID, in: store))
        XCTAssertEqual(try note(noteID, in: store).resolvedLockPolicy, .deviceAuthentication)
        XCTAssertEqual(try note(noteID, in: store).title, "")
        XCTAssertNil(store.undoMessage)
        XCTAssertNotNil(store.errorMessage)

        await secure.allow(true)
        await store.removeLock(try note(noteID, in: store))
        let opened = try note(noteID, in: store)
        XCTAssertEqual(opened.resolvedLockPolicy, .unlocked)
        XCTAssertEqual(opened.title, "Safe code")
        XCTAssertEqual(opened.plainText, "4 9 2")
        XCTAssertEqual(store.undoMessage, "Lock removed")
        let attachments = try await store.repository.fetchKnowledgeAttachments(noteID: noteID)
        XCTAssertEqual(attachments.map(\.payload), [Data("492".utf8)])
        let requests = await secure.unlockRequests
        XCTAssertEqual(requests, 2)
    }

    func testUndoLocksAgain() async throws {
        let (store, noteID) = try await makeLockedStore()
        await store.removeLock(try note(noteID, in: store))

        await store.undoLastMutation()

        let locked = try note(noteID, in: store)
        XCTAssertEqual(locked.resolvedLockPolicy, .deviceAuthentication)
        XCTAssertEqual(locked.title, "")
        XCTAssertNil(store.undoMessage)
        let session = try await store.unlock(locked)
        XCTAssertEqual(session.note.title, "Safe code")
        XCTAssertEqual(session.attachments.count, 1)
    }

    func testRefusedUndoKeepsTheReceipt() async throws {
        let (store, noteID) = try await makeLockedStore()
        await store.removeLock(try note(noteID, in: store))

        await secure.allow(false)
        await store.undoLastMutation()

        XCTAssertEqual(try note(noteID, in: store).resolvedLockPolicy, .unlocked)
        XCTAssertEqual(store.undoMessage, "Lock removed")
    }
}

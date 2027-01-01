import LifeBoardContracts
import XCTest
@testable import LifeBoard

/// A link from the share sheet becomes the task's notes. Its title is the
/// page's, or where the link leads.
@MainActor
final class SharedCaptureCommitTests: XCTestCase {
    private let link = URL(string: "https://example.com/guides/desk?ref=1")!

    func testShareRetryFindsExistingCaptureAfterLostAcknowledgement() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Inbox.json")
        let id = UUID()
        let time = Date(timeIntervalSince1970: 1_801_000_000)
        let capture = try XCTUnwrap(PendingCapture.shared(
            title: "Corrected caption", text: "Source", url: link, sourceTitle: nil,
            id: id, createdAt: time
        ))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(PendingCaptureInbox.upsert([capture], at: file))
        let next = try XCTUnwrap(PendingCapture.shared(title: "Second", text: nil, url: nil, sourceTitle: nil))
        XCTAssertTrue(PendingCaptureInbox.upsert([next], at: file))
        XCTAssertTrue(PendingCaptureInbox.upsert([capture], at: file))
        let reopened = PendingCaptureInbox.read(from: file)
        XCTAssertEqual(reopened.map(\.id), [id, next.id])
        XCTAssertEqual(reopened.first?.createdAt, time)
        XCTAssertEqual(reopened.first?.rawText, "Corrected caption")
        XCTAssertEqual(reopened.first?.taskNotes, "Source\n" + link.absoluteString)
    }

    func testLinkGoesToNotes() async throws {
        let capture = try XCTUnwrap(PendingCapture.shared(
            title: PendingCapture.sharedTitle(sourceTitle: "Desk guide", text: nil, url: link),
            text: nil,
            url: link,
            sourceTitle: "Desk guide"
        ))
        XCTAssertEqual(capture.rawText, "Desk guide")

        let request = try await filed(capture)

        XCTAssertEqual(request.title, "Desk guide")
        XCTAssertEqual(request.details, link.absoluteString)
        let stored = CoreDataInboxTaskWriter.createRequest(for: request, projectID: UUID(), tagIDs: [], context: nil)
        XCTAssertEqual(stored.title, "Desk guide")
        XCTAssertEqual(stored.details, link.absoluteString)
    }

    func testTitleIsNeverTheLink() {
        let address = link.absoluteString
        XCTAssertEqual(PendingCapture.sharedTitle(sourceTitle: nil, text: nil, url: link), "example.com")
        XCTAssertEqual(PendingCapture.sharedTitle(sourceTitle: address, text: address, url: link), "example.com")
        XCTAssertEqual(PendingCapture.sharedTitle(sourceTitle: nil, text: "Desk guide \(address)", url: link), "Desk guide")
        XCTAssertEqual(PendingCapture.sharedTitle(sourceTitle: nil, text: "Buy a desk\nand a lamp", url: nil), "Buy a desk")
        XCTAssertEqual(PendingCapture.shared(title: " ", text: nil, url: link, sourceTitle: nil)?.rawText, "example.com")
    }

    func testWordsSharedWithALinkAreKeptOnce() {
        let address = link.absoluteString
        func notes(_ text: String?) -> String? {
            PendingCapture.shared(title: "Desk guide", text: text, url: link, sourceTitle: nil)?.taskNotes
        }
        XCTAssertEqual(notes("Oak is best"), "Oak is best\n\(address)")
        XCTAssertEqual(notes("Oak is best \(address)"), "Oak is best \(address)")
        XCTAssertEqual(notes("Desk guide"), address)
        XCTAssertEqual(notes(address), address)
    }

    func testTextWithoutALinkIsStillTheCapture() throws {
        let capture = try XCTUnwrap(PendingCapture.shared(
            title: "Buy a desk", text: "Oak is best", url: nil, sourceTitle: nil
        ))
        XCTAssertEqual(capture.rawText, "Buy a desk\nOak is best")
        XCTAssertNil(capture.taskNotes)
        XCTAssertNil(PendingCapture.shared(title: " ", text: nil, url: nil, sourceTitle: nil))
    }

    /// Queued by an earlier version, with the link written under the title.
    func testEarlierSharedCaptureMovesItsLinkToNotes() async throws {
        let request = try await filed(PendingCapture(
            rawText: "Desk guide\n\(link.absoluteString)", source: "share-extension", sharedURL: link
        ))
        XCTAssertEqual(request.title, "Desk guide")
        XCTAssertEqual(request.details, link.absoluteString)
    }

    private func filed(_ capture: PendingCapture) async throws -> InboxCaptureCommitRequest {
        let items = try await InboxReader(openTasks: { [] }, pendingCaptures: { [capture] }).items(for: InboxQuery())
        let item = try XCTUnwrap(items.first)
        let planning = SharedCapturePlanningFake()
        let store = InboxStore(
            reader: InboxReader(openTasks: { [] }, pendingCaptures: { [capture] }),
            planningRepository: planning,
            mutationRepository: planning
        )
        return try XCTUnwrap(store.reviewDraft(for: item)).commitRequest
    }
}

private struct SharedCapturePlanningFake: PlanningRepository, PlanningMutationRepository {
    private struct Unsupported: Error {}

    func fetchTaskMetadata(taskIDs: Set<UUID>?) async throws -> [PlanningTaskMetadata] { [] }
    func saveTaskMetadata(_ value: PlanningTaskMetadata) async throws {}
    func saveTaskMetadata(_ values: [PlanningTaskMetadata]) async throws {}
    func prepare(_ mutation: PlanMutation, source: String, summary: String) async throws -> PlanMutationReceipt {
        throw Unsupported()
    }
    func apply(receiptID: UUID) async throws {}
    func undo(receiptID: UUID) async throws {}
    func hasAppliedReceipt(source: String) async throws -> Bool { false }
    func fetchMutationReceipts(since: Date?) async throws -> [PlanningReceiptRecord] { [] }
}

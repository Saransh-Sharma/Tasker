import XCTest
import UserNotifications
@testable import LifeBoard

@MainActor
final class FastingTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    func testFastingNotificationsRespectEditsAndKeepTheNotePrivate() throws {
        var session = FastingSessionValue(
            startedAt: start, targetDuration: 3_600,
            reminderOffsets: [0, 60, 1_800, 1_800, 3_600, 7_200], updatedAt: start
        )
        session.note = "Private detail"
        let notifications = FastingReminderScheduler.notifications(for: session, now: start.addingTimeInterval(60))
        XCTAssertEqual(notifications.count, 2)
        let first = try XCTUnwrap(notifications.first?.request)
        XCTAssertEqual((first.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval, 1_740)
        XCTAssertEqual(first.content.threadIdentifier, "lifeboard.fasting")
        XCTAssertEqual(NotificationSubjectLink.url(from: first.content.userInfo)?.absoluteString, "lifeboard://fasting")
        XCTAssertFalse(first.content.body.contains("Private detail"))
        XCTAssertEqual(notifications.last?.request.content.body, "Target time reached")
        session.endedAt = start.addingTimeInterval(3_000)
        XCTAssertTrue(FastingReminderScheduler.notifications(for: session, now: start).isEmpty)
    }

    func testStaleFastingReviewCannotExtendAlreadyClosedSession() async throws {
        let repository = try await TrackTestRepository.make()
        let editor = FastingRepositoryAdapter(repository: repository)
        let clock = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-30T20:00:00Z"))
        let open = FastingSessionValue(startedAt: clock, targetDuration: 43_200,
                                       reminderOffsets: [39_600], updatedAt: clock)
        try await editor.saveFastingSession(open, replacing: nil)
        var preview = open
        preview.endedAt = clock.addingTimeInterval(44_100)
        var closed = open
        closed.endedAt = clock.addingTimeInterval(43_200)
        closed.updatedAt = closed.endedAt
        closed.completionKind = .planned
        closed.reminderOffsets = []
        try await repository.saveFastingSession(closed, replacing: open)
        do {
            try await editor.saveFastingSession(preview, replacing: open)
            XCTFail("A delayed correction cannot extend the committed fast")
        } catch FastingTimerStoreError.changedSinceEdit {}
        let saved = try await repository.fetchFastingSessions(limit: 5)
        XCTAssertEqual(saved, [closed])
        XCTAssertEqual(saved.first?.elapsed(), 43_200)
        XCTAssertEqual(saved.first?.reminderOffsets, [])
    }

    func testConcurrentFastingStartsAcrossStoresInsertOnlyOneSession() async throws {
        let container = try await TrackTestRepository.makeContainer()
        let attempts = [CoreDataLifeBoardPhaseIIRepository(container: container),
                        CoreDataLifeBoardPhaseIIRepository(container: container)]
        let clock = start
        let winners = try await withThrowingTaskGroup(of: UUID?.self) { group in
            for repository in attempts {
                group.addTask {
                    let fast = FastingSessionValue(startedAt: clock, updatedAt: clock)
                    do {
                        try await repository.saveFastingSession(fast, replacing: nil)
                        return fast.id
                    } catch FastingTimerStoreError.alreadyActive { return nil }
                }
            }
            var ids = [UUID]()
            for try await id in group {
                if let id { ids.append(id) }
            }
            return ids
        }
        let saved = try await attempts[0].fetchFastingSessions(limit: 5)
        XCTAssertEqual(winners.count, 1)
        XCTAssertEqual(saved.map(\.id), winners)
    }

    func testCorrectionFromAStaleRunningEditorCannotReopenAFinishedFast() async throws {
        let store = try await makeStore()
        let original = try await store.start(targetDuration: 16 * 3600, at: start)
        let finished = try await store.finishWithReceipt(at: start.addingTimeInterval(1_800))
        do {
            _ = try await store.moveStart(of: original, to: start.addingTimeInterval(-900))
            XCTFail("A stale editor must not reopen a finished interval")
        } catch FastingTimerStoreError.changedSinceEdit {}
        let sessions = try await store.sessions()
        XCTAssertEqual(sessions, [finished.ended])
    }

    func testEarlierUndoDoesNotOverwriteTheLatestStartTime() async throws {
        let store = try await makeStore()
        let session = try await store.start(targetDuration: 16 * 3_600, at: start)
        let older = try await store.moveStart(of: session, to: start.addingTimeInterval(-600))
        let latest = try await store.moveStart(of: older.after, to: start.addingTimeInterval(-900))
        do {
            try await store.undo(older)
            XCTFail("Old receipt must leave the new start time intact")
        } catch FastingTimerStoreError.changedSinceEdit {}
        let current = try await store.activeSession()
        XCTAssertEqual(current, latest.after)
    }

    func testReceiptDurationIsFixed() async throws {
        let store = try await makeStore()
        _ = try await store.start(targetDuration: 16 * 3_600, at: start)
        let receipt = try await store.finishWithReceipt(at: start.addingTimeInterval(16 * 3_600))

        XCTAssertNil(receipt.before.endedAt, "Undo needs the fast as it was")
        let shown = receipt.presentation
        XCTAssertEqual(shown.detail, LifeBoardDuration.text(minutes: 960))
        try await _Concurrency.Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(receipt.presentation, shown)
    }

    func testEditingTheStartWhileRunning() async throws {
        let store = try await makeStore()
        let session = try await store.start(targetDuration: 16 * 3_600, at: start)
        let earlier = start.addingTimeInterval(-3_600)
        try await store.moveStart(of: session, to: earlier)

        let found = try await store.activeSession()
        let running = try XCTUnwrap(found, "Still running")
        XCTAssertEqual(running.id, session.id)
        XCTAssertEqual(running.startedAt, earlier)
        XCTAssertEqual(running.targetEnd, earlier.addingTimeInterval(16 * 3_600))
        XCTAssertNil(running.completionKind)

        let receipt = try await store.finishWithReceipt(at: start.addingTimeInterval(15 * 3_600))
        XCTAssertEqual(receipt.ended.completionKind, .planned)
    }

    func testTheLastTargetRepeats() {
        XCTAssertNil(FastingRepeat.last(in: []))
        let older = FastingSessionValue(startedAt: start, endedAt: start.addingTimeInterval(60), targetDuration: 12 * 3_600)
        let newer = FastingSessionValue(
            startedAt: start.addingTimeInterval(86_400), endedAt: start.addingTimeInterval(90_000),
            targetDuration: 16 * 3_600, reminderOffsets: [15 * 3_600]
        )
        let open = FastingSessionValue(startedAt: start.addingTimeInterval(200_000), endedAt: start.addingTimeInterval(200_060))
        let last = FastingRepeat.last(in: [open, older, newer])
        XCTAssertEqual(last, FastingRepeat(target: 16 * 3_600, reminderOffsets: [15 * 3_600]))
        XCTAssertEqual(last?.title, "Start \(LifeBoardDuration.text(minutes: 960))")
    }

    /// Needs the `fastingSessionID` line in `NotificationSubjectLink`.
    func testTheReminderOpensFasting() {
        let link = NotificationSubjectLink.url(from: ["fastingSessionID": UUID().uuidString])
        XCTAssertEqual(link?.absoluteString, "lifeboard://fasting")
    }

    private func makeStore() async throws -> FastingTimerStore {
        FastingTimerStore(repository: FastingRepositoryAdapter(repository: try await TrackTestRepository.make()))
    }
}

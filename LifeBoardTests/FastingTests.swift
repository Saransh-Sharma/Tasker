import XCTest
@testable import LifeBoard

@MainActor
final class FastingTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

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

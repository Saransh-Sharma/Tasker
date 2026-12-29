import XCTest
@testable import LifeBoard

/// One tap starts focus, with no setup sheet.
final class FocusQuickStartTests: XCTestCase {
    func testUsesTheEstimateOrTwentyFive() async throws {
        for (estimate, expected) in [(1_800, 1_800), (nil, 1_500), (0, 1_500)] as [(TimeInterval?, TimeInterval)] {
            let fixture = FocusCommandsFixture()
            defer { fixture.removeFiles() }
            let taskID = UUID()
            let blockID = UUID()

            let outcome = await FocusQuickStart(commands: fixture.commands)
                .start(taskID: taskID, estimate: estimate, timeBlockID: blockID)

            let active = try await fixture.repository.activeSession()
            let session = try XCTUnwrap(active)
            XCTAssertEqual(outcome, .started(session.id))
            XCTAssertEqual(session.taskID, taskID)
            XCTAssertEqual(session.timeBlockID, blockID)
            XCTAssertEqual(session.targetDuration, expected)
        }
    }

    func testASessionAlreadyRunningIsOpenedNotReplaced() async throws {
        let fixture = FocusCommandsFixture()
        defer { fixture.removeFiles() }
        let quickStart = FocusQuickStart(commands: fixture.commands)
        let firstTask = UUID()
        let first = await quickStart.start(taskID: firstTask, estimate: 1_800)
        let firstID = try XCTUnwrap(first.sessionID)

        let second = await quickStart.start(taskID: UUID(), estimate: 600)

        XCTAssertEqual(second, .alreadyRunning(firstID))
        XCTAssertEqual(second.sessionID, firstID)
        let sessions = try await fixture.repository.sessions(since: nil)
        XCTAssertEqual(sessions.map(\.taskID), [firstTask])
        XCTAssertEqual(sessions.first?.targetDuration, 1_800)
    }
}

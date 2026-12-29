import XCTest
@testable import LifeBoard

/// Only a pause someone chose is an interruption.
final class FocusInterruptionTests: XCTestCase {
    /// One round of 25 + 5 minutes, paused after `elapsed`.
    private func interruptions(pausedAfter elapsed: TimeInterval, reason: String? = nil) async throws -> Int {
        let fixture = FocusCommandsFixture()
        defer { fixture.removeFiles() }
        let start = Date()
        let started = try await fixture.commands.start(.init(
            mode: .pomodoro(focus: 1_500, breakDuration: 300, rounds: 1), startedAt: start
        ))
        let paused = try await fixture.commands.pause(
            sessionID: started.session.id,
            interruptionReason: reason,
            at: start.addingTimeInterval(elapsed)
        )
        XCTAssertEqual(paused.session.state, .paused)
        return paused.session.interruptionCount
    }

    func testPomodoroEndIsNotAnInterruption() async throws {
        let atTheEnd = try await interruptions(pausedAfter: 1_800)
        XCTAssertEqual(atTheEnd, 0)
    }

    func testAChosenPomodoroPauseStillCounts() async throws {
        let early = try await interruptions(pausedAfter: 1_600)
        XCTAssertEqual(early, 1)
        let logged = try await interruptions(pausedAfter: 1_800, reason: "Lost focus")
        XCTAssertEqual(logged, 1)
    }

    /// Commands stored before pauses carried a reason must still decode.
    func testACommandWithoutAReasonDecodes() throws {
        let command = FocusSessionCommand(sessionID: UUID(), kind: .pause)
        let data = try JSONEncoder().encode(command)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("pauseReason"))
        XCTAssertNil(try JSONDecoder().decode(FocusSessionCommand.self, from: data).pauseReason)
    }
}

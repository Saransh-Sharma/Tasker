import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// The clock is worked out from stored dates, so time away from the app
/// counts exactly.
@MainActor
final class FocusTimingTests: XCTestCase {
    // Whole seconds: the companion's file drops fractions.
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func remaining(_ session: FocusSessionV2, _ companion: FocusSessionCompanion?, at date: Date) -> TimeInterval {
        FocusClock.display(session: session, companion: companion, at: date).value
    }

    func testMinutesInTheBackgroundAreCounted() {
        let session = FocusSessionV2(targetDuration: 1_800, startedAt: start, accumulatedPauseDuration: 120)
        let companion = FocusSessionCompanion(sessionID: session.id, mode: .countdown(duration: 1_800))
        var clock = start.addingTimeInterval(120 + 300)
        XCTAssertEqual(remaining(session, companion, at: clock), 1_500, accuracy: 0.001)

        // Twelve minutes with nothing running, then a return.
        clock.addTimeInterval(12 * 60)
        XCTAssertEqual(remaining(session, companion, at: clock), 780, accuracy: 0.001)

        clock.addTimeInterval(60 * 60)
        XCTAssertEqual(remaining(session, companion, at: clock), 0)
    }

    func testAPausedPomodoroStandsStillAndKeepsItsPhase() async throws {
        let fixture = FocusCommandsFixture()
        defer { fixture.removeFiles() }
        let started = try await fixture.commands.start(.init(
            mode: .pomodoro(focus: 1_500, breakDuration: 300, rounds: 2), startedAt: start
        ))
        let id = started.session.id
        let paused = try await fixture.commands.pause(sessionID: id, at: start.addingTimeInterval(600))
        XCTAssertEqual(remaining(paused.session, paused.companion, at: start.addingTimeInterval(1_200)), 900, accuracy: 0.001)

        let resume = UUID()
        let back = start.addingTimeInterval(1_200)
        let resumed = try await fixture.commands.resume(sessionID: id, at: back, commandID: resume)
        XCTAssertEqual(remaining(resumed.session, resumed.companion, at: back), 900, accuracy: 0.001)

        let replayed = try await fixture.commands.resume(sessionID: id, at: back.addingTimeInterval(60), commandID: resume)
        XCTAssertEqual(replayed.companion?.pomodoroPhase, resumed.companion?.pomodoroPhase)
    }

    func testTheSettledDialShowsTheRecordedTime() {
        // The surface's copy, read at the start.
        let opened = FocusSessionV2(targetDuration: 1_500, startedAt: start)
        let receipt = FocusExecutionReceipt(
            sessionID: opened.id, taskID: nil, timeBlockID: nil, targetDuration: 1_800,
            actualFocusedDuration: 1_200, interruptionCount: 1, outcome: .completed,
            energyAfter: nil, reflection: nil, startedAt: start, endedAt: start.addingTimeInterval(3_600)
        )
        let settled = opened.settled(with: receipt)
        XCTAssertEqual(remaining(settled, nil, at: start.addingTimeInterval(9_000)), 1_200, accuracy: 0.001)
    }

    func testEndedSessionsBecomePastBlocksAtTheirRealTimes() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let nine = try XCTUnwrap(calendar.date(from: DateComponents(year: 2030, month: 3, day: 4, hour: 9)))
        let day = PlanningDay(date: nine, timeZone: calendar.timeZone, calendar: calendar)
        func session(_ offset: TimeInterval, minutes: Double, waited: TimeInterval = 0) -> FocusSessionV2 {
            let startedAt = nine.addingTimeInterval(offset)
            return FocusSessionV2(
                targetDuration: 1_800, state: .ended, startedAt: startedAt,
                endedAt: startedAt.addingTimeInterval(minutes * 60 + waited), accumulatedPauseDuration: waited
            )
        }
        // Finished two hours after its time ran out.
        let morning = session(0, minutes: 30, waited: 7_200)
        let noon = session(10_800, minutes: 20)
        let running = FocusSessionV2(targetDuration: 1_800, startedAt: nine)
        let sessions = [noon, morning, morning, session(3_600, minutes: 0.5), session(-86_400, minutes: 30), running]

        let blocks = FocusTimelineBlock.blocks(from: sessions, on: day, calendar: calendar) {
            $0.id == noon.id ? "Write spec" : nil
        }
        XCTAssertEqual(blocks.map(\.id), [morning.id, noon.id])
        XCTAssertEqual(blocks.map(\.title), ["Focus", "Write spec"])
        XCTAssertEqual(blocks.first?.startAt, nine)
        XCTAssertEqual(blocks.first?.endAt, nine.addingTimeInterval(1_800))
        XCTAssertEqual(blocks.first?.lengthText, "30 min")
    }
}

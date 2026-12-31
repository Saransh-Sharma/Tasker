import XCTest
@testable import LifeBoard

/// "Ends 7:42 AM" is a promise, so it shows only when something times it.
@MainActor
final class RoutineEndTimeTests: XCTestCase {
    private let service = DefaultRoutineExecutionService()
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testAnUntimedStepShowsNoEnd() {
        let run = service.begin(workout, at: start)
        XCTAssertEqual(RoutineRunnerCopy.header(run, at: start), "Workout · 1 of 3")
    }

    func testTheEndShowsWhileTheTimerRuns() {
        var run = service.begin(workout, at: start)
        run = service.apply(command: .advance(response: "Walk", idempotencyKey: "1"), to: run, at: start).run
        let time = start.addingTimeInterval(20 * 60).formatted(date: .omitted, time: .shortened)
        XCTAssertEqual(RoutineRunnerCopy.header(run, at: start), "Workout · 2 of 3 · Ends \(time)")

        let late = start.addingTimeInterval(21 * 60)
        XCTAssertEqual(RoutineRunnerCopy.header(run, at: late), "Workout · 2 of 3", "The timer ran out")

        run = service.apply(command: .advance(response: nil, idempotencyKey: "2"), to: run, at: late).run
        XCTAssertEqual(RoutineRunnerCopy.header(run, at: late), "Workout · 3 of 3")
    }

    private var workout: RoutineDefinition {
        RoutineDefinition(title: "Workout", steps: [
            .init(title: "Plan the workout", kind: .checkIn, ordinal: 0),
            .init(title: "Work out", kind: .timer, ordinal: 1, duration: 20 * 60),
            .init(title: "Cool down", kind: .checkIn, ordinal: 2)
        ])
    }
}

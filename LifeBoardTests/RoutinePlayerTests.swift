import XCTest
@testable import LifeBoard

@MainActor
final class RoutinePlayerTests: XCTestCase {
    private let service = DefaultRoutineExecutionService()
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testEndTimeFollowsSkipsAndExtensions() {
        var run = service.begin(makeRoutine(), at: start)
        XCTAssertEqual(run.projectedEnd(at: start), at(minutes: 12))

        // Two minutes in, a minute more moves the end by one.
        run = run.extendingCurrentStep(by: 60, at: at(minutes: 2))
        XCTAssertEqual(run.currentStepTimeLeft(at: at(minutes: 2)), 3 * 60)
        XCTAssertEqual(run.projectedEnd(at: at(minutes: 2)), at(minutes: 13))

        // Skipping gives back what was left of the step.
        run = service.apply(command: .skip(reason: "", idempotencyKey: "1"), to: run, at: at(minutes: 2)).run
        XCTAssertEqual(run.projectedEnd(at: at(minutes: 2)), at(minutes: 10))

        // A step that runs over pushes the end. The last one keeps its 3 minutes.
        XCTAssertEqual(run.projectedEnd(at: at(minutes: 9)), at(minutes: 12))
        run = run.extendingCurrentStep(by: 60, at: at(minutes: 9))
        XCTAssertEqual(run.currentStepTimeLeft(at: at(minutes: 9)), 60, "The minute starts now")
        XCTAssertEqual(run.projectedEnd(at: at(minutes: 9)), at(minutes: 13))
    }

    func testAPauseMovesTheEnd() {
        var run = service.begin(makeRoutine(), at: start)
        run = service.apply(command: .pause, to: run, at: at(minutes: 1)).run
        XCTAssertEqual(run.projectedEnd(at: at(minutes: 6)), at(minutes: 17))
        run = service.apply(command: .resume, to: run, at: at(minutes: 6)).run
        XCTAssertEqual(run.projectedEnd(at: at(minutes: 6)), at(minutes: 17))
    }

    func testHeaderAndVoiceOverNameThePlace() {
        let run = service.begin(makeRoutine(), at: start)
        let time = at(minutes: 12).formatted(date: .omitted, time: .shortened)
        XCTAssertEqual(RoutineRunnerCopy.header(run, at: start), "Morning · 1 of 3 · Ends \(time)")
        let spoken = RoutineRunnerCopy.spokenStep(run, at: start)
        XCTAssertTrue(spoken.hasPrefix("Stretch, step 1 of 3, "), spoken)
        XCTAssertTrue(spoken.hasSuffix(" left"), spoken)
    }

    func testNoEndTimeWithoutTimedSteps() {
        let routine = RoutineDefinition(title: "Reset", steps: [
            .init(title: "Begin", kind: .instruction, ordinal: 0)
        ])
        let run = service.begin(routine, at: start)
        XCTAssertNil(run.projectedEnd(at: start))
        XCTAssertEqual(RoutineRunnerCopy.header(run, at: start), "Reset · 1 of 1")
    }

    func testLiveActivityEndIsShownOnlyWhileATimerRuns() {
        var run = service.begin(makeRoutine(), at: start)
        XCTAssertEqual(run.fixedEnd(at: at(minutes: 1)), at(minutes: 12))
        XCTAssertNil(run.fixedEnd(at: at(minutes: 5)), "The step ran over")
        run = service.apply(command: .pause, to: run, at: at(minutes: 1)).run
        XCTAssertNil(run.fixedEnd(at: at(minutes: 1)))
    }

    #if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
    func testOldLiveActivitiesDecodeWithoutAnEnd() throws {
        let state = RoutineActivityAttributes.ContentState(
            status: "running", stepTitle: "Stretch", completedStepCount: 0, totalStepCount: 3, updatedAt: start
        )
        let data = try JSONEncoder().encode(state)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("endsAt"))
        XCTAssertNil(try JSONDecoder().decode(RoutineActivityAttributes.ContentState.self, from: data).endsAt)
    }
    #endif

    func testLibraryGroupsEveryRoutineOnce() {
        let now = RoutineDefinition(title: "Morning", steps: [])
        let later = RoutineDefinition(title: "Evening", steps: [])
        let anyTime = RoutineDefinition(title: "Workout", steps: [])
        let groups = RoutineLibraryGroup.groups([anyTime, later, now], dueNow: [now], schedules: [
            .init(routineID: now.id, daypart: .morning),
            .init(routineID: later.id, daypart: .evening),
            .init(routineID: anyTime.id)
        ])
        XCTAssertEqual(groups.map(\.kind), [.now, .later, .anyTime])
        XCTAssertEqual(groups.map { $0.routines.map(\.title) }, [["Morning"], ["Evening"], ["Workout"]])
    }

    private func at(minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    private func makeRoutine() -> RoutineDefinition {
        RoutineDefinition(title: "Morning", steps: [
            .init(title: "Stretch", kind: .timer, ordinal: 0, duration: 4 * 60, isSkippable: true),
            .init(title: "Tidy", kind: .timer, ordinal: 1, duration: 5 * 60),
            .init(title: "Read", kind: .timer, ordinal: 2, duration: 3 * 60)
        ])
    }
}

import XCTest
@testable import LifeBoard

@MainActor
final class RoutineShortVersionTests: XCTestCase {
    override func setUp() async throws {
        RoutineRunnerMinimizeMemory.save(nil)
    }

    override func tearDown() async throws {
        RoutineRunnerMinimizeMemory.save(nil)
    }

    func testShortRunUsesOnlyKeptStepsAndCountsAsDone() async throws {
        let repositories = try await TrackTestRepository.makePair()
        let store = TrackFoundationStore(
            repository: repositories.track,
            phaseIIRepository: repositories.phaseII,
            correctionReceiptRepository: TrackTestRepository.makeReceipts()
        )
        try await repositories.track.saveRoutine(makeRoutine())
        let saved = try await repositories.track.fetchRoutines()
        let routine = try XCTUnwrap(saved.first, "The flag survives a save")
        let now = Date()
        let weekday = Calendar.current.component(.weekday, from: now)
        let daypart = DaypartResolver.resolve(at: now)
        try await repositories.track.saveRoutineSchedule(
            .init(routineID: routine.id, weekdays: [weekday], daypart: daypart)
        )
        XCTAssertEqual(
            RoutineStartChoice.title(.full, of: routine), "Full, \(LifeBoardDuration.text(minutes: 24))"
        )
        XCTAssertEqual(
            RoutineStartChoice.title(.short, of: routine), "Short, \(LifeBoardDuration.text(minutes: 9))"
        )

        await store.load()
        await store.chooseRoutineStart(routine)
        XCTAssertEqual(store.routineToStart?.id, routine.id, "Asks which version")
        XCTAssertNil(store.activeRoutineRun)

        await store.startRoutine(routine, length: .short)
        XCTAssertEqual(store.activeRoutineRun?.versionSnapshot.steps.map(\.title), ["Stretch", "Shower"])
        await store.advanceRoutine()
        await store.advanceRoutine()

        XCTAssertNil(store.activeRoutineRun)
        let runs = try await repositories.track.fetchRoutineRuns(routineID: routine.id)
        XCTAssertEqual(runs.map(\.status), [.completed])
        let due = TrackFoundationStore.dueRoutines(
            routines: [routine],
            schedules: [.init(routineID: routine.id, weekdays: [weekday], daypart: daypart)],
            at: now,
            calendar: .current,
            runs: runs
        )
        XCTAssertTrue(due.isEmpty, "Done for the day")
    }

    func testNoShortVersionWhenNothingOrEverythingIsKept() {
        var routine = makeRoutine()
        for index in routine.steps.indices { routine.steps[index].keepInShort = nil }
        XCTAssertNil(routine.shortVersion)
        for index in routine.steps.indices { routine.steps[index].keepInShort = true }
        XCTAssertNil(routine.shortVersion)
    }

    func testShortVersionDropsBranchesToStepsItLeavesOut() throws {
        var routine = makeRoutine()
        let first = routine.steps[0].id
        routine.steps[0].branches = [routine.steps[1], routine.steps[2]].map {
            .init(sourceStepID: first, operation: .equals, expectedResponse: "Yes", destinationStepID: $0.id)
        }
        let short = try XCTUnwrap(routine.shortVersion)
        XCTAssertEqual(short.steps[0].branches.map(\.destinationStepID), [routine.steps[2].id])
    }

    func testOldStepsDecodeWithoutTheFlag() throws {
        let old = """
        {"id":"6F0E8E0B-6C1D-4E57-9C55-0A6C6C1B9A01","title":"Stretch","kind":"timer","ordinal":0,
        "duration":300,"isRequired":true,"isSkippable":false,"choices":[],"branches":[]}
        """
        let step = try JSONDecoder().decode(RoutineStep.self, from: Data(old.utf8))
        XCTAssertFalse(step.isKeptInShort)
        XCTAssertEqual(step.plannedDuration, 300)

        // Nor does an unflagged step write the keys.
        let written = String(decoding: try JSONEncoder().encode(step), as: UTF8.self)
        XCTAssertFalse(written.contains("keepInShort"))
        XCTAssertFalse(written.contains("addedDuration"))
    }

    private func makeRoutine() -> RoutineDefinition {
        var stretch = RoutineStep(title: "Stretch", kind: .timer, ordinal: 0, duration: 4 * 60)
        stretch.keepInShort = true
        let read = RoutineStep(title: "Read", kind: .timer, ordinal: 1, duration: 15 * 60)
        var shower = RoutineStep(title: "Shower", kind: .timer, ordinal: 2, duration: 5 * 60)
        shower.keepInShort = true
        return RoutineDefinition(title: "Morning", steps: [stretch, read, shower])
    }
}

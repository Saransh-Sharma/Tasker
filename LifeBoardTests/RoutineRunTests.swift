import XCTest
@testable import LifeBoard

@MainActor
final class RoutineRunTests: XCTestCase {
    override func setUp() async throws {
        RoutineRunnerMinimizeMemory.save(nil)
    }

    override func tearDown() async throws {
        RoutineRunnerMinimizeMemory.save(nil)
    }

    func testEndingARunClosesTheRunner() async throws {
        let (store, _) = try await makeStore()
        let routine = makeRoutine()
        await store.startRoutine(routine)
        var runner = RoutineRunnerPresentation()
        XCTAssertNil(runner.run(in: store), "The library opens the runner only when asked")
        runner.open()
        XCTAssertEqual(runner.run(in: store)?.routineID, routine.id)

        await store.abandonRoutine()

        XCTAssertNil(runner.run(in: store))
        XCTAssertEqual(store.routineFinishReceipt?.message, "Routine ended")
    }

    func testARunEndedElsewhereClosesTheRunner() async throws {
        let (store, repository) = try await makeStore()
        await store.startRoutine(makeRoutine())
        var runner = RoutineRunnerPresentation()
        runner.open()
        let run = try XCTUnwrap(runner.run(in: store))

        try await repository.saveRoutineRun(DefaultRoutineExecutionService().abandon(run: run, at: Date()))
        await store.load()

        XCTAssertNil(runner.run(in: store))
        XCTAssertEqual(store.routineFinishReceipt?.message, "Routine ended")
    }

    func testFinishReceiptLeavesOutPausedTime() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var run = DefaultRoutineExecutionService().begin(makeRoutine(), at: start)
        run.status = .completed
        run.endedAt = start.addingTimeInterval(17 * 60)
        run.accumulatedPausedDuration = 5 * 60

        let receipt = try XCTUnwrap(TrackFoundationStore.routineFinishSummary(run))

        XCTAssertEqual(receipt.message, "Routine done · \(LifeBoardDuration.text(minutes: 12))")
    }

    func testAnyTimeRoutinesAppearToday() async throws {
        let (store, repository) = try await makeStore()
        let anyTime = makeRoutine(title: "Stretch")
        let notToday = makeRoutine(title: "Laundry")
        let weekday = Calendar.current.component(.weekday, from: Date())
        for routine in [anyTime, notToday] { try await repository.saveRoutine(routine) }
        try await repository.saveRoutineSchedule(.init(routineID: anyTime.id, weekdays: [weekday], daypart: nil))
        try await repository.saveRoutineSchedule(.init(routineID: notToday.id, weekdays: [weekday % 7 + 1], daypart: nil))

        await store.load()
        XCTAssertEqual(store.anyTimeRoutinesToday.map(\.id), [anyTime.id])

        await store.startRoutine(anyTime)
        await store.advanceRoutine()
        XCTAssertNil(store.activeRoutineRun)
        XCTAssertTrue(store.anyTimeRoutinesToday.isEmpty, "Leaves the list once run today")
    }

    func testCheckInAnswerIsSaved() async throws {
        let (store, repository) = try await makeStore()
        let routine = RoutineDefinition(title: "Morning", steps: [
            .init(title: "Energy", kind: .checkIn, ordinal: 0, choices: RoutineCheckInForm.scale.choices),
            .init(title: "Focus", kind: .checkIn, ordinal: 1),
            .init(title: "Tidy", kind: .checkIn, ordinal: 2, isSkippable: true)
        ])
        await store.startRoutine(routine)
        await store.advanceRoutine(response: "4")
        await store.advanceRoutine(response: "Write the brief")
        await store.advanceRoutine(response: "Not now", skip: true)

        let runs = try await repository.fetchRoutineRuns(routineID: routine.id)
        let run = try XCTUnwrap(runs.first)
        XCTAssertEqual(run.status, .completed)
        XCTAssertEqual(run.recordedAnswers.map(\.title), ["Energy", "Focus"])
        XCTAssertEqual(run.recordedAnswers.map(\.answer), ["4/5", "Write the brief"])
    }

    func testAnswerDoesNotCarryToTheNextStep() {
        let first = UUID()
        let second = UUID()
        var answer = RoutineStepAnswer()
        answer.set(" Good ", for: first)
        XCTAssertEqual(answer.value(for: first), " Good ")
        XCTAssertEqual(answer.response(for: first), "Good")

        XCTAssertNil(answer.value(for: second))
        XCTAssertNil(answer.response(for: second))
        XCTAssertNil(answer.value(for: nil))
    }

    func testCheckInFormRoundTripsThroughStepChoices() {
        for form in RoutineCheckInForm.allCases {
            XCTAssertEqual(RoutineCheckInForm(choices: form.choices), form)
        }
        XCTAssertEqual(RoutineCheckInForm(choices: ["Gym", "Run"]), .note)
    }

    private func makeRoutine(title: String = "Reset") -> RoutineDefinition {
        RoutineDefinition(title: title, steps: [.init(title: "Begin", kind: .instruction, ordinal: 0)])
    }

    private func makeStore() async throws -> (TrackFoundationStore, CoreDataTrackFoundationRepository) {
        let repositories = try await TrackTestRepository.makePair()
        let store = TrackFoundationStore(
            repository: repositories.track,
            phaseIIRepository: repositories.phaseII,
            correctionReceiptRepository: TrackTestRepository.makeReceipts()
        )
        return (store, repositories.track)
    }
}

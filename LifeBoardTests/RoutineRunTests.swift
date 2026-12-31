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

    func testRoutineRecoveryReconcilesLinkedActionBeforeRequiredQuestion() async throws {
        let pair = try await TrackTestRepository.makePair()
        let habitID = UUID()
        let timer = RoutineStep(title: "Clear the desk", kind: .timer, ordinal: 0, duration: 120,
                                linkedEntityID: habitID, linkedMutation: .completeHabitOccurrence)
        let question = RoutineStep(title: "What comes next?", kind: .checkIn, ordinal: 1)
        let routine = RoutineDefinition(title: "Work start", steps: [timer, question])
        let effects = InterruptedHabitAction()
        let store = TrackFoundationStore(repository: pair.track, phaseIIRepository: pair.phaseII,
                                         linkedMutationApplier: effects,
                                         correctionReceiptRepository: TrackTestRepository.makeReceipts())
        try await pair.track.saveRoutine(routine)
        await store.startRoutine(routine)
        let run = try XCTUnwrap(store.activeRoutineRun)
        await store.advanceRoutine(expectedRunID: run.id, expectedStepID: timer.id)
        XCTAssertEqual(store.activeRoutineRun?.currentStepID, timer.id)
        let key = "\(run.id.uuidString):\(timer.id.uuidString):user"
        let receipt = try await pair.track.fetchRoutineLinkedMutationReceipt(idempotencyKey: key)
        XCTAssertEqual(receipt?.status, .prepared)

        let recovered = TrackFoundationStore(repository: pair.track, phaseIIRepository: pair.phaseII,
                                             linkedMutationApplier: effects,
                                             correctionReceiptRepository: TrackTestRepository.makeReceipts())
        await recovered.load()
        for _ in 0..<2 { await recovered.advanceRoutine(expectedRunID: run.id, expectedStepID: timer.id) }
        await recovered.advanceRoutine(response: "  ")
        let applied = await effects.writes
        XCTAssertEqual(applied, [habitID])
        let reconciled = try await pair.track.fetchRoutineLinkedMutationReceipt(idempotencyKey: key)
        XCTAssertEqual(reconciled?.status, .reconciled)
        XCTAssertEqual(recovered.activeRoutineRun?.currentStepID, question.id)
        XCTAssertEqual(recovered.activeRoutineRun?.events.count, 1)
        XCTAssertNil(recovered.routineFinishReceipt)
        await recovered.advanceRoutine(response: "Draft update")
        let runs = try await pair.track.fetchRoutineRuns(routineID: routine.id)
        XCTAssertEqual(runs.map(\.status), [.completed])
        XCTAssertEqual(runs.first?.events.last?.response, "Draft update")
        XCTAssertNotNil(recovered.routineFinishReceipt)
    }

    func testRoutineScheduleFailureLeavesActiveRunAndTemplateIntact() async throws {
        let (store, repository) = try await makeStore()
        let a = RoutineStep(title: "A", kind: .instruction, ordinal: 0)
        let b = RoutineStep(title: "B", kind: .instruction, ordinal: 1)
        let original = RoutineDefinition(title: "Morning", version: 3, steps: [a, b])
        let schedule = RoutineSchedule(routineID: original.id, weekdays: [2], daypart: .morning, reminderTimeMinutes: 540)
        try await repository.saveRoutine(original)
        try await repository.saveRoutineSchedule(schedule)
        await store.startRoutine(original)
        var revised = original
        revised.version = 4
        revised.steps[1].ordinal = 2
        revised.steps.insert(.init(title: "Stretch", kind: .timer, ordinal: 1, duration: 60), at: 1)
        var invalid = schedule
        invalid.reminderTimeMinutes = 1440
        do {
            try await repository.saveRoutine(revised, schedule: invalid)
            XCTFail("Invalid reminder must roll back the whole edit")
        } catch CoreDataTrackFoundationRepository.RoutineEditError.invalidSchedule {}
        let before = try await repository.fetchRoutines()
        let schedules = try await repository.fetchRoutineSchedules(routineID: original.id)
        XCTAssertEqual(before.map(\.version), [3])
        XCTAssertEqual(before.first?.steps.map(\.title), ["A", "B"])
        XCTAssertEqual(schedules.map(\.reminderTimeMinutes), [540])
        try await repository.saveRoutine(revised, schedule: schedule)
        try await repository.saveRoutine(revised, schedule: schedule)
        var stale = revised
        stale.steps[1].title = "Stale update"
        do {
            try await repository.saveRoutine(stale, schedule: schedule)
            XCTFail("The same version cannot represent another edit")
        } catch CoreDataTrackFoundationRepository.RoutineEditError.staleVersion {}
        let definitions = try await repository.fetchRoutines()
        let active = try await repository.fetchRoutineRuns(routineID: original.id)
        XCTAssertEqual(definitions.map(\.version), [4])
        XCTAssertEqual(definitions.first?.steps.map(\.title), ["A", "Stretch", "B"])
        XCTAssertEqual(definitions.first?.steps[1].duration, 60)
        XCTAssertEqual(active.first?.versionSnapshot.steps.map(\.title), ["A", "B"])
        XCTAssertEqual(active.first?.versionSnapshot.version, 3)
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

private actor InterruptedHabitAction: RoutineLinkedMutationApplying {
    private(set) var writes: [UUID] = []
    private enum Interruption: Error { case afterWrite }

    func isApplied(_ mutation: RoutineLinkedMutationKind, targetID: UUID, at date: Date) async throws -> Bool {
        writes.contains(targetID)
    }

    func apply(_ mutation: RoutineLinkedMutationKind, targetID: UUID, at date: Date) async throws {
        writes.append(targetID)
        throw Interruption.afterWrite
    }
}

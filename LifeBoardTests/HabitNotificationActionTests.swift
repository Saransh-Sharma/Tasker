import LifeBoardDomain
import UserNotifications
import XCTest
@testable import LifeBoard

@MainActor
final class HabitNotificationActionTests: XCTestCase {
    private let now = Date()

    func testDoneIsQueuedWhenTheAppIsNotReady() async throws {
        let file = try temporaryFile()
        let habitID = UUID()
        let center = makeCenter(NotificationReplyQueue(fileURL: file)) { nil }

        center.receive(.habitDone, to: request(habitID: habitID), deliveredAt: now)
        let applied = await center.applyWaiting()

        XCTAssertEqual(applied, 0)
        let waiting = NotificationReplyQueue(fileURL: file).waiting
        XCTAssertEqual(waiting.map(\.reply), [.habitDone], "It is on disk for the next launch")
        XCTAssertEqual(waiting.first?.subjectID, habitID)
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("Read"), "No words are stored")
    }

    func testQueuedActionAppliesOnceAfterLaunch() async throws {
        let file = try temporaryFile()
        let habitID = UUID()
        makeCenter(NotificationReplyQueue(fileURL: file)) { nil }
            .receive(.habitDone, to: request(habitID: habitID), deliveredAt: now)

        let relaunched = NotificationReplyQueue(fileURL: file)
        var applied: [UUID?] = []
        let center = makeCenter(relaunched) { { reply in applied.append(reply.subjectID); return .applied } }
        await center.applyWaiting()
        await center.applyWaiting()
        // The system hands the same answer over again.
        center.receive(.habitDone, to: request(habitID: habitID), deliveredAt: now)
        await center.applyWaiting()
        XCTAssertEqual(applied, [habitID])

        // Tomorrow's reminder has the same identifier and is a new question.
        center.receive(.habitDone, to: request(habitID: habitID), deliveredAt: now.addingTimeInterval(86_400))
        await center.applyWaiting()
        XCTAssertEqual(applied.count, 2)
    }

    func testAnAnswerThatCouldNotBeSavedStaysWaiting() async throws {
        let queue = NotificationReplyQueue(fileURL: try temporaryFile())
        let center = makeCenter(queue) { { _ in .retryLater } }
        center.receive(.habitDone, to: request(habitID: UUID()), deliveredAt: now)
        await center.applyWaiting()
        XCTAssertEqual(queue.waiting.count, 1)
    }

    func testLaterShowsItAgainInAnHourAndKeepsItsDay() throws {
        var scheduled: [UNNotificationRequest] = []
        let queue = NotificationReplyQueue(fileURL: try temporaryFile())
        let center = NotificationReplyCenter(queue: queue, schedule: { scheduled.append($0) }, prepare: { nil })
        let original = request(habitID: UUID())

        center.receive(.habitLater, to: original, deliveredAt: now)

        XCTAssertTrue(queue.waiting.isEmpty)
        let later = try XCTUnwrap(scheduled.first)
        XCTAssertEqual((later.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval, 3_600)
        XCTAssertEqual(NotificationOwner(identifier: later.identifier), .habits)
        XCTAssertEqual(later.content.title, "Read")
        // Putting it off twice moves the one reminder.
        XCTAssertEqual(LaterReminder.identifier(for: later.identifier), later.identifier)
        let answer = QueuedNotificationReply(.habitDone, to: later, deliveredAt: now.addingTimeInterval(3_600), answeredAt: now)
        XCTAssertEqual(answer.aboutAt.timeIntervalSince1970, now.timeIntervalSince1970, accuracy: 1)
    }

    func testDoneAndSmallLogTheirAmounts() async throws {
        var habit = HabitLoggingFixture.habit(target: .timed(seconds: 1_200), createdAt: now.addingTimeInterval(-86_400))
        habit.targetConfig?.minimumTarget = .timed(seconds: 600)
        let today = HabitLoggingFixture.occurrence(of: habit, on: now, .pending)
        let fixture = HabitLoggingFixture(habits: [habit], occurrences: [today])
        let reply = HabitReminderReply(logger: fixture.logger)

        let small = try await reply.log(.habitSmall, habitID: habit.id, on: now)
        XCTAssertEqual(small?.amount, 600)
        XCTAssertEqual(fixture.occurrences.all.first?.state, .completed)
        let again = try await reply.log(.habitSmall, habitID: habit.id, on: now)
        XCTAssertNil(again)
        let done = try await reply.log(.habitDone, habitID: habit.id, on: now)
        XCTAssertEqual(done?.amount, 1_200)
        let lower = try await reply.log(.habitSmall, habitID: habit.id, on: now)
        XCTAssertNil(lower, "Small never lowers a full day")
    }

    func testTakenSavesTheDoseBeforeTheAppHasOpenedIt() async throws {
        let repository = try await TrackTestRepository.make()
        let added = now.addingTimeInterval(-3 * 86_400)
        let medication = MedicationDefinitionValue(name: "Personal record", createdAt: added, updatedAt: added, refillRemaining: 10)
        try await repository.saveMedication(medication)
        let schedule = MedicationScheduleValue(medicationID: medication.id, windowStartMinutes: 9 * 60, windowEndMinutes: 10 * 60)
        try await repository.saveMedicationSchedule(schedule)
        let nine = try XCTUnwrap(Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: now))
        let shown = UNNotificationRequest(
            identifier: "lifeboard.medication.\(schedule.id.uuidString).daily",
            content: TrackReminderContent.medication(id: medication.id, dueAt: nine), trigger: nil
        )
        let answers = DoseReminderReply(repository: repository, reminders: SilentReminderCenter())
        let taken = QueuedNotificationReply(.doseTaken, to: shown, deliveredAt: nine, answeredAt: nine.addingTimeInterval(60))

        let isSaved = try await answers.save(taken)
        XCTAssertTrue(isSaved)
        let isSavedAgain = try await answers.save(taken)
        XCTAssertFalse(isSavedAgain)

        let events = try await repository.fetchMedicationEvents(from: .distantPast, to: .distantFuture)
        XCTAssertEqual(events.map(\.status), [.taken])
        XCTAssertEqual(events.first?.scheduledAt, nine)
        let saved = try await repository.fetchMedications()
        XCTAssertEqual(saved.first?.refillRemaining, 9)
    }

    func testMoreTimeAddsTenMinutesAndCountsNoneOfTheWait() async throws {
        let fixture = FocusCommandsFixture()
        defer { fixture.removeFiles() }
        let start = now.addingTimeInterval(-30 * 60)
        let session = try await fixture.repository.start(taskID: nil, timeBlockID: nil, targetDuration: 25 * 60, at: start)
        let reply = FocusEndReply(commands: fixture.commands)

        let isAdded = try await reply.addTime(sessionID: session.id, at: now)
        XCTAssertTrue(isAdded)
        let stored = try await fixture.repository.session(id: session.id)
        let running = try XCTUnwrap(stored)
        XCTAssertEqual(running.state, .running)
        XCTAssertEqual(running.targetDuration, 35 * 60, accuracy: 1)
        XCTAssertEqual(running.focusedDuration(at: now), 25 * 60, accuracy: 1)
        let isAddedAgain = try await reply.addTime(sessionID: session.id, at: now)
        XCTAssertFalse(isAddedAgain)
    }

    func testMarkDoneFinishesAtThePlannedEnd() async throws {
        let fixture = FocusCommandsFixture()
        defer { fixture.removeFiles() }
        let start = now.addingTimeInterval(-60 * 60)
        let session = try await fixture.repository.start(taskID: nil, timeBlockID: nil, targetDuration: 25 * 60, at: start)

        try await FocusEndReply(commands: fixture.commands).finish(sessionID: session.id, at: now)

        let ended = try await fixture.repository.session(id: session.id)
        XCTAssertEqual(ended?.outcome, .completed)
        XCTAssertEqual(ended?.focusedDuration() ?? 0, 25 * 60, accuracy: 1)
    }

    func testTheEveningMovesOnlyWhatItCounted() async throws {
        let store = try MoveTestStore()
        let counted = try await store.makeTask(planned: 0, due: nil)
        let other = try await store.makeTask(planned: 0, due: nil)

        let outcome = try await EveningMoveReply(moves: store.moves).move([counted, UUID()], from: now)

        XCTAssertEqual(outcome.result.taskIDs, [counted])
        XCTAssertEqual(outcome.receiptText, "Moved to Tomorrow")
        let moved = try await store.stored(counted)
        XCTAssertTrue(moved.isPlanned(on: store.day(1), calendar: .current))
        let left = try await store.stored(other)
        XCTAssertTrue(left.isPlanned(on: store.day(0), calendar: .current))
    }

    func testTheEveningNeverMakesAThirdMoveSilently() async throws {
        let store = try MoveTestStore()
        let tired = try await store.makeTask(planned: 0, due: nil)
        for day in [1, 0] { _ = try await store.moves.move(taskIDs: [tired], to: .day(store.day(day))) }
        let first = try await store.makeTask(planned: 0, due: nil)
        let second = try await store.makeTask(planned: 0, due: nil)
        let reply = EveningMoveReply(moves: store.moves)

        let outcome = try await reply.move([first, tired, second], from: now)
        XCTAssertEqual(outcome.receiptText, "2 tasks moved to Tomorrow · 1 needs a choice")
        let left = try await store.stored(tired)
        XCTAssertTrue(left.isPlanned(on: store.day(0), calendar: .current))
        XCTAssertEqual(left.state.moveCount, 2)

        let alone = try await reply.move([tired], from: now)
        XCTAssertNil(alone.result.receiptID)
        XCTAssertEqual(alone.receiptText, "1 needs a choice")

        // "Choose" opens that evening's Close the day.
        let router = FoundationCoordinator.shared.router
        let receipt = try XCTUnwrap(ShellReceipt.eveningMove(outcome, moves: store.moves, evening: now, router: router))
        XCTAssertNotNil(receipt.undo)
        try XCTUnwrap(receipt.destination).action()
        XCTAssertEqual(router.paths[.home]?.last, .dayClose(now))
        let settled = EveningMoveReply.Outcome(result: outcome.result, needsChoice: 0)
        XCTAssertNil(ShellReceipt.eveningMove(settled, moves: store.moves, evening: now, router: router)?.destination)
    }

    // MARK: Support

    private func makeCenter(
        _ queue: NotificationReplyQueue,
        prepare: @escaping @MainActor () async -> NotificationReplyCenter.Apply?
    ) -> NotificationReplyCenter {
        NotificationReplyCenter(queue: queue, schedule: { _ in }, prepare: prepare)
    }

    private func request(habitID: UUID) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "Read"
        content.userInfo = ["habitID": habitID.uuidString]
        return UNNotificationRequest(identifier: "lifeboard.habit.\(habitID.uuidString).daily", content: content, trigger: nil)
    }

    private func temporaryFile() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("replies.json")
    }
}

private struct SilentReminderCenter: MedicationReminderCenter {
    func remove(identifier: String) {}
    func add(_ request: UNNotificationRequest) async {}
}

import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Moving a task to a day is a plan. Its deadline is a fact, and only an
/// explicit deadline edit may change it.
final class TaskRescheduleDeadlineTests: XCTestCase {
    func testMovingATaskKeepsItsDeadline() throws {
        let friday = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 5, to: Date()))
        let tuesday = Calendar.current.startOfDay(for: try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 2, to: Date())))
        let task = TaskDefinition(title: "Send the lease", dueDate: friday)
        let repository = InMemoryTaskDefinitionRepositoryStub(seed: [task])
        let useCase = RescheduleTaskDefinitionUseCase(repository: repository)
        let done = expectation(description: "rescheduled")

        useCase.execute(taskID: task.id, newDate: tuesday) { result in
            if case .failure(let error) = result { XCTFail("\(error)") }
            done.fulfill()
        }
        wait(for: [done], timeout: 2)

        XCTAssertEqual(repository.byID[task.id]?.dueDate, friday)
    }

    func testMovingATaskSetsItsPlannedDay() throws {
        let tuesday = try day(2)
        let task = TaskDefinition(title: "Call the bank", dueDate: nil)
        let repository = InMemoryTaskDefinitionRepositoryStub(seed: [task])

        try move(task, to: tuesday, in: repository)

        XCTAssertEqual(repository.updateRequests.read().first?.plannedDate, tuesday)
        XCTAssertNil(repository.byID[task.id]?.dueDate, "Planning a day is not a deadline")
    }

    /// Widgets, Watch and search still file tasks by deadline, so one that has
    /// arrived has to move or the task would look like it stayed put.
    func testDeadlineThatHasArrivedMovesWithTheTask() throws {
        let tomorrow = try day(1)
        for offset in [-3, 0] {
            let task = TaskDefinition(title: "Pay rent", dueDate: try day(offset))
            let repository = InMemoryTaskDefinitionRepositoryStub(seed: [task])
            try move(task, to: tomorrow, in: repository)
            XCTAssertEqual(repository.byID[task.id]?.dueDate, tomorrow, "offset \(offset)")
        }
    }

    func testAnAllDayTaskMovesToADayNotATime() throws {
        var task = TaskDefinition(title: "Pay rent", dueDate: try day(-1))
        task.isAllDay = true
        let repository = InMemoryTaskDefinitionRepositoryStub(seed: [task])
        try move(task, to: try day(1).addingTimeInterval(15 * 60 * 60), in: repository)
        XCTAssertEqual(repository.byID[task.id]?.dueDate, try day(1))
    }

    func testMovingPastAFutureDeadlineStillKeepsIt() throws {
        let friday = try day(3)
        XCTAssertEqual(TaskScheduleNormalizer.deadline(friday, afterMovingTo: try day(4)), friday)
    }

    private func day(_ offset: Int) throws -> Date {
        let calendar = Calendar.current
        return calendar.startOfDay(for: try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: Date())))
    }

    private func move(_ task: TaskDefinition, to date: Date, in repository: InMemoryTaskDefinitionRepositoryStub) throws {
        let done = expectation(description: "moved")
        RescheduleTaskDefinitionUseCase(repository: repository).execute(taskID: task.id, newDate: date) { result in
            if case .failure(let error) = result { XCTFail("\(error)") }
            done.fulfill()
        }
        wait(for: [done], timeout: 2)
    }
}

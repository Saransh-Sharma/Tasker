import XCTest
@testable import LifeBoard

/// The New task sheet’s warning, deadline and reminder.
@MainActor
final class NewTaskSheetTests: XCTestCase {
    private let calendar = Calendar.current
    private var now: Date {
        calendar.date(from: DateComponents(year: 2030, month: 5, day: 20, hour: 10))!
    }

    func testEmptyTitleWarnsOnlyAfterASaveAttempt() {
        XCTAssertNil(ValidationError.shown(from: [.emptyTaskName], didAttemptSave: false))
        XCTAssertEqual(ValidationError.shown(from: [.emptyTaskName], didAttemptSave: true), .emptyTaskName)
        XCTAssertEqual(ValidationError.shown(from: [.emptyTaskName, .pastDueDate], didAttemptSave: false), .pastDueDate)
    }

    func testReminderFollowsTheTime() throws {
        let viewModel = makeViewModel()
        let three = try XCTUnwrap(calendar.date(bySettingHour: 15, minute: 0, second: 0, of: now))
        viewModel.scheduledStartAt = three
        viewModel.setReminder(.tenMinutesBefore)
        XCTAssertEqual(viewModel.reminderTime, three.addingTimeInterval(-600))

        viewModel.scheduledStartAt = three.addingTimeInterval(3600)
        XCTAssertEqual(viewModel.reminderTime, three.addingTimeInterval(3000))

        viewModel.setReminder(.off)
        XCTAssertFalse(viewModel.hasReminder)
        XCTAssertNil(viewModel.reminderLabel)
    }

    func testDeadlineCountsAsAChangeAndResets() {
        let viewModel = makeViewModel()
        XCTAssertNil(viewModel.deadlineLabel)
        viewModel.dueDate = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        XCTAssertEqual(viewModel.deadlineLabel, "Due Tomorrow")
        XCTAssertTrue(viewModel.hasUnsavedChanges)

        viewModel.resetForm()
        XCTAssertNil(viewModel.dueDate)
        XCTAssertFalse(viewModel.hasUnsavedChanges)
    }

    func testAddAnotherCreatesADistinctTask() async throws {
        let viewModel = makeViewModel()
        func save(_ name: String) async throws -> UUID {
            viewModel.taskName = name
            return try await withCheckedThrowingContinuation { continuation in
                viewModel.createTask { continuation.resume(with: $0) }
            }
        }
        let first = try await save("Make tea")
        viewModel.resetForm()
        let second = try await save("Pack lunch")
        XCTAssertNotEqual(first, second)
    }

    private func makeViewModel() -> AddTaskViewModel {
        let now = now
        return AddTaskViewModel(
            manageProjectsUseCase: ManageProjectsUseCase(
                projectRepository: CalendarProjectRepositoryStub(projects: [Project.createInbox()])
            ),
            createTaskDefinitionUseCase: CreateTaskDefinitionUseCase(
                repository: InMemoryTaskDefinitionRepositoryStub()
            ),
            nowProvider: { now }
        )
    }
}

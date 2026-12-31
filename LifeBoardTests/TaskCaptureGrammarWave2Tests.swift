import XCTest
@testable import LifeBoard

/// "By" and "due" name the latest day. Any other date is the day to do it.
@MainActor
final class TaskCaptureGrammarWave2Tests: XCTestCase {
    /// Chip labels are written in the device’s time zone.
    private let calendar = Calendar.current

    /// 2026-06-17 10:00, a Wednesday.
    private var now: Date { date(17, 10) }

    private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, month: Int = 6) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func parse(_ raw: String) -> ParsedCapture {
        TaskCaptureParser.parse(raw, now: now, calendar: calendar)
    }

    func testByAndDueAreADeadline() {
        for text in ["Pay rent by Friday", "Pay rent due Friday", "Pay rent due by friday", "Pay rent due on fri"] {
            let parsed = parse(text)
            XCTAssertEqual(parsed.deadline, date(19), text)
            XCTAssertNil(parsed.plannedDay, text)
            XCTAssertEqual(parsed.cleanTitle, "Pay rent", text)
            XCTAssertEqual(labels(text), ["Due Fri"], text)
        }
        XCTAssertEqual(parse("Pay rent by tomorrow").deadline, date(18))
        XCTAssertEqual(parse("Pay rent by friday 5pm").deadline, date(19, 17))
        XCTAssertEqual(parse("Pay rent by 5pm").deadline, date(17, 17))
        XCTAssertEqual(parse("Pay rent tomorrow by 5pm").deadline, date(18, 17))
    }

    func testAPlanAndADeadlineAreTwoValues() {
        let parsed = parse("Draft report tomorrow by Friday")
        XCTAssertEqual(parsed.plannedDay, date(18))
        XCTAssertEqual(parsed.deadline, date(19))
        XCTAssertEqual(parsed.cleanTitle, "Draft report")
        XCTAssertEqual(labels("Draft report tomorrow by Friday"), ["Tomorrow", "Due Fri"])
    }

    func testOtherDatesAreAPlan() {
        for text in ["Pay rent friday", "Pay rent on friday", "Stand by the door tomorrow", "Report every friday by 5pm"] {
            XCTAssertNil(parse(text).deadline, text)
        }
    }

    func testRemovingTheDeadlineKeepsItsWords() throws {
        let text = "Pay rent by Friday"
        let chip = try XCTUnwrap(chips(text).first)
        let dismissal = try XCTUnwrap(CaptureDismissal(chip: chip, in: text, now: now, calendar: calendar))
        let parsed = TaskCaptureParser.parse(text, now: now, calendar: calendar, dismissing: [dismissal])
        XCTAssertNil(parsed.deadline)
        XCTAssertNil(parsed.dueDate)
        XCTAssertEqual(parsed.cleanTitle, text)
    }

    func testAPickedDayIsAPlanBesideTheDeadline() {
        let text = "Pay rent by Friday"
        var overrides = CaptureOverrides()
        overrides.set(.day(date(18)), in: text, now: now, calendar: calendar)
        let parsed = overrides.applied(to: parse(text), now: now, calendar: calendar)
        XCTAssertEqual(parsed.plannedDay, date(18))
        XCTAssertEqual(parsed.deadline, date(19))
    }

    func testTheComposerSavesADeadlineNotAPlan() {
        let text = "Pay rent by tomorrow"
        let parsed = TaskCaptureParser.parse(text)
        let viewModel = AddTaskViewModel(
            manageProjectsUseCase: ManageProjectsUseCase(
                projectRepository: CalendarProjectRepositoryStub(projects: [Project.createInbox()])
            ),
            createTaskDefinitionUseCase: CreateTaskDefinitionUseCase(repository: InMemoryTaskDefinitionRepositoryStub())
        )
        viewModel.applyCaptureSeed(parsed, rawText: text)
        XCTAssertNotNil(viewModel.dueDate)
        XCTAssertEqual(viewModel.dueDate, parsed.deadline)
        XCTAssertNil(viewModel.plannedDate)
        XCTAssertNil(viewModel.scheduledStartAt)
        XCTAssertEqual(viewModel.taskName, "Pay rent")
    }

    /// A deadline typed in New task leaves the day picked there alone.
    func testATypedDeadlineKeepsThePickedDay() async throws {
        let day = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())))
        let viewModel = AddTaskViewModel(
            manageProjectsUseCase: ManageProjectsUseCase(
                projectRepository: CalendarProjectRepositoryStub(projects: [Project.createInbox()])
            ),
            createTaskDefinitionUseCase: CreateTaskDefinitionUseCase(repository: InMemoryTaskDefinitionRepositoryStub())
        )
        viewModel.setAnytime(on: day)
        viewModel.taskName = "Draft report in the office by next week"
        await viewModel.applyTypedTitleParse()
        XCTAssertEqual(viewModel.plannedDate, day)
        XCTAssertNotNil(viewModel.dueDate)
    }

    func testReceiptNamesTheDeadline() {
        XCTAssertEqual(
            QuickCaptureSavePolicy.receiptMessage(
                title: "Pay rent", scheduledStartAt: nil, dueDate: nil, deadline: date(19), now: now, calendar: calendar
            ),
            "Added “Pay rent” · Due Fri"
        )
    }

    private func chips(_ text: String) -> [InterpretationChip] {
        InterpretationChip.taskChips(rawText: text, parsed: parse(text), now: now, calendar: calendar)
    }

    private func labels(_ text: String) -> [String] { chips(text).map(\.label) }
}

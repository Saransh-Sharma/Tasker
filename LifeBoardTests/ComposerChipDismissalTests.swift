import XCTest
@testable import LifeBoard

/// Removing a chip clears its value. The words the person typed stay.
@MainActor
final class ComposerChipDismissalTests: XCTestCase {
    private let calendar = Calendar.current
    private var now: Date {
        calendar.date(from: DateComponents(year: 2030, month: 5, day: 20, hour: 10))!
    }

    func testDismissedDateKeepsWords() throws {
        let text = "Call mom tomorrow 3pm #family"
        let composer = previewing(text)

        composer.dismiss(try chip(0, of: composer))

        XCTAssertEqual(composer.draftText, text)
        XCTAssertEqual(composer.interpretation?.chips.map(\.label), ["#family"])
        let parsed = try XCTUnwrap(seed(of: composer)?.parsedCapture)
        XCTAssertNil(parsed.dueDate)
        XCTAssertEqual(parsed.cleanTitle, "Call mom tomorrow 3pm")
    }

    func testDismissedValueIsNotSaved() throws {
        let composer = previewing("Call mom tomorrow 3pm")
        composer.dismiss(try chip(0, of: composer))
        let seed = try XCTUnwrap(seed(of: composer))
        XCTAssertTrue(QuickCaptureSavePolicy.canSaveInPlace(seed), "Still a task, only without a date")

        let viewModel = makeViewModel()
        viewModel.applyCaptureSeed(try XCTUnwrap(seed.parsedCapture), rawText: seed.rawText)

        XCTAssertEqual(viewModel.taskName, "Call mom tomorrow 3pm")
        XCTAssertNil(viewModel.scheduledStartAt)
        XCTAssertNil(viewModel.plannedDate)
        XCTAssertNil(viewModel.typedTitleParse, "The editor must not read the date back on Save")
    }

    /// Reading the same text again, as every Send does, changes nothing.
    func testResolvingTheSameTextKeepsTheDismissal() throws {
        let composer = previewing("Call mom tomorrow 3pm")
        composer.dismiss(try chip(0, of: composer))

        let resolved = LifeThreadIntentResolution.captureDraft(draft("Call mom tomorrow 3pm"))
            .honouring(composer.captureDismissals)

        guard case .captureDraft(let again) = resolved else { return XCTFail("Expected a draft") }
        XCTAssertNil(again.seed?.parsedCapture?.dueDate)
    }

    func testDismissedRepeatDoesNotComeBackAsADate() throws {
        let composer = previewing("Standup every monday")
        composer.dismiss(try chip(0, of: composer))
        let parsed = try XCTUnwrap(seed(of: composer)?.parsedCapture)
        XCTAssertNil(parsed.repeatPattern)
        XCTAssertNil(parsed.dueDate)
        XCTAssertEqual(parsed.cleanTitle, "Standup every monday")
    }

    func testEditingTheWordsParsesAgain() throws {
        let composer = previewing("Call mom tomorrow 3pm")
        composer.dismiss(try chip(0, of: composer))

        composer.draftText = "Please call mom tomorrow 3pm"
        XCTAssertEqual(composer.captureDismissals.count, 1, "Other words were edited, not these")

        composer.draftText = "Please call mom tomorrow 4pm"
        XCTAssertTrue(composer.captureDismissals.isEmpty)
        let parsed = TaskCaptureParser.parse(composer.draftText, dismissing: composer.captureDismissals)
        XCTAssertNotNil(parsed.dueDate)
    }

    func testReceiptNamesTheReminder() throws {
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: now))
        let three = try XCTUnwrap(calendar.date(bySettingHour: 15, minute: 0, second: 0, of: tomorrow))
        let time = three.formatted(date: .omitted, time: .shortened)

        XCTAssertEqual(
            receipt(start: three, day: three, reminder: three),
            "Added “Call mom” · Tomorrow \(time) · Reminder \(time)"
        )
        XCTAssertEqual(receipt(start: three, day: three, reminder: nil), "Added “Call mom” · Tomorrow \(time)")
        XCTAssertEqual(
            receipt(start: nil, day: nil, reminder: three),
            "Added “Call mom” to Inbox · Reminder Tomorrow \(time)"
        )
    }

    private func receipt(start: Date?, day: Date?, reminder: Date?) -> String {
        QuickCaptureSavePolicy.receiptMessage(
            title: "Call mom",
            scheduledStartAt: start,
            dueDate: day,
            reminderAt: reminder,
            now: now,
            calendar: calendar
        )
    }

    private func draft(_ text: String) -> LifeThreadCaptureDraft {
        LifeThreadCaptureDraft(
            kind: .task,
            text: text,
            destination: .home,
            seed: CaptureSeed(rawText: text, parsedCapture: TaskCaptureParser.parse(text))
        )
    }

    private func previewing(_ text: String) -> LifeThreadComposerCoordinator {
        let composer = LifeThreadComposerCoordinator()
        composer.draftText = text
        composer.showInterpretation(for: draft(text))
        return composer
    }

    private func chip(_ index: Int, of composer: LifeThreadComposerCoordinator) throws -> InterpretationChip {
        let chips = try XCTUnwrap(composer.interpretation?.chips)
        return try XCTUnwrap(chips.indices.contains(index) ? chips[index] : nil)
    }

    private func seed(of composer: LifeThreadComposerCoordinator) -> CaptureSeed? {
        guard case .captureDraft(let draft)? = composer.interpretation?.resolution else { return nil }
        return draft.seed
    }

    private func makeViewModel() -> AddTaskViewModel {
        AddTaskViewModel(
            manageProjectsUseCase: ManageProjectsUseCase(
                projectRepository: CalendarProjectRepositoryStub(projects: [Project.createInbox()])
            ),
            createTaskDefinitionUseCase: CreateTaskDefinitionUseCase(
                repository: InMemoryTaskDefinitionRepositoryStub()
            )
        )
    }
}

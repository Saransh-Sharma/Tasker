import XCTest
@testable import LifeBoard

@MainActor
final class DayCloseCompletionReaderTests: XCTestCase {
    private struct FailingCompletions: DayCloseCompletionReading {
        struct Boom: Error {}
        func completions(on day: DateInterval) async throws -> [DayCloseCompletionMark] { throw Boom() }
    }

    private var start: Date { DayCloseTestSupport.time(hour: 0) }
    private var end: Date { start.addingTimeInterval(24 * 3_600) }

    private func completed(_ title: String, at date: Date) -> TaskDefinition {
        // Touched after the day ended, so only `dateCompleted` can place it.
        TaskDefinition(title: title, isComplete: true, dateCompleted: date, updatedAt: end.addingTimeInterval(60))
    }

    private func makeStore(
        completions: any DayCloseCompletionReading,
        calendarContext: (any PlanningCalendarContextRepository)? = nil
    ) -> DayCloseStore {
        let reader = RecordedDayCloseReader()
        return DayCloseStore(
            reader: reader,
            completions: completions,
            calendarContext: calendarContext,
            scenarios: RecordingScenarioCoordinator(reader: reader, appliedAt: start),
            day: DayCloseTestSupport.day,
            calendar: DayCloseTestSupport.calendar
        )
    }

    func testCountsOnlyTasksCompletedThatDay() async throws {
        let repository = InMemoryTaskDefinitionRepositoryStub(seed: [
            completed("Late", at: DayCloseTestSupport.time(hour: 18)),
            completed("Early", at: DayCloseTestSupport.time(hour: 9)),
            completed("At midnight", at: start),
            completed("The day before", at: start.addingTimeInterval(-60)),
            completed("The next midnight", at: end),
            TaskDefinition(title: "Still open", updatedAt: DayCloseTestSupport.time(hour: 12))
        ])
        let reader = TaskCompletionDayReader(tasks: repository)

        let marks = try await reader.completions(on: DateInterval(start: start, end: end))
        XCTAssertEqual(marks.map(\.title), ["At midnight", "Early", "Late"])

        let store = makeStore(completions: reader)
        await store.load()
        XCTAssertEqual(store.ribbon?.summary.completedCount, 3)
    }

    func testAFailedLookupLeavesTheCountUnknown() async throws {
        let store = makeStore(completions: FailingCompletions())
        await store.load()

        let ribbon = try XCTUnwrap(store.ribbon)
        XCTAssertNil(ribbon.summary.completedCount)
        XCTAssertEqual(store.loadState, .ready)
    }

    func testAConnectedCalendarFillsTheRibbonWithTimedBusyEvents() async throws {
        func event(_ title: String, hour: Int, isAllDay: Bool = false, availability: String? = "0") -> CalendarCommitment {
            CalendarCommitment(
                id: title,
                calendarID: "work",
                title: title,
                startAt: DayCloseTestSupport.time(hour: hour),
                endAt: DayCloseTestSupport.time(hour: hour + 1),
                isAllDay: isAllDay,
                availability: availability
            )
        }
        let calendar = StubDayCalendarRepository(commitments: [
            event("Standup", hour: 10),
            event("Holiday", hour: 0, isAllDay: true),
            event("Free hold", hour: 14, availability: "1")
        ])
        let store = makeStore(completions: FailingCompletions(), calendarContext: calendar)
        await store.load()

        let ribbon = try XCTUnwrap(store.ribbon)
        XCTAssertFalse(ribbon.externalCalendarUnavailable)
        XCTAssertEqual(ribbon.segments.map(\.title), ["Standup"])
    }

    func testACalendarWithoutAccessIsReportedAsNotConnected() async throws {
        let store = makeStore(
            completions: FailingCompletions(),
            calendarContext: StubDayCalendarRepository(access: .denied)
        )
        await store.load()

        XCTAssertEqual(store.ribbon?.externalCalendarUnavailable, true)
    }
}

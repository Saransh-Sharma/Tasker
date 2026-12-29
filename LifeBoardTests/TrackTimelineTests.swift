import XCTest
@testable import LifeBoard

final class TrackTimelineTests: XCTestCase {
    private typealias Support = InsightsTestSupport

    private func at(_ daysAgo: Int, hour: Double) -> Date {
        Support.day(daysAgo).addingTimeInterval(hour * 3_600)
    }

    private func habit(_ id: UUID, daysAgo: Int, _ resolution: HabitOccurrenceResolution) -> HabitOccurrenceEvidence {
        HabitOccurrenceEvidence(
            habitID: id,
            day: PlanningDay(date: Support.day(daysAgo), timeZone: Support.calendar.timeZone, calendar: Support.calendar),
            resolution: resolution
        )
    }

    func testDaysAreNewestFirstAndFiltered() {
        let read = UUID()
        let early = DayCloseCompletionMark(id: UUID(), title: "Call the bank", completedAt: at(0, hour: 8))
        let late = DayCloseCompletionMark(id: UUID(), title: "Send the lease", completedAt: at(0, hour: 11))
        let old = DayCloseCompletionMark(id: UUID(), title: "Too old", completedAt: at(9, hour: 9))
        let water = HydrationLog(amount: 250, unit: .milliliters, timestamp: at(0, hour: 9))
        let sources = TrackTimelineSources(
            habits: [read: [habit(read, daysAgo: 2, .completed), habit(read, daysAgo: 0, .completed), habit(read, daysAgo: 1, .missing)]],
            habitTitles: [read: "Read"],
            tasks: [early, old, late],
            water: [water]
        )
        func days(_ filter: TrackTimelineFilter) -> [TrackTimelineDay] {
            TrackTimeline.days(sources, filter: filter, since: Support.day(6), calendar: Support.calendar)
        }

        let all = days(.all)
        XCTAssertEqual(all.map(\.day), [Support.day(0), Support.day(2)], "Newest first; an empty day has no heading")
        XCTAssertEqual(all.first?.entries.map(\.content), [
            .task(id: late.id, title: "Send the lease"),
            .water(water),
            .task(id: early.id, title: "Call the bank"),
            .habit(id: read, title: "Read", wasSkipped: false)
        ])

        XCTAssertEqual(days(.habits).map(\.day), [Support.day(0), Support.day(2)])
        XCTAssertEqual(days(.habits).flatMap(\.entries).count, 2)
        XCTAssertEqual(days(.tasks).flatMap(\.entries).map(\.date), [late.completedAt, early.completedAt])
        XCTAssertEqual(days(.care).flatMap(\.entries).map(\.content), [.water(water)])
    }

    func testOnlyWhatHappenedIsListed() {
        let dose = MedicationEventValue(medicationID: UUID(), scheduledAt: at(0, hour: 8), status: .taken)
        let sources = TrackTimelineSources(
            fasts: [FastingSessionValue(startedAt: at(1, hour: 20))],
            medicationEvents: [
                dose, MedicationEventValue(medicationID: UUID(), scheduledAt: at(0, hour: 20), status: .scheduled)
            ]
        )
        let entries = TrackTimeline.days(
            sources, filter: .all, since: Support.day(6), calendar: Support.calendar
        ).flatMap(\.entries)
        XCTAssertEqual(entries.map(\.content), [.medication(title: "Medication", wasTaken: true)])
    }

    func testCloseTheDaysReaderReadsAMonthOfFinishedTasks() async throws {
        func finished(_ title: String, daysAgo: Int) -> TaskDefinition {
            TaskDefinition(
                title: title, isComplete: true, dateCompleted: at(daysAgo, hour: 9), updatedAt: at(daysAgo, hour: 9)
            )
        }
        let repository = InMemoryTaskDefinitionRepositoryStub(seed: [
            finished("This week", daysAgo: 3), finished("Last month", daysAgo: 29), finished("Before that", daysAgo: 31)
        ])
        let marks = try await TaskCompletionDayReader(tasks: repository)
            .completions(on: DateInterval(start: Support.day(29), end: Support.now))
        XCTAssertEqual(marks.map(\.title), ["Last month", "This week"])
    }
}

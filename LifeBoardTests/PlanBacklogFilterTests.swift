import XCTest
@testable import LifeBoard

final class PlanBacklogFilterTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "UTC")!
        value.locale = Locale(identifier: "en_US")
        return value
    }

    /// Tuesday, Feb 24, 2026, 10:00.
    private var now: Date { date(24, 10) }

    private func date(_ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 2, day: day, hour: hour))!
    }

    private func fact(
        start: Date? = nil,
        planned: Date? = nil,
        due: Date? = nil,
        ready: Bool = true,
        minutes: Double? = nil,
        availability: TaskAvailability = .actionable,
        namesToday: Bool = true
    ) -> String? {
        let id = UUID()
        let metadata = PlanningTaskMetadata(
            taskID: id,
            planningDay: planned.map { PlanningDay(date: $0, timeZone: calendar.timeZone, calendar: calendar) },
            availability: availability
        )
        let task = PlanningTaskSummary(
            id: id, title: "Write spec", dueDate: due, estimatedDuration: minutes.map { $0 * 60 },
            metadata: metadata, dependenciesReady: ready, scheduledStartAt: start
        )
        return PlanTaskFact.text(for: task, namesToday: namesToday, now: now, calendar: calendar)?
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }

    func testActiveChipsNameOnlyNonDefaultFilters() {
        XCTAssertTrue(BacklogActiveFilter.active(
            context: .all, readiness: .all, energy: .all, duration: .all, project: .all
        ).isEmpty)

        let chips = BacklogActiveFilter.active(
            context: .work, readiness: .all, energy: .all, duration: .quick, project: .all
        )
        XCTAssertEqual(chips.map(\.kind), [.context, .duration])
        XCTAssertEqual(chips.map(\.title), ["Work", "15 min or less"])
    }

    func testEveryFilterOptionIsSelectableAndProducesItsChip() {
        for kind in BacklogActiveFilter.Kind.allCases {
            let choices = BacklogFilters.choices(for: kind)
            XCTAssertEqual(Set(choices.map(\.id)).count, choices.count, "\(kind) repeats an option")
            for (index, choice) in choices.enumerated() {
                var filters = BacklogFilters()
                filters.select(choice)
                XCTAssertEqual(choices.filter { filters.isSelected($0) }, [choice])
                // The first option is "All …", which is no filter.
                XCTAssertEqual(filters.active, index == 0 ? [] : [BacklogActiveFilter(kind: kind, title: choice.title)])
                filters.clear(kind)
                XCTAssertEqual(filters, BacklogFilters())
            }
        }
    }

    private func matching(_ context: BacklogContextFilter, own: PlanningContext = .neutral, place: String?) -> Bool {
        let id = UUID()
        let task = PlanningTaskSummary(
            id: id, title: "Write spec",
            metadata: PlanningTaskMetadata(taskID: id, planningContext: own), locationContext: place
        )
        return BacklogFilters(context: context).matches(task)
    }

    func testContextFilterReadsTheTasksOwnContext() {
        XCTAssertTrue(matching(.work, place: "office"))
        XCTAssertFalse(matching(.neutral, place: "office"))
        XCTAssertFalse(matching(.work, place: "home"))
        XCTAssertTrue(matching(.personal, place: "home"))
        XCTAssertTrue(matching(.neutral, place: "anywhere"))
        XCTAssertTrue(matching(.neutral, place: nil))
        XCTAssertTrue(matching(.all, place: "office"))
    }

    func testContextSetInTheBacklogWins() {
        XCTAssertTrue(matching(.work, own: .work, place: "home"))
        XCTAssertFalse(matching(.personal, own: .work, place: "home"))
    }

    func testBacklogChipRemovalInvalidatesLateResultsAndKeepsSearch() {
        let work = [10, 20, 45, 60].enumerated().map { index, minutes in
            let id = UUID()
            return PlanningTaskSummary(
                id: id, title: "Brief \(index)", estimatedDuration: TimeInterval(minutes * 60),
                metadata: PlanningTaskMetadata(taskID: id, planningContext: .work)
            )
        }
        let other = UUID()
        let tasks = work + [PlanningTaskSummary(id: other, title: "Invoice", metadata: .init(taskID: other))]
        var filters = BacklogFilters(context: .work)
        let search = "brief"
        XCTAssertEqual(filters.results(in: tasks, search: search), work)
        filters.duration = .short
        XCTAssertEqual(filters.results(in: tasks, search: search), Array(work.prefix(2)))
        filters.clear(.duration)
        let late = tasks + [work[0]]
        XCTAssertEqual(filters.results(in: late, search: search), work)
        filters.clear(.context)
        XCTAssertEqual(filters.results(in: late, search: search), work)
        XCTAssertEqual(filters.results(in: late, search: ""), tasks)
    }

    func testRowSaysTodayOnlyWhereDaysAreMixed() {
        XCTAssertEqual(fact(start: date(24), due: date(24)), "Today")
        XCTAssertEqual(fact(planned: date(24), minutes: 25), "Today · 25 min")
        XCTAssertEqual(fact(start: date(24, 14)), "2:00 PM", "The time already means today")
        XCTAssertEqual(fact(due: date(24)), "due today")
        XCTAssertNil(fact(planned: date(24), namesToday: false))
    }

    func testOldRowShowsItsAgeAndAnUndatedOneNothing() {
        XCTAssertEqual(fact(planned: date(22)), "2 days old")
        XCTAssertNil(fact())
    }

    func testAHoldComesFirstAndTwoFactsAreTheMost() {
        XCTAssertEqual(fact(planned: date(25), ready: false, minutes: 25), "Waiting on another task · Tomorrow")
        XCTAssertEqual(fact(availability: .paused), TaskAvailability.paused.displayName)
    }
}

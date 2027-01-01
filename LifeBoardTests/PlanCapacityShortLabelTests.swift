import XCTest
@testable import LifeBoard

final class PlanCapacityShortLabelTests: XCTestCase {
    func testSelectedDaySurvivesANewYearFlight() throws {
        let friday = PlanningDay(year: 2027, month: 1, day: 1, timeZoneIdentifier: "Asia/Tokyo")
        let pacific = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let restored = friday.inTimeZone(pacific)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = pacific
        let instant = try XCTUnwrap(restored.startDate(calendar: calendar))
        XCTAssertEqual(calendar.component(.weekday, from: instant), 6)
        XCTAssertEqual(calendar.component(.year, from: instant), 2027)
        XCTAssertEqual(calendar.component(.day, from: instant), 1)
    }

    @MainActor
    func testUrgencyUsesPreciseDeadlineAndConfirmedCapacity() {
        let now = Date(timeIntervalSinceReferenceDate: 820_000_000)
        let values: [TimeInterval] = [1860, 1800.01, 1800, 660, 600.1, 600, 60, 0, -1, -300]
        let marks = values.map { FolioUrgency.reading(.deadline(now.addingTimeInterval($0)), now: now)?.segments ?? 0 }
        XCTAssertEqual(marks, [1, 1, 2, 2, 2, 3, 3, 3, 4, 4])
        XCTAssertNil(FolioUrgency.timedDeadline(Calendar.current.startOfDay(for: now)))
        let capacities = [29, 30, 59, 60, 0].map {
            FolioUrgency.reading(.capacity($0, conflict: false), now: now)?.segments ?? 0
        }
        XCTAssertEqual(capacities, [1, 2, 2, 3, 0])
        XCTAssertEqual(FolioUrgency.reading(.capacity(0, conflict: true), now: now)?.segments, 4)
    }

    func testOpenTimeCannotCrossANewCommitmentOrSlipIntoThePast() {
        let start = Date(timeIntervalSinceReferenceDate: 820_000_000)
        let windows = [FreeWindow(startAt: start, endAt: start.addingTimeInterval(2700))]
        XCTAssertTrue(PlanOpenTimeDraft.canPlace(start: start, duration: 2700, in: windows, now: start))
        XCTAssertFalse(PlanOpenTimeDraft.canPlace(start: start, duration: 3600, in: windows, now: start))
        XCTAssertFalse(PlanOpenTimeDraft.canPlace(start: start, duration: 900, in: windows, now: start.addingTimeInterval(1)))
    }

    func testDatedHoursHandleSpringForwardWithoutShiftingCommitments() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let day = PlanningDay(year: 2027, month: 3, day: 13, timeZoneIdentifier: calendar.timeZone.identifier)
        let next = PlanningDay(year: 2027, month: 3, day: 14, timeZoneIdentifier: calendar.timeZone.identifier)
        let override = DatedPlanningHours(day: day, startMinute: 1320, endMinute: 360, buffer: 0)
        let weekly = [7: [WorkingHoursInterval(startMinute: 540, endMinute: 1020)]]
        var profile = WorkingHoursProfile()
        try profile.restoreHours(JSONEncoder().encode(weekly))
        XCTAssertEqual(profile.intervalsByWeekday, weekly)
        XCTAssertNil(profile.datedHours)
        profile.datedHours = [override]
        let saved = try profile.encodedHours()
        var restored = WorkingHoursProfile()
        try restored.restoreHours(saved)
        XCTAssertEqual(restored.intervalsByWeekday, weekly)
        XCTAssertEqual(restored.hours(on: day), override)
        let intervals = restored.intervals(on: day, calendar: calendar) + restored.intervals(on: next, calendar: calendar)
        XCTAssertEqual(intervals.count, 2)
        XCTAssertEqual(intervals.reduce(0) { $0 + $1.duration } / 60, 420)
        XCTAssertEqual(try JSONDecoder().decode([Int: [WorkingHoursInterval]].self, from: saved)[7], weekly[7])
    }

    func testShortLabelKeepsTheWholeAmount() {
        let budget = CapacityBudget(
            workingDuration: 2 * 3_600,
            fixedCalendarDuration: 0,
            internalFixedDuration: 0,
            bufferDuration: 0,
            plannedEstimatedDuration: 3.5 * 3_600,
            missingEstimateCount: 0
        )
        let short = PlanCapacityCopy.shortOpenLabel(budget)
        XCTAssertTrue(short.contains("1h"), short)
        XCTAssertTrue(short.contains("30m"), short)
        XCTAssertTrue(short.hasSuffix("over"), short)
        XCTAssertLessThan(short.count, PlanCapacityCopy.openLabel(budget).count)
    }
}

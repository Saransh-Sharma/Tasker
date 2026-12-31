import XCTest
@testable import LifeBoard

/// What the day canvas draws and where it opens, late at night above all: a day
/// 11 hours over opened on empty water, scrolled past a canvas that ended at 11 AM.
final class PlanCanvasOpeningTests: XCTestCase {
    private let calendar = Calendar.current
    private var day: Date { calendar.date(from: DateComponents(year: 2026, month: 6, day: 17))! }

    private func at(_ hour: Int, _ minute: Int = 0, dayOffset: Int = 0) -> Date {
        let base = calendar.date(byAdding: .day, value: dayOffset, to: day)!
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base)!
    }

    private func span(_ from: Date, _ to: Date) -> DateInterval { DateInterval(start: from, end: to) }

    func testAnEndAfterMidnightStillDrawsTheWholeEvening() {
        // Work ends at 6 PM and 11 hours do not fit: the band ends at 5 AM.
        let hours = PlanCanvasGeometry.hourRange(
            starts: [at(9), at(23, 55)], ends: [at(18), at(23, 55), at(5, dayOffset: 1)], day: day
        )
        XCTAssertEqual(hours, 7...24)
        XCTAssertEqual(PlanCanvasGeometry.hourRange(starts: [at(9)], ends: [at(0, dayOffset: 1)], day: day), 7...24)
    }

    func testTheDrawnHoursStayInsideTheDay() {
        XCTAssertEqual(PlanCanvasGeometry.hourRange(starts: [at(23, 55)], ends: [at(23, 55)], day: day), 20...24)
        XCTAssertEqual(PlanCanvasGeometry.hourRange(starts: [at(0, 5)], ends: [at(0, 5)], day: day), 0...4)
        XCTAssertEqual(PlanCanvasGeometry.hourRange(starts: [at(22, dayOffset: -1)], ends: [at(17)], day: day), 0...18)
        XCTAssertEqual(PlanCanvasGeometry.hourRange(starts: [at(9)], ends: [at(17, 30)], day: day), 7...19)
        XCTAssertEqual(PlanCanvasGeometry.hourRange(starts: [], ends: [], day: day), 8...18)
    }

    func testTheOverloadBandStopsAtMidnight() {
        let working = [span(at(9), at(18))]
        let midnight = at(0, dayOffset: 1)
        XCTAssertEqual(
            PlanCanvasGeometry.overloadBand(working: working, overload: 11 * 3_600, midnight: midnight),
            span(at(18), midnight)
        )
        XCTAssertNil(PlanCanvasGeometry.overloadBand(
            working: [span(at(9), midnight)], overload: 3_600, midnight: midnight
        ))
    }

    func testFirstPaintShowsABlockAtAnyHourAndZoom() {
        let blocks = [span(at(9), at(10)), span(at(13), at(17))]
        let drawn = span(at(0), at(0, dayOffset: 1))
        let times = (0..<24).map { at($0, 5) } + [at(23, 55)]
        for now in times {
            for height in PlanCanvasScale.steps {
                let opening = PlanCanvasGeometry.openingTime(now: now, items: blocks, within: drawn, hourHeight: height)
                let visible = PlanCanvasGeometry.visibleSpan(openingAt: opening, within: drawn, hourHeight: height)
                XCTAssertTrue(
                    blocks.contains { ($0.intersection(with: visible)?.duration ?? 0) >= 15 * 60 },
                    "Nothing on screen at \(now), \(height) pt an hour"
                )
                XCTAssertGreaterThanOrEqual(visible.start, drawn.start)
                XCTAssertLessThanOrEqual(visible.end, drawn.end)
            }
        }
    }

    func testItOpensOnNowWhileSomethingIsNear() {
        let drawn = span(at(0), at(0, dayOffset: 1))
        func opening(_ now: Date, _ items: [DateInterval], open: [DateInterval] = []) -> Date {
            PlanCanvasGeometry.openingTime(now: now, items: items, openTime: open, within: drawn, hourHeight: 66)
        }
        XCTAssertEqual(opening(at(9, 30), [span(at(9), at(10))]), at(9, 30))
        XCTAssertEqual(opening(at(10), [span(at(15), at(16))], open: [span(at(9), at(15))]), at(10), "Open time counts")
        XCTAssertEqual(opening(at(0, 5), [span(at(9), at(10))]), at(9), "The next block, not an empty night")
        XCTAssertEqual(opening(at(0, 5), [], open: [span(at(9), at(17))]), at(9))
        XCTAssertEqual(opening(at(23, 55), []), at(23, 55))
    }
}

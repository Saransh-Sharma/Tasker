import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Day pickers follow "Week starts on". Only the order moves: the numbers are
/// the ones schedules store, 1 for Sunday through 7.
final class WeekdayOrderTests: XCTestCase {
    func testTheWeekStartsWhereSettingsSays() {
        XCTAssertEqual(Weekday.numbers(startingOn: .sunday), [1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(Weekday.numbers(startingOn: .monday), [2, 3, 4, 5, 6, 7, 1])
        XCTAssertEqual(Weekday.numbers(startingOn: .saturday), [7, 1, 2, 3, 4, 5, 6])
    }

    func testEveryDayStaysInTheRow() {
        for first in Weekday.allCases {
            XCTAssertEqual(Set(Weekday.numbers(startingOn: first)), Set(1...7))
        }
    }
}

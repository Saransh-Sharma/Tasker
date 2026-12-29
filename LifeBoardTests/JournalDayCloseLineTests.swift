import XCTest
@testable import LifeBoard

@MainActor
final class JournalDayCloseLineTests: XCTestCase {
    func testEnergyShowsBesideANote() {
        let block = JournalBlockValue(dayID: UUID(), kind: .dayClose, text: "A calm one", energy: 4)
        XCTAssertEqual(JournalDayCard.dayCloseLine(for: block), "Day closed · Energy 4 of 5")
    }

    func testNoEnergyReadsDayClosed() {
        let block = JournalBlockValue(dayID: UUID(), kind: .dayClose, text: "A calm one")
        XCTAssertEqual(JournalDayCard.dayCloseLine(for: block), "Day closed")
    }
}

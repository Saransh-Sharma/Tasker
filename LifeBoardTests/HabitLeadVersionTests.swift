import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// Easing back, a habit leads with its small version until that is logged.
final class HabitLeadVersionTests: XCTestCase {
    func testSmallLeadsOnlyWhileEasingBack() {
        XCTAssertEqual(HabitLeadVersion.leading(small: 600, logged: 0, isEasingBack: true), .small)
        XCTAssertEqual(HabitLeadVersion.leading(small: 600, logged: 0, isEasingBack: false), .full)
        XCTAssertEqual(HabitLeadVersion.leading(small: 600, logged: 600, isEasingBack: true), .full, "Small is logged")
        XCTAssertEqual(HabitLeadVersion.leading(small: nil, logged: 0, isEasingBack: true), .full)
    }

    func testTheFactReadsTheSmallTarget() {
        var model = HabitRingModel(
            habitID: UUID(), title: "Read", symbolName: "book", kind: .buildAmount, family: .green, streak: 3,
            target: .timed(seconds: 1_200), amount: 0, smallAmount: 600
        )
        XCTAssertEqual(model.leadReading(isEasingBack: true)?.target, 600)
        XCTAssertEqual(model.leadReading(isEasingBack: false)?.target, 1_200)
        model.amount = 600
        XCTAssertEqual(model.leadReading(isEasingBack: true)?.target, 1_200)
        model.target = nil
        XCTAssertNil(model.leadReading(isEasingBack: true))
    }
}

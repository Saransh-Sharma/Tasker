import XCTest
@testable import LifeBoard

final class PlanCapacityShortLabelTests: XCTestCase {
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

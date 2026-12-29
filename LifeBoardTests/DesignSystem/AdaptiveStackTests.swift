import LifeBoardUI
import XCTest

final class AdaptiveStackTests: XCTestCase {
    private func axis(accessibility: Bool = false, ideal: CGFloat, available: CGFloat?) -> AdaptiveStackAxis {
        .resolve(isAccessibilitySize: accessibility, idealWidth: ideal, availableWidth: available)
    }

    func testAccessibilitySizesStack() {
        XCTAssertEqual(axis(accessibility: true, ideal: 100, available: 400), .vertical)
        XCTAssertEqual(axis(accessibility: true, ideal: 100, available: nil), .vertical)
    }

    func testTooNarrowStacks() {
        XCTAssertEqual(axis(ideal: 401, available: 400), .vertical)
        XCTAssertEqual(axis(ideal: 400, available: 400), .horizontal)
        XCTAssertEqual(axis(ideal: 400.3, available: 400), .horizontal, "Pixel rounding must not flip the row")
    }

    func testNaturalSizeIsHorizontal() {
        XCTAssertEqual(axis(ideal: 400, available: nil), .horizontal)
        XCTAssertEqual(axis(ideal: 400, available: .infinity), .horizontal)
    }
}

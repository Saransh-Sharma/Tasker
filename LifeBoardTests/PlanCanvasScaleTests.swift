import XCTest
@testable import LifeBoard

/// Pinching the day canvas: which heights it settles on, and that the time
/// under the fingers does not slide away.
final class PlanCanvasScaleTests: XCTestCase {
    func testPinchSettlesOnNearestAllowedHeight() {
        XCTAssertEqual(PlanCanvasScale.nearest(to: 50), 44)
        XCTAssertEqual(PlanCanvasScale.nearest(to: 60), 66)
        XCTAssertEqual(PlanCanvasScale.nearest(to: 85), 96)
        XCTAssertEqual(PlanCanvasScale.nearest(to: 120), 132)
        XCTAssertEqual(PlanCanvasScale.nearest(to: 55), 66, "Halfway goes to the taller step")
        for step in PlanCanvasScale.steps {
            XCTAssertEqual(PlanCanvasScale.nearest(to: step), step)
        }
    }

    func testPinchStopsAtTheFirstAndLastStep() {
        XCTAssertEqual(PlanCanvasScale.height(from: 66, magnification: 1.5), 99)
        XCTAssertEqual(PlanCanvasScale.height(from: 66, magnification: 10), 132)
        XCTAssertEqual(PlanCanvasScale.height(from: 66, magnification: 0.1), 44)
    }

    func testAStoredHeightThatIsNotAStepIsMadeOne() {
        XCTAssertEqual(PlanCanvasScale.nearest(to: 0), 44)
        XCTAssertEqual(PlanCanvasScale.nearest(to: 9_000), 132)
        XCTAssertEqual(PlanCanvasScale.nearest(to: .nan), PlanCanvasScale.standard)
    }

    func testZoomButtonsReachEveryStepAndStopAtTheEnds() {
        var height: CGFloat = 44
        var visited = [height]
        while let next = PlanCanvasScale.zoomedIn(from: height) {
            height = next
            visited.append(height)
        }
        XCTAssertEqual(visited, PlanCanvasScale.steps)
        XCTAssertEqual(PlanCanvasScale.zoomedOut(from: 132), 96)
        XCTAssertNil(PlanCanvasScale.zoomedOut(from: 44))
        XCTAssertEqual(PlanCanvasScale.position(of: 96), 3)
    }

    func testScaleKeepsTheTimeUnderTheFingersInPlace() {
        let fingers: CGFloat = 200
        func hour(at offset: CGFloat, height: CGFloat) -> CGFloat {
            (offset + fingers - PlanCanvasScale.topInset) / height
        }
        let before = hour(at: 300, height: 66)
        for height in PlanCanvasScale.steps {
            let offset = scrolled(from: 300, fingers: fingers, to: height)
            XCTAssertEqual(hour(at: offset, height: height), before, accuracy: 0.001, "\(height) pt an hour")
        }
    }

    func testScaleNeverScrollsPastTheDay() {
        XCTAssertEqual(scrolled(from: 0, fingers: 300, to: 44), 0, "The top of the day stays at the top")
        let longest = PlanCanvasScale.topInset + 16 * 44 + 1 + PlanCanvasScale.bottomInset - 500
        XCTAssertEqual(scrolled(from: 592, fingers: 0, to: 44), longest, "Nothing below the last hour")
    }

    private func scrolled(from offset: CGFloat, fingers: CGFloat, to height: CGFloat) -> CGFloat {
        PlanCanvasScale.scrollOffset(
            keeping: fingers, from: offset, oldHeight: 66, newHeight: height, hours: 16, viewportHeight: 500
        )
    }
}

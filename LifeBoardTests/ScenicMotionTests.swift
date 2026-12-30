import SwiftUI
import XCTest
@testable import LifeBoard

@MainActor
final class ScenicMotionTests: XCTestCase {
    func testDriftAndParallaxShareOneDiscBudget() {
        for diameter: CGFloat in [32, 48, 89, 170] {
            for seconds in stride(from: 0.0, through: 200, by: 0.5) {
                for scroll: CGFloat in [0, 4, 18, 54] {
                    let offset = ScenicMotion.discOffset(time: seconds, amplitude: 4, diameter: diameter, travel: scroll)
                    XCTAssertLessThanOrEqual(hypot(offset.x, offset.y), diameter * 0.02)
                }
                XCTAssertLessThanOrEqual(abs(SkyLight.wind(seconds)), 0.02)
            }
        }
    }

    func testForegroundOwnerPausesOnlyItsOwnWindowUntilLastOwnerLeaves() {
        let a = AmbientActivityClock(), b = AmbientActivityClock()
        let dial = UUID(), sky = UUID()
        a.setForeground(dial, visible: true)
        a.setForeground(sky, visible: true)
        XCTAssertTrue(a.hasForeground)
        XCTAssertFalse(b.hasForeground)
        a.setForeground(dial, visible: false)
        XCTAssertTrue(a.hasForeground)
        a.setForeground(sky, visible: false)
        XCTAssertFalse(a.hasForeground)
    }

    func testGlintsRequireACompleteSpanOfWater() {
        let water = ScenicWater.shared
        XCTAssertFalse(water.contains(x: 0.7, y: 0.18, halfWidth: 0.02))
        XCTAssertFalse(water.contains(x: 0.02, y: 0.50, halfWidth: 0.01))
        XCTAssertTrue(water.contains(x: 0.72, y: 0.72, halfWidth: 0.03))
        XCTAssertFalse(water.contains(x: 0.01, y: 0.72, halfWidth: 0.03))
    }

    func testNightStarsDoNotBlinkTogetherOrVanish() {
        let a = ScenicMotion.starlight(time: 0, index: 0)
        let b = ScenicMotion.starlight(time: 0, index: 1)
        XCTAssertNotEqual(a, b)
        for time in stride(from: 0.0, to: 60, by: 0.25) {
            XCTAssertTrue((0.3...0.85).contains(ScenicMotion.starlight(time: time, index: 0)))
        }
    }
}

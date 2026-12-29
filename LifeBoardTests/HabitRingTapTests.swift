import XCTest
@testable import LifeBoard

/// One gesture rule wherever a habit is logged.
final class HabitRingTapTests: XCTestCase {
    private func checkIn(done: Bool) -> HabitRingGesture.Reading {
        .init(saved: done ? 1 : 0, target: 1, step: 1, isCheckIn: true)
    }

    private func water(_ saved: Double, small: Double? = 2) -> HabitRingGesture.Reading {
        .init(saved: saved, target: 8, step: 1, small: small)
    }

    func testOpenCheckInTapsToDone() {
        XCTAssertEqual(HabitRingGesture.result(.tap, on: checkIn(done: false)), .done(.set(1)))
    }

    func testDoneCheckInTapsBackToNotDone() {
        XCTAssertEqual(HabitRingGesture.result(.tap, on: checkIn(done: true)), .notDone(.set(0)))
    }

    func testAmountAdvancesOneStep() {
        XCTAssertEqual(HabitRingGesture.result(.tap, on: water(3)), .step(.add(1)))
        XCTAssertEqual(HabitRingGesture.result(.tap, on: water(8)), .step(.add(1)), "Extra effort is kept, never taken back")
    }

    func testHoldPastTheNotchLogsFull() {
        XCTAssertEqual(HabitRingGesture.result(.hold(fill: 1), on: water(0)), .done(.set(8)))
        XCTAssertEqual(HabitRingGesture.result(.hold(fill: 1), on: checkIn(done: false)), .done(.set(1)))
    }

    func testReleaseAtTheNotchLogsSmall() throws {
        let notch = try XCTUnwrap(HabitRingGesture.notch(on: water(0)))
        XCTAssertEqual(notch, 0.25)
        XCTAssertEqual(HabitRingGesture.result(.hold(fill: notch), on: water(0)), .small(.set(2)))
        XCTAssertEqual(HabitRingGesture.result(.hold(fill: 0.9), on: water(0)), .small(.set(2)))
    }

    func testReleaseBeforeTheNotchLogsNothing() {
        XCTAssertEqual(HabitRingGesture.result(.hold(fill: 0.2), on: water(0)), .nothing)
        XCTAssertEqual(HabitRingGesture.result(.hold(fill: 0.9), on: water(0, small: nil)), .nothing)
        XCTAssertEqual(HabitRingGesture.result(.hold(fill: 0.9), on: checkIn(done: false)), .nothing)
    }

    func testAHoldNeverLowersWhatIsLogged() {
        XCTAssertNil(HabitRingGesture.notch(on: water(3)), "The small version is already behind")
        XCTAssertEqual(HabitRingGesture.result(.hold(fill: 0.9), on: water(3)), .nothing)
        XCTAssertEqual(HabitRingGesture.result(.hold(fill: 1), on: water(9)), .nothing)
    }

    func testAHighNotchStillLeavesTimeToLetGo() {
        XCTAssertEqual(HabitRingGesture.fill(at: 0.5, notch: 0.9), 0.9, accuracy: 0.0001)
        XCTAssertEqual(HabitRingGesture.fill(at: 1, notch: 0.9), 1, accuracy: 0.0001)
        XCTAssertEqual(HabitRingGesture.fill(at: 0.3, notch: 0.25), 0.3, accuracy: 0.0001)
    }
}

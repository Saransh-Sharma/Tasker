import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// A covered or ended streak speaks once, on the next open.
final class HabitEventGateTests: XCTestCase {
    private var suite = ""
    private var defaults = UserDefaults.standard

    override func setUpWithError() throws {
        suite = "HabitEventGateTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    func testAnEventShowsOnce() {
        let id = UUID()
        let covered = HabitStreakFixture.reading(id: id, count: 6, missed: [1])
        XCTAssertEqual(HabitEventGate(defaults: defaults).take(from: covered)?.kind, .coverUsed(left: 1))
        XCTAssertNil(HabitEventGate(defaults: defaults).take(from: covered), "A second open stays quiet")

        let other = HabitStreakFixture.reading(count: 6, missed: [1])
        XCTAssertNotNil(HabitEventGate(defaults: defaults).take(from: other), "Each habit has its own")
    }

    func testALaterEventStillShows() {
        let id = UUID()
        let gate = HabitEventGate(defaults: defaults)
        XCTAssertNotNil(gate.take(from: HabitStreakFixture.reading(id: id, count: 10, missed: [2])))
        let next = HabitStreakFixture.reading(id: id, count: 10, missed: [1, 2])
        XCTAssertEqual(gate.take(from: next)?.kind, .coverUsed(left: 0))
    }

    func testOldNewsReconnectionsAndSlipsAreNotShown() {
        XCTAssertNil(HabitEventGate.news(in: HabitStreakFixture.reading(count: 6, missed: [1], daysLater: 7)))
        XCTAssertNil(HabitEventGate.news(in: HabitStreakFixture.reading(count: 20, missed: [3, 4, 5])))
        XCTAssertNil(HabitEventGate.news(in: HabitStreakFixture.reading(count: 6, missed: [1], isQuit: true)))
    }
}

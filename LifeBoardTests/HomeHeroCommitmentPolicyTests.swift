import XCTest
@testable import LifeBoard

final class HomeHeroCommitmentPolicyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testLaterCommitmentLeavesTheTopCardToTheNextTask() {
        XCTAssertNil(HomeHeroCommitmentPolicy.commitment(in: [event(startsIn: 31, lasts: 60)], now: now))
    }

    func testCommitmentTakesTheTopCardHalfAnHourBeforeAndWhileItRuns() {
        XCTAssertNotNil(HomeHeroCommitmentPolicy.commitment(in: [event(startsIn: 30, lasts: 60)], now: now))
        XCTAssertNotNil(HomeHeroCommitmentPolicy.commitment(in: [event(startsIn: -59, lasts: 60)], now: now))
        XCTAssertNil(HomeHeroCommitmentPolicy.commitment(in: [event(startsIn: -60, lasts: 60)], now: now))
    }

    func testAllDayCommitmentNeverHoldsTheTopCard() {
        let conference = event(startsIn: -120, lasts: 24 * 60)
        let call = event(startsIn: 20, lasts: 30)
        XCTAssertNil(HomeHeroCommitmentPolicy.commitment(in: [conference], now: now))
        XCTAssertEqual(HomeHeroCommitmentPolicy.commitment(in: [conference, call], now: now)?.id, call.id)
    }

    private func event(startsIn minutes: Double, lasts length: Double) -> PlanningFixedCommitment {
        let start = now.addingTimeInterval(minutes * 60)
        return .init(id: "\(minutes)-\(length)", title: "Event", startAt: start,
                     endAt: start.addingTimeInterval(length * 60), source: .externalCalendar)
    }
}

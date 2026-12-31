import LifeBoardDomain
import XCTest
@testable import LifeBoard

@MainActor
final class HomeNowFactTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func task(minutes: Double?) -> PlanningTaskSummary {
        let id = UUID()
        return .init(id: id, title: "Draft update", estimatedDuration: minutes.map { $0 * 60 }, metadata: .init(taskID: id))
    }

    private func hero(_ priority: AdaptiveHeroPriority, _ task: PlanningTaskSummary, detail: String) -> AdaptiveHeroSnapshot {
        .init(id: "hero", priority: priority, title: task.title, detail: detail,
              primaryActionTitle: "Start", sourceID: task.id, generatedAt: now)
    }

    func testMustDoIsNeverSaidTwice() {
        let timed = task(minutes: 25), bare = task(minutes: nil)
        XCTAssertEqual(HomeSectionCopy.heroLabel(for: .urgentPlannedWork), "Now")
        XCTAssertEqual(HomeNowFact.text(for: hero(.urgentPlannedWork, timed, detail: "Must do today"), tasks: [timed], now: now),
                       LifeBoardDuration.text(minutes: 25))
        XCTAssertEqual(HomeNowFact.text(for: hero(.urgentPlannedWork, bare, detail: "Must do today"), tasks: [bare], now: now), "Must do")
    }

    func testFutureWorkOfferedEarlyKeepsItsTime() throws {
        let calendar = Calendar.current
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: now))
        let three = try XCTUnwrap(calendar.date(bySettingHour: 15, minute: 0, second: 0, of: tomorrow))
        var timed = task(minutes: 15)
        timed.scheduledStartAt = three
        let fact = HomeNowFact.text(for: hero(.generalFocus, timed, detail: ""), tasks: [timed], now: now)
        XCTAssertEqual(fact, InterpretationChip.whenLabel(three, isAllDay: false, now: now, calendar: calendar))
    }

    func testARankingReasonIsNotAFact() {
        let bare = task(minutes: nil)
        XCTAssertNil(HomeNowFact.text(for: hero(.generalFocus, bare, detail: "Due soon."), tasks: [bare], now: now))
        XCTAssertEqual(HomeNowFact.text(for: hero(.fixedCommitment, bare, detail: "10:30 AM"), tasks: [], now: now), "10:30 AM")
    }
}

import XCTest
@testable import LifeBoard

@MainActor
final class TrackAreaGroupsTests: XCTestCase {
    func testEveryAreaIsInOneGroup() {
        let sections = TrackAreaGroups.sections(TrackArea.allCases)
        let grouped = sections.flatMap(\.areas)
        XCTAssertEqual(grouped.count, 9)
        XCTAssertEqual(Set(grouped), Set(TrackArea.allCases))
        XCTAssertEqual(sections.map(\.group), [.body, .doing, .keeping])
    }

    func testAHeadingWithNoAreasIsLeftOut() {
        XCTAssertEqual(TrackAreaGroups.sections([.goals, .habits]).map(\.group), [.doing])
        XCTAssertTrue(TrackAreaGroups.sections([]).isEmpty)
    }

    /// A name that is not an SF Symbol draws a blank gap.
    func testEveryAreaHasARealSymbol() {
        for area in TrackArea.allCases {
            XCTAssertNotNil(UIImage(systemName: area.symbol), area.symbol)
        }
    }

    func testAnEmptyAreaHasNoFact() throws {
        let now = Date()
        XCTAssertNil(TrackAreaFacts.habits(activeCount: 0))
        XCTAssertNil(TrackAreaFacts.goals([]))
        XCTAssertNil(TrackAreaFacts.nutrition(logs: [], hidesCalories: false))
        XCTAssertNil(TrackAreaFacts.wellness(weights: []))
        XCTAssertNil(TrackAreaFacts.lifeMoments([], now: now))
        XCTAssertNil(TrackAreaFacts.notes(lastEdited: nil, now: now))
        XCTAssertNil(TrackAreaFacts.row(TrackTodayRows.fasting(active: nil, now: now)))
    }

    func testWeightShowsTheLatestInItsOwnUnit() throws {
        let now = Date()
        let older = try BodyMetricSample(
            kind: .bodyMass, value: 80, unit: .kilograms, observedAt: now.addingTimeInterval(-86_400)
        )
        let latest = try BodyMetricSample(kind: .bodyMass, value: 156, unit: .pounds, observedAt: now)
        let fact = try XCTUnwrap(TrackAreaFacts.wellness(weights: [latest, older]))
        XCTAssertTrue(fact.contains("156"), fact)
    }

    func testTheNearestMomentIsCountedInDays() throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        func moment(inDays days: Int) throws -> LifeMoment {
            let date = try XCTUnwrap(calendar.date(byAdding: .day, value: days, to: today))
            return try LifeMoment(title: "Trip", kind: .countdown, eventDate: date.addingTimeInterval(12 * 3_600))
        }
        let near = try moment(inDays: 3)
        let far = try moment(inDays: 9)
        XCTAssertEqual(TrackAreaFacts.lifeMoments([far, near], now: today), "Next in 3 days")
        XCTAssertEqual(TrackAreaFacts.lifeMoments([try moment(inDays: 0)], now: today), "Next today")
    }
}

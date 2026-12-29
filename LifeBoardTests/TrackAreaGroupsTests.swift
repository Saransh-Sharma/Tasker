import XCTest
@testable import LifeBoard

@MainActor
final class TrackAreaGroupsTests: XCTestCase {
    func testEveryAreaIsInOneGroup() {
        let sections = TrackAreaGroups.sections(TrackArea.allCases)
        let grouped = sections.flatMap(\.areas)
        // The lens is only tiles, so what the old sections held has one each.
        XCTAssertEqual(grouped.count, TrackArea.allCases.count)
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
        XCTAssertEqual(TrackAreaFacts.habits(activeCount: 3), "3 active")
        XCTAssertEqual(TrackAreaFacts.habits(activeCount: 3, bestCurrentStreak: 14), "Best streak · 14 days")
        XCTAssertNil(TrackAreaFacts.goals([]))
        XCTAssertNil(TrackAreaFacts.nutrition(logs: [], hidesCalories: false))
        XCTAssertNil(TrackAreaFacts.wellness(weights: []))
        XCTAssertNil(TrackAreaFacts.lifeMoments([], now: now))
        XCTAssertNil(TrackAreaFacts.notes(lastEdited: nil, now: now))
        XCTAssertNil(TrackAreaFacts.row(TrackTodayRows.fasting(active: nil, now: now)))
    }

    func testHabitSettingsShowsTheAverageGrade() {
        XCTAssertNil(TrackAreaFacts.habitSettings(grades: []))
        let percent = 0.75.formatted(.percent.precision(.fractionLength(0)))
        XCTAssertEqual(TrackAreaFacts.habitSettings(grades: [1, 0.5]), "\(percent) in 30 days")
    }

    func testASensitiveTrackerIsNeverNamed() {
        let now = Date()
        var tracker = TrackerDefinitionValue(title: "Private", kind: .count)
        let entry = TrackerEntryValue(trackerID: tracker.id, timestamp: now, value: .count(2))
        XCTAssertEqual(
            TrackAreaFacts.trackers([tracker], entries: [entry], now: now),
            TrackerDay.fact(for: tracker, in: [entry], now: now).map { "Private · \($0)" }
        )
        tracker.privacyClass = .sensitive
        XCTAssertEqual(TrackAreaFacts.trackers([tracker], entries: [entry], now: now), "1 tracker")
        XCTAssertNil(TrackAreaFacts.trackers([], entries: [], now: now))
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

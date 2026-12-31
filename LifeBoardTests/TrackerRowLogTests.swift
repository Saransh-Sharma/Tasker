import XCTest
@testable import LifeBoard

@MainActor
final class TrackerRowLogTests: XCTestCase {
    private let now = Date()

    func testAnUntrackedDayIsBlank() {
        let coffee = tracker("Caffeine", .count, unit: "cups", aggregation: .sum)
        XCTAssertNil(TrackerDay.fact(for: coffee, in: [], now: now))
        let yesterday = TrackerEntryValue(
            trackerID: coffee.id, timestamp: now.addingTimeInterval(-86_400), value: .count(3)
        )
        XCTAssertNil(TrackerDay.fact(for: coffee, in: [yesterday], now: now))

        // A 0 somebody logged is a fact.
        let none = TrackerEntryValue(trackerID: coffee.id, timestamp: now, value: .count(0))
        XCTAssertEqual(TrackerDay.fact(for: coffee, in: [none], now: now), "0 cups today")
    }

    func testPlusOneLogsInTheRow() async throws {
        let coffee = tracker("Caffeine", .count, unit: "cups", aggregation: .sum)
        let (store, repository) = try await makeStore(coffee)
        await store.logPlusOne(coffee, now: now)
        await store.logPlusOne(coffee, now: now)
        XCTAssertEqual(store.trackerFact(coffee, now: now), "2 cups today")

        let receipt = try XCTUnwrap(store.trackerRowReceipt)
        store.trackerRowReceipt = nil
        await store.undoRowLog(receipt)
        XCTAssertEqual(store.trackerFact(coffee, now: now), "1 cups today")
        let saved = try await repository.fetchTrackerEntries(trackerID: coffee.id)
        XCTAssertEqual(saved.compactMap(TrackerDay.number), [1])
    }

    func testPlusOneRaisesATrackerThatKeepsItsLatestValue() async throws {
        let pages = tracker("Pages", .count, aggregation: .latest)
        let (store, _) = try await makeStore(pages)
        await store.logPlusOne(pages, now: now)
        await store.logPlusOne(pages, now: now.addingTimeInterval(1))
        XCTAssertEqual(store.trackerFact(pages, now: now), "2 today")
    }

    func testASecondAnswerChangesTheFirst() async throws {
        let walk = tracker("Walk", .boolean)
        let (store, repository) = try await makeStore(walk)
        await store.logAnswer(true, for: walk, now: now)
        await store.logAnswer(false, for: walk, now: now)
        XCTAssertEqual(store.trackerFact(walk, now: now), "No today")
        let saved = try await repository.fetchTrackerEntries(trackerID: walk.id)
        XCTAssertEqual(saved.count, 1)
    }

    func testAScaleStepsFromTheLastValueAndUndoesTogether() async throws {
        let pain = tracker("Pain", .rating, range: 0...10)
        let (store, repository) = try await makeStore(pain)
        try await repository.saveTrackerEntry(
            .init(trackerID: pain.id, timestamp: now.addingTimeInterval(-86_400), value: .rating(6))
        )
        await store.load()
        XCTAssertNil(store.trackerFact(pain, now: now))
        await store.stepRating(pain, by: 1, now: now)
        XCTAssertEqual(store.trackerFact(pain, now: now), "6 of 10 today")
        await store.stepRating(pain, by: 1, now: now)
        XCTAssertEqual(store.trackerFact(pain, now: now), "7 of 10 today")

        await store.undoRowLog(try XCTUnwrap(store.trackerRowReceipt))
        XCTAssertNil(store.trackerFact(pain, now: now), "Back to blank")
    }

    private func tracker(
        _ title: String, _ kind: TrackerKind, unit: String? = nil,
        aggregation: TrackerAggregation? = nil, range: ClosedRange<Double>? = nil
    ) -> TrackerDefinitionValue {
        TrackerDefinitionValue(
            title: title, kind: kind, unitLabel: unit, rangeMin: range?.lowerBound, rangeMax: range?.upperBound,
            aggregation: aggregation, privacyClass: .personal
        )
    }

    private func makeStore(
        _ tracker: TrackerDefinitionValue
    ) async throws -> (TrackStore, CoreDataLifeBoardPhaseIIRepository) {
        let repository = try await TrackTestRepository.make()
        try await TrackerDefinitionService(repository: repository).saveDefinition(tracker)
        let store = TrackStore(repository: repository, correctionReceiptRepository: TrackTestRepository.makeReceipts())
        await store.load()
        return (store, repository)
    }
}

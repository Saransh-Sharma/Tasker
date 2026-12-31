import XCTest
@testable import LifeBoard

@MainActor
final class WeightLogTests: XCTestCase {
    func testFirstEntryHasNoDefault() {
        var draft = BodyMetricDraft(kind: .bodyMass)
        XCTAssertNil(draft.value)
        XCTAssertFalse(draft.canSave)
        draft.text = "0"
        XCTAssertFalse(draft.canSave)
        draft.text = "71,2"
        XCTAssertEqual(draft.value, 71.2)
        XCTAssertTrue(draft.canSave)
    }

    func testLaterEntriesOpenAtTheLastValueInThePreferredUnit() throws {
        let last = try BodyMetricSample(kind: .bodyMass, value: 71.2, unit: .kilograms)
        XCTAssertEqual(BodyMetricDraft(kind: .bodyMass, last: last).value, 71.2)

        var pounds = BodyMetricDraft(kind: .bodyMass, last: last, unit: .pounds)
        XCTAssertEqual(try XCTUnwrap(pounds.value), 157, accuracy: 0.05)
        pounds.use(.kilograms)
        XCTAssertEqual(try XCTUnwrap(pounds.value), 71.2, accuracy: 0.05)
    }

    func testNamingTheUnitKeepsTypedDigits() {
        var draft = BodyMetricDraft(kind: .bodyMass)
        draft.text = "157"
        draft.use(.pounds)
        XCTAssertEqual(draft.value, 157)
        XCTAssertEqual(draft.unit, .pounds)
    }

    func testTheTileIsNamedForWeight() throws {
        XCTAssertEqual(TrackArea.wellness.title, "Weight")
        let now = Date()
        let sample = try BodyMetricSample(kind: .bodyMass, value: 71.2, unit: .kilograms, observedAt: now)
        XCTAssertEqual(TrackAreaFacts.wellness(weights: [sample], now: now), "71.2 kg · Today")
    }

    func testADeletedWeightComesBackAfterTheReceiptHides() async throws {
        let sample = try BodyMetricSample(kind: .bodyMass, value: 71.2, unit: .kilograms)
        let repository = InMemoryWellnessRepository()
        await repository.save(sample)
        let store = WellnessHistoryStore(repository: repository)
        await store.delete(sample, kind: .bodyMass)
        XCTAssertTrue(store.samples.isEmpty)

        // `ReceiptBar` hides itself before its Undo runs.
        store.receipts.hide()
        await store.receipts.undo()
        XCTAssertEqual(store.samples, [sample])
    }
}

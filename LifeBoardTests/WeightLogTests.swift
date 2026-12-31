import XCTest
@testable import LifeBoard

@MainActor
final class WeightLogTests: XCTestCase {
    func testWalkRestoresPausedDraftAndSavesTheActiveDurationOnce() async throws {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        let repository = InMemoryWellnessRepository()
        var first = TrackWorkoutRecording(startedAt: start)
        first.pause(at: start.addingTimeInterval(600))
        let file = try TrackWorkoutDraftFile(scope: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file.url) }
        try file.replace(nil, with: first)
        var restored = try XCTUnwrap(file.read())
        XCTAssertEqual(restored, first)
        XCTAssertThrowsError(try restored.reviewedWalk())
        XCTAssertEqual(restored.active(at: start.addingTimeInterval(900)), 600)
        restored.resume(at: start.addingTimeInterval(900))
        restored.end(at: start.addingTimeInterval(1_420))
        try file.replace(first, with: restored)
        XCTAssertThrowsError(try file.replace(first, with: nil))
        let empty = await repository.workoutRecords()
        XCTAssertTrue(empty.isEmpty)
        let workout = try restored.reviewedWalk()
        XCTAssertEqual(workout.id, first.id)
        XCTAssertEqual(workout.duration, 1_120)
        XCTAssertEqual(workout.endedAt.timeIntervalSince(workout.startedAt), 1_420)
        XCTAssertEqual(workout.recordedPause, 300)
        await repository.save(workout)
        await repository.save(try restored.reviewedWalk())
        let saved = await repository.workoutRecords()
        XCTAssertEqual(saved, [workout])
        try file.replace(restored, with: nil)
        XCTAssertNil(try file.read())
    }

    func testImportedAndLegacyWorkoutDurationsRemainUnchanged() throws {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        var walk = TrackWorkoutRecording(startedAt: start)
        walk.pause(at: start.addingTimeInterval(100))
        walk.end(at: start.addingTimeInterval(150))
        var imported = try walk.reviewedWalk()
        XCTAssertEqual(imported.duration, 100)
        imported.source = .healthKit
        XCTAssertEqual(imported.duration, 150)
        imported.source = .manual
        imported.sourceIdentifier = nil
        XCTAssertEqual(imported.duration, 150)
    }

    func testSwitchingWeightUnitsPreservesTheReadingAndRetryID() throws {
        var draft = BodyMetricDraft(kind: .bodyMass)
        draft.text = "71.2"
        let first = try draft.sample()
        draft.convert(to: .pounds)
        let converted = try draft.sample()
        XCTAssertEqual(converted.normalizedValue, first.normalizedValue, accuracy: 0.00001)
        XCTAssertEqual(converted.id, first.id)
        draft.convert(to: .kilograms)
        XCTAssertEqual(try draft.sample().normalizedValue, 71.2, accuracy: 0.00001)
    }

    func testCommaWeightStaysExactAfterTenSwitchesAndReplayedSave() async throws {
        var draft = BodyMetricDraft(kind: .bodyMass)
        draft.text = "71,2"
        let first = try draft.sample()
        let repository = InMemoryWellnessRepository()
        for i in 0..<10 {
            draft.convert(to: i.isMultiple(of: 2) ? .pounds : .kilograms)
            let sample = try draft.sample()
            XCTAssertEqual(sample.normalizedValue, 71.2, accuracy: 0.00001)
            XCTAssertEqual(sample.id, first.id)
        }
        await repository.save(try draft.sample())
        await repository.save(try draft.sample())
        let records = await repository.bodyMetricSamples(kind: .bodyMass)
        XCTAssertEqual(records.map(\.id), [first.id])
        XCTAssertEqual(try XCTUnwrap(records.first).normalizedValue, 71.2, accuracy: 0.00001)
    }

    func testCorrectingSleepPreservesNewYorkSpringForwardAndItsIdentity() async throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 3, day: 13, hour: 23)))
        let end = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 3, day: 14, hour: 7)))
        let original = try SleepNote(startedAt: start, endedAt: end.addingTimeInterval(-3600), capturedTimeZone: zone)
        let correction = try SleepNote(id: original.id, startedAt: start, endedAt: end, capturedTimeZone: zone)
        let repository = InMemoryWellnessRepository()
        await repository.save(original)
        await repository.save(correction)
        await repository.save(correction)
        let notes = await repository.sleepNotes()
        XCTAssertEqual(notes.map(\.id), [original.id])
        XCTAssertEqual(notes.first?.duration, 25_200)
        XCTAssertEqual(notes.first?.capturedTimeZoneIdentifier, "America/New_York")
    }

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

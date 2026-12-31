import LifeBoardDomain
import XCTest
@testable import LifeBoard

@MainActor
final class MoodStoreTests: XCTestCase {
    private var scratch: URL?

    override func tearDown() async throws {
        if let scratch { try? FileManager.default.removeItem(at: scratch) }
        scratch = nil
    }

    func testDelayedEnergySaveCannotRetargetNewerMoodReceipt() async throws {
        let pair = try await TrackTestRepository.makePair()
        let track = TrackFoundationStore(repository: pair.track, phaseIIRepository: pair.phaseII,
                                         correctionReceiptRepository: TrackTestRepository.makeReceipts())
        _ = await track.quickAddHydration(250)
        let store = track.mood
        await store.log(.tired)
        let first = try XCTUnwrap(store.receipt)
        let pending = try XCTUnwrap(store.selectEnergy(4, receiptID: first.id))
        await store.log(.calm)
        let newer = try XCTUnwrap(store.receipt)
        await store.saveEnergy(pending)
        let saved = try await pair.phaseII.fetchMoodCheckIns(from: nil, to: nil)
        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(saved.first { $0.id == first.checkIn.id }?.energy, 4)
        XCTAssertNil(saved.first { $0.id == newer.checkIn.id }?.energy)
        XCTAssertEqual(store.receipt, newer)
        await store.undo()
        let remaining = try await pair.phaseII.fetchMoodCheckIns(from: nil, to: nil)
        XCTAssertEqual(remaining.map(\.id), [first.checkIn.id])
        await track.load()
        XCTAssertEqual(track.snapshot.hydrationAmountMilliliters, 250)
    }

    func testOldEnergyAndUndoControlsCannotChangeTheNextCheckIn() async throws {
        let repository = try await TrackTestRepository.make()
        let store = MoodStore(repository: repository)
        await store.log(.tired)
        let first = try XCTUnwrap(store.receipt)
        await store.log(.calm)
        let second = try XCTUnwrap(store.receipt)
        await store.setEnergy(5, receiptID: first.id)
        await store.undo(checkInID: first.checkIn.id)
        let saved = try await repository.fetchMoodCheckIns(from: nil, to: nil)
        XCTAssertEqual(Set(saved.map(\.id)), [first.checkIn.id, second.checkIn.id])
        XCTAssertTrue(saved.allSatisfy { $0.energy == nil })
        XCTAssertEqual(store.receipt, second)
    }

    func testNothingIsPreselected() async throws {
        let repository = try await TrackTestRepository.make()
        let store = MoodStore(repository: repository)
        await store.load()
        await store.setEnergy(3)
        await store.undo()
        let untouched = try await repository.fetchMoodCheckIns(from: nil, to: nil)
        XCTAssertTrue(untouched.isEmpty, "Opening the picker records nothing")
        XCTAssertNil(store.receipt)

        let logged = await store.log(.tired)
        XCTAssertTrue(logged)
        let saved = try await repository.fetchMoodCheckIns(from: nil, to: nil)
        XCTAssertEqual(saved.map(\.mood), [.tired])
        XCTAssertNil(saved.first?.energy, "No energy level nobody chose")
    }

    func testEnergyFollowsOnTheSameCheckIn() async throws {
        let repository = try await TrackTestRepository.make()
        let store = MoodStore(repository: repository)
        await store.log(.tired)
        await store.setEnergy(2)

        let saved = try await repository.fetchMoodCheckIns(from: nil, to: nil)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.energy, 2)

        store.clearReceipt()
        await store.undo()
        let left = try await repository.fetchMoodCheckIns(from: nil, to: nil)
        XCTAssertTrue(left.isEmpty)
    }

    func testTrackAndJournalReadTheSameCheckIn() async throws {
        let repository = try await TrackTestRepository.make()
        let journal = try makeJournal(repository)
        await journal.load()
        let written = await journal.appendMood(.calm, energy: nil)
        let entry = try XCTUnwrap(written)

        let track = MoodStore(repository: repository)
        await track.load()
        XCTAssertEqual(track.checkIns.map(\.id), [entry.checkInID])

        // A change in Track reaches Journal's entry.
        var changed = try XCTUnwrap(track.checkIns.first)
        changed.mood = .happy
        changed.energy = 4
        try await track.write(changed)
        let fetched = try await repository.fetchJournalDay(containing: Date())
        let block = try XCTUnwrap(fetched?.blocks.first { $0.id == entry.blockID })
        XCTAssertEqual(block.mood, .happy)
        XCTAssertEqual(block.energy, 4)

        // So does a delete, and its Undo.
        let restore = try await track.remove(changed)
        let without = try await repository.fetchJournalDay(containing: Date())
        XCTAssertEqual(without?.blocks.count, 0)
        try await restore()
        let back = try await repository.fetchJournalDay(containing: Date())
        XCTAssertEqual(back?.blocks.map(\.id), [entry.blockID])
        XCTAssertEqual(back?.representativeCheckInID, entry.checkInID)
        XCTAssertEqual(track.checkIns.map(\.id), [entry.checkInID])
    }

    func testTrackAloneWritesNoJournalEntry() async throws {
        let repository = try await TrackTestRepository.make()
        let store = MoodStore(repository: repository)
        await store.log(.calm)
        let day = try await repository.fetchJournalDay(containing: Date())
        XCTAssertNil(day)
    }

    private func makeJournal(_ repository: any PhaseIIRepository) throws -> JournalStore {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MoodStoreTests-\(UUID().uuidString)", isDirectory: true)
        scratch = root
        return try JournalTestStore.make(repository, scratch: root)
    }
}

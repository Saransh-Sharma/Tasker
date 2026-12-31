import XCTest
@testable import LifeBoard

@MainActor
final class LifeMomentArchiveTests: XCTestCase {
    func testArchivedMomentsAreListedAndRestorable() async throws {
        let moment = try LifeMoment(title: "Trip", kind: .countdown, eventDate: Date(), note: "Pack light")
        let store = LifeMomentsStore(repository: InMemoryLifeMomentRepository(values: [moment]))
        await store.load()

        await store.archive(moment)
        XCTAssertTrue(store.moments.isEmpty)
        XCTAssertEqual(store.archivedMoments.map(\.id), [moment.id])
        XCTAssertEqual(store.archiveReceipt.shown?.message, "Moment archived")

        let archived = try XCTUnwrap(store.archivedMoments.first)
        await store.restore(archived)
        XCTAssertTrue(store.archivedMoments.isEmpty)
        XCTAssertEqual(store.moments.map(\.id), [moment.id])
        XCTAssertEqual(store.moments.first?.note, "Pack light")
        XCTAssertEqual(store.archiveReceipt.shown?.message, "Moment restored")
    }

    /// `ReceiptBar` starts the undo task, then dismisses before it can run.
    func testUndoOfArchiveRestores() async throws {
        let moment = try LifeMoment(title: "Trip", kind: .countdown, eventDate: Date())
        let store = LifeMomentsStore(repository: InMemoryLifeMomentRepository(values: [moment]))
        await store.load()
        await store.archive(moment)

        let undo = _Concurrency.Task { await store.undoArchive() }
        store.dismissArchiveReceipt()
        await undo.value

        XCTAssertEqual(store.moments.map(\.id), [moment.id])
        XCTAssertTrue(store.archivedMoments.isEmpty)
        XCTAssertNil(store.archiveReceipt.shown)
    }

    func testArchivedRoutinesAreListedAndRestorable() async throws {
        let repositories = try await TrackTestRepository.makePair()
        let store = TrackFoundationStore(
            repository: repositories.track,
            phaseIIRepository: repositories.phaseII,
            correctionReceiptRepository: TrackTestRepository.makeReceipts()
        )
        let routine = RoutineDefinition(title: "Reset", steps: [
            .init(title: "Begin", kind: .instruction, ordinal: 0)
        ])
        try await repositories.track.saveRoutine(routine)
        try await repositories.track.saveRoutineSchedule(.init(routineID: routine.id, weekdays: [2], daypart: .morning))
        await store.load()

        await store.archiveRoutine(routine)
        XCTAssertTrue(store.routines.isEmpty)
        XCTAssertEqual(store.archivedRoutines.map(\.id), [routine.id])
        XCTAssertEqual(store.routineArchive.shown?.message, "Routine archived")

        let archived = try XCTUnwrap(store.archivedRoutines.first)
        await store.restoreRoutine(archived)
        XCTAssertTrue(store.archivedRoutines.isEmpty)
        XCTAssertEqual(store.routines.first?.steps.map(\.title), ["Begin"])
        XCTAssertEqual(store.routineSchedules.map(\.routineID), [routine.id])

        // Undo of the restore archives it again, after the receipt has closed.
        let undo = _Concurrency.Task { await store.undoRoutineArchive() }
        store.routineArchive.hide()
        await undo.value
        XCTAssertEqual(store.archivedRoutines.map(\.id), [routine.id])
    }
}

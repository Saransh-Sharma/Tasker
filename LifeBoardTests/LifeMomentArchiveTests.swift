import XCTest
@testable import LifeBoard

@MainActor
final class LifeMomentArchiveTests: XCTestCase {
    func testMomentArchivePreservesConcurrentCaptionAndMediaLink() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let photos = MomentPhotos(root: folder)
        let bytes = Data([15, 20, 26, 31])
        let moment = try LifeMoment(
            title: "Trip", kind: .milestone, eventDate: Date(timeIntervalSince1970: 1_798_761_600),
            capturedTimeZone: XCTUnwrap(TimeZone(identifier: "Asia/Kolkata")), note: "First"
        )
        let repository = InMemoryLifeMomentRepository()
        let store = LifeMomentsStore(repository: repository, photos: photos)
        let saved = await store.save(moment, image: bytes, changedPhoto: true)
        XCTAssertTrue(saved)
        var revised = moment
        revised.note = "Revised"
        revised.updatedAt = moment.updatedAt.addingTimeInterval(1)
        await repository.save(revised)
        let stale = await store.archive(moment)
        XCTAssertFalse(stale)
        XCTAssertNil(store.archiveReceipt.shown)
        XCTAssertEqual(store.moments.first?.note, "Revised")
        let current = try XCTUnwrap(store.moments.first)
        await store.archive(current)
        let reopened = LifeMomentsStore(repository: repository, photos: photos)
        await reopened.load()
        await reopened.restore(try XCTUnwrap(reopened.archivedMoments.first))
        XCTAssertEqual(reopened.moments.map(\.id), [moment.id])
        XCTAssertEqual(reopened.moments.first?.capturedTimeZoneIdentifier, "Asia/Kolkata")
        XCTAssertEqual(reopened.moments.first?.eventDate, moment.eventDate)
        XCTAssertEqual(reopened.moments.first?.note, "Revised")
        XCTAssertTrue(reopened.archivedMoments.isEmpty)
        let restored = try await photos.read(moment.id)
        XCTAssertEqual(restored, bytes)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 1)
    }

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

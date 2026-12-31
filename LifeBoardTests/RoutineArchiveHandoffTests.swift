import XCTest
@testable import LifeBoard

@MainActor
final class RoutineArchiveHandoffTests: XCTestCase {
    override func setUp() async throws {
        RoutineArchiveReceipts.shared.slot = .init()
    }

    override func tearDown() async throws {
        RoutineArchiveReceipts.shared.slot = .init()
    }

    /// The page and the list behind it each have their own store.
    func testReceiptFromTheRoutinePageShowsAndUndoesOnTheList() async throws {
        let repositories = try await TrackTestRepository.makePair()
        let routine = RoutineDefinition(title: "Reset", steps: [
            .init(title: "Begin", kind: .instruction, ordinal: 0)
        ])
        try await repositories.track.saveRoutine(routine)
        func makeStore() -> TrackFoundationStore {
            TrackFoundationStore(
                repository: repositories.track,
                phaseIIRepository: repositories.phaseII,
                correctionReceiptRepository: TrackTestRepository.makeReceipts()
            )
        }
        let list = makeStore()
        let page = makeStore()
        await list.load()
        await page.load()

        let archived = await page.archiveRoutine(routine)
        XCTAssertTrue(archived)
        XCTAssertEqual(list.routineArchive.shown?.message, "Routine archived")

        await list.undoRoutineArchive()
        XCTAssertEqual(list.routines.map(\.id), [routine.id])
        XCTAssertTrue(list.archivedRoutines.isEmpty)
        XCTAssertNil(page.routineArchive.shown)
    }

    func testArchivingClosesOnlyTheRoutinePage() throws {
        let suite = "RoutineArchiveHandoffTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let router = AppRouter(defaults: defaults)
        let id = UUID()
        router.push(.routines(.library), in: .track)
        router.push(.routine(id), in: .track)

        router.leaveRoutine(id)
        XCTAssertEqual(router.path(for: .track), [.routines(.library)])

        router.leaveRoutine(id)
        XCTAssertEqual(router.path(for: .track), [.routines(.library)], "Already left: nothing else closes")
    }
}

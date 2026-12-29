import XCTest
@testable import LifeBoard

@MainActor
final class StarterPackTests: XCTestCase {
    private let habits = StarterPackHabits()

    private func makeStore() async throws -> TrackFoundationStore {
        let pair = try await TrackTestRepository.makePair()
        return TrackFoundationStore(
            repository: pair.track,
            phaseIIRepository: pair.phaseII,
            starterPackMutationApplier: habits,
            correctionReceiptRepository: TrackTestRepository.makeReceipts()
        )
    }

    private func item(_ kind: StarterPackItemKind, in pack: StarterPack) throws -> StarterPackItem {
        try XCTUnwrap(StarterPackCatalog.preview(pack).items.first { $0.kind == kind })
    }

    /// `ReceiptBar` hides itself before its Undo runs.
    private func tapUndo() async {
        UndoReceipts.track.hide()
        await UndoReceipts.track.undo()
    }

    func testAddOneIsUndoable() async throws {
        let store = try await makeStore()
        let habit = try item(.habit, in: .morningFoundation)
        let routine = try item(.routine, in: .morningFoundation)

        let problem = await store.addStarterItem(routine, from: .morningFoundation)
        XCTAssertNil(problem)
        XCTAssertEqual(store.routines.map(\.title), [routine.title])
        XCTAssertEqual(UndoReceipts.track.shown?.message, "\(routine.title) added")
        XCTAssertFalse(store.hasAdded(habit, from: .morningFoundation), "One thing at a time")
        var made = await habits.archived
        XCTAssertTrue(made.isEmpty)

        await store.addStarterItem(habit, from: .morningFoundation)
        XCTAssertEqual(store.starterPackInstallations.count, 1, "Both belong to one pack")
        await tapUndo()
        made = await habits.archived
        XCTAssertEqual(Array(made.values), [true])
        XCTAssertFalse(store.hasAdded(habit, from: .morningFoundation))
        XCTAssertTrue(store.hasAdded(routine, from: .morningFoundation))
    }

    func testUndoingTheOnlyThingLeavesNoPack() async throws {
        let store = try await makeStore()
        await store.addStarterItem(try item(.goal, in: .workdayReset), from: .workdayReset)
        await tapUndo()
        XCTAssertTrue(store.definitions.isEmpty)
        XCTAssertNil(store.installedPack(.workdayReset))
    }

    func testMedicationPackCreatesNoHabit() async throws {
        let store = try await makeStore()
        for item in StarterPackCatalog.preview(.medicationSupport).items {
            await store.addStarterItem(item, from: .medicationSupport)
        }
        let made = await habits.archived
        XCTAssertTrue(made.isEmpty)
        XCTAssertEqual(store.routines.count, 1)

        let reminder = StarterPackItem(id: "old", kind: .reminder, title: "Reminder", isSelected: true)
        let problem = await store.addStarterItem(reminder, from: .medicationSupport)
        XCTAssertNotNil(problem)
        let after = await habits.archived
        XCTAssertTrue(after.isEmpty)
    }

    func testRemovingAPackIsUndoable() async throws {
        let store = try await makeStore()
        for item in StarterPackCatalog.preview(.morningFoundation).items {
            await store.addStarterItem(item, from: .morningFoundation)
        }
        await store.removeStarterPack(try XCTUnwrap(store.installedPack(.morningFoundation)))
        XCTAssertTrue(store.routines.isEmpty)
        XCTAssertNil(store.installedPack(.morningFoundation))

        await tapUndo()
        XCTAssertEqual(store.routines.count, 1)
        XCTAssertNotNil(store.installedPack(.morningFoundation))
        let made = await habits.archived
        XCTAssertEqual(Array(made.values), [false])
    }

    func testThePackNamesWhatItHolds() {
        XCTAssertEqual(StarterPackCopy.fact(StarterPackCatalog.preview(.morningFoundation).items), "1 habit, 1 routine")
    }
}

/// Habits made, and whether each is archived.
private actor StarterPackHabits: StarterPackCanonicalMutationApplying {
    private(set) var archived: [UUID: Bool] = [:]

    func createHabit(title: String, pack: StarterPack, itemKind: StarterPackItemKind) async throws -> UUID {
        let id = UUID()
        archived[id] = false
        return id
    }

    func setHabitArchived(id: UUID, isArchived: Bool) async throws {
        archived[id] = isArchived
    }
}

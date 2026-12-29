import CoreData
import XCTest
@testable import LifeBoard

@MainActor
final class HomeLoadStateTests: XCTestCase {
    func testFailedCoreLoadIsNotEmpty() {
        XCTAssertEqual(HomeLoadState.resolve(hasLoadedCore: false, isLoading: false, coreFailed: true), .failed)
        XCTAssertEqual(
            HomeLoadState.resolve(hasLoadedCore: true, isLoading: false, coreFailed: true), .failed,
            "Earlier rows stay, but a failed refresh still says so"
        )
    }

    func testLoadingBeforeFirstLoad() {
        XCTAssertEqual(HomeLoadState.resolve(hasLoadedCore: false, isLoading: false, coreFailed: false), .loading)
        XCTAssertEqual(HomeLoadState.resolve(hasLoadedCore: false, isLoading: true, coreFailed: false), .loading)
        XCTAssertEqual(
            HomeLoadState.resolve(hasLoadedCore: false, isLoading: true, coreFailed: true), .loading,
            "A retry with nothing on screen reads as loading"
        )
    }

    func testLoadedAfterSuccess() {
        XCTAssertEqual(HomeLoadState.resolve(hasLoadedCore: true, isLoading: false, coreFailed: false), .loaded)
        XCTAssertEqual(
            HomeLoadState.resolve(hasLoadedCore: true, isLoading: true, coreFailed: false), .loaded,
            "Tasks are usable while the calendar is still loading"
        )
    }

    func testTasksWithoutAPlanAreStillLoading() {
        XCTAssertEqual(HomeLoadState.resolveHero(day: .loaded, hasHero: false, awaitsPlan: true), .loading)
        XCTAssertEqual(HomeLoadState.resolveHero(day: .loaded, hasHero: false, awaitsPlan: false), .loaded)
        XCTAssertEqual(HomeLoadState.resolveHero(day: .loaded, hasHero: true, awaitsPlan: true), .loaded)
        XCTAssertEqual(HomeLoadState.resolveHero(day: .failed, hasHero: false, awaitsPlan: false), .failed)
    }

    func testAwaitsThePlanEvenWhenNoPassIsLoading() {
        // Never read from: only its presence matters here.
        let container = NSPersistentContainer(name: "HomeLoadState", managedObjectModel: NSManagedObjectModel())
        let store = HomeLifeOSProjectionStore(
            planningRepository: CoreDataPlanningRepository(container: container),
            trackRepository: nil, phaseIIRepository: nil
        )
        XCTAssertFalse(store.isLoading)
        XCTAssertTrue(store.isAwaitingFirstPlan)

        store.recordLoadOutcome(.init(planFailed: true))
        XCTAssertFalse(store.isAwaitingFirstPlan, "A failure is reported, not waited on")
    }

    func testLoadOutcomeSetsAndClearsTheFailure() {
        let store = HomeLifeOSProjectionStore(planningRepository: nil, trackRepository: nil, phaseIIRepository: nil)
        XCTAssertFalse(store.loadFailed)

        store.recordLoadOutcome(.init(planFailed: true))
        XCTAssertTrue(store.loadFailed)
        XCTAssertTrue(store.projectionFailures.contains(.tasks))
        XCTAssertFalse(store.isNothingPlannedToday(hasFinishedTasks: false))

        store.recordLoadOutcome(.init(trackFailed: true))
        XCTAssertFalse(store.loadFailed, "Track failing does not mean today failed")
        XCTAssertFalse(store.projectionFailures.contains(.tasks))
    }
}

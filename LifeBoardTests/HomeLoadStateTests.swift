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

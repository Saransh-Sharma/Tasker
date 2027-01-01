import Synchronization
import XCTest
@testable import LifeBoard

final class BackgroundRefreshIsolationTests: XCTestCase {
    func testOffMainSchedulerDeliveryReachesMainActorBeforeUsingDependencies() async {
        let request = RefreshRequestProbe()
        let started = expectation(description: "Refresh ran on MainActor")
        // Match registration inside the main-actor AppDelegate, then simulate
        // the scheduler invoking the stored callback on a different executor.
        let callback = await MainActor.run {
            BackgroundRefreshExecution.handler { execution in
                MainActor.preconditionIsolated()
                XCTAssertTrue(request.hasExpirationHandler)
                XCTAssertTrue(execution.isRunning)
                execution.finish(success: true)
                XCTAssertFalse(execution.isRunning)
                started.fulfill()
            }
        }

        DispatchQueue.global(qos: .utility).async {
            dispatchPrecondition(condition: .notOnQueue(.main))
            callback(request)
        }

        await fulfillment(of: [started], timeout: 3)
        XCTAssertEqual(request.results, [true])
    }

    func testOffMainExpirationWinsAgainstLateSuccessAndRetry() async {
        let request = RefreshRequestProbe()
        let completed = expectation(description: "Late completion was ignored")
        let callback = BackgroundRefreshExecution.handler { execution in
            DispatchQueue.global(qos: .utility).async {
                dispatchPrecondition(condition: .notOnQueue(.main))
                request.expire()
                XCTAssertFalse(execution.isRunning)
                execution.finish(success: true)
                execution.finish(success: false)
                completed.fulfill()
            }
        }

        callback(request)
        await fulfillment(of: [completed], timeout: 3)
        XCTAssertEqual(request.results, [false])
    }

    func testExpirationDuringHandoffDoesNotStartWork() async {
        let request = RefreshRequestProbe()
        let started = expectation(description: "Expired work must be skipped")
        started.isInverted = true
        let callback = BackgroundRefreshExecution.handler { _ in started.fulfill() }

        await MainActor.run {
            callback(request)
            // Expire before the queued MainActor work can run.
            request.expire()
        }
        await fulfillment(of: [started], timeout: 0.1)
        XCTAssertEqual(request.results, [false])
    }

    func testUnexpectedTaskFailsWithoutSchedulingWork() {
        let request = RefreshRequestProbe(supportsAppRefresh: false)
        let callback = BackgroundRefreshExecution.handler { _ in XCTFail("Unexpected task started") }
        callback(request)
        XCTAssertEqual(request.results, [false])
    }
}

private final class RefreshRequestProbe: BackgroundRefreshRequest {
    let supportsAppRefresh: Bool
    private let expiration = Mutex<(@Sendable () -> Void)?>(nil)
    private let completions = Mutex<[Bool]>([])

    init(supportsAppRefresh: Bool = true) {
        self.supportsAppRefresh = supportsAppRefresh
    }

    var results: [Bool] { completions.withLock { $0 } }
    var hasExpirationHandler: Bool { expiration.withLock { $0 != nil } }

    func installExpiration(_ handler: @escaping @Sendable () -> Void) {
        expiration.withLock { $0 = handler }
    }

    func expire() {
        let handler = expiration.withLock { $0 }
        handler?()
    }

    func setTaskCompleted(success: Bool) {
        expiration.withLock { $0 = nil }
        completions.withLock { $0.append(success) }
    }
}

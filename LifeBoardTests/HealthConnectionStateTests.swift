import XCTest
@testable import LifeBoard

@MainActor
final class HealthConnectionStateTests: XCTestCase {
    private let calendar = Calendar.current

    private func status(
        read: HealthReadRequestState = .requestCompleted,
        write: HealthWriteAuthorization,
        isOn: Bool
    ) -> [HealthDomain: HealthDomainStatus] {
        [.hydration: HealthDomainStatus(
            domain: .hydration, readRequestState: read, writeAuthorizations: [.water: write], writeEnabled: isOn
        )]
    }

    func testConnectUntilHealthWasAsked() {
        XCTAssertEqual(HealthConnectionState(.notRequested), .connect)
        XCTAssertEqual(HealthConnectionState(.authorizationFailed), .connect)
        XCTAssertEqual(HealthConnectionState(.notRequested).text(), "Connect")
    }

    func testSyncedNamesTheTime() throws {
        let now = try XCTUnwrap(calendar.date(bySettingHour: 9, minute: 38, second: 0, of: Date()))
        let state = HealthConnectionState(.ready(metricCount: 3, lastSync: now))
        XCTAssertEqual(state.text(now: now), "Synced \(now.formatted(date: .omitted, time: .shortened))")
    }

    func testSharingOffIsOnlyAboutWritingThePersonTurnedOn() {
        let ready = HealthFirstSyncOutcome.ready(metricCount: 1, lastSync: nil)
        let off = HealthConnectionState(ready, statuses: status(write: .denied, isOn: true))
        XCTAssertEqual(off, .sharingOff)
        XCTAssertEqual(off.text(), "Sharing off in Settings")

        XCTAssertEqual(HealthConnectionState(ready, statuses: status(write: .denied, isOn: false)), .synced(nil))
        XCTAssertEqual(HealthConnectionState(ready, statuses: status(write: .authorized, isOn: true)), .synced(nil))
    }

    func testNoReadingsIsNeverCalledDenied() {
        let state = HealthConnectionState(.reviewedNoDataYet, statuses: status(write: .notDetermined, isOn: false))
        XCTAssertEqual(state.text(), "No Health data yet")
    }

    func testMovementShowsOnlyWhatWasRecorded() {
        XCTAssertTrue(HealthMovementFacts.today([:]).isEmpty, "No dashes before connecting")
        let now = Date()
        let facts = HealthMovementFacts.today([
            .steps: HealthAggregateValue(metric: .steps, value: 4_210, start: now, end: now)
        ])
        XCTAssertEqual(facts.map(\.metric), [.steps])
        XCTAssertEqual(facts.first?.value, 4_210.formatted())
    }
}

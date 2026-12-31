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

    func testLockSuppressesLateMovementAndOnlyMeasuredZeroAppears() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let today = calendar.startOfDay(for: date)
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: today))
        let cached = HealthAggregateValue(metric: .steps, value: 3_420, start: today, end: date)
        let late = HealthAggregateValue(metric: .steps, value: 3_510, start: today, end: date)
        var snapshot = HealthMetricsSnapshot(
            aggregates: [.steps: late],
            statuses: [.activity: .init(domain: .activity, signal: .protectedDataLocked),
                       .energy: .init(domain: .energy, signal: .recorded)]
        )
        let locked = TrackSignalSources.movementSeries(
            "steps", dates: [today], snapshot: snapshot, history: [.steps: [cached]], records: [], calendar: calendar
        )
        XCTAssertFalse(locked.isAvailable)
        XCTAssertTrue(locked.points.isEmpty)
        XCTAssertNil(HealthFirstMovementSummaryResolver.resolve(health: snapshot, manual: [], now: date).steps)
        snapshot.statuses[.activity]?.signal = .recorded
        snapshot.aggregates[.steps] = .init(metric: .steps, value: 0, start: today, end: date)
        XCTAssertTrue(HealthMovementFacts.today(snapshot.aggregates).isEmpty)
        let absent = TrackSignalSources.movementSeries(
            "steps", dates: [today], snapshot: snapshot, history: [.steps: [cached]], records: [], calendar: calendar
        )
        XCTAssertTrue(absent.points.isEmpty)
        snapshot.statuses[.activity]?.signal = .explicitZero
        snapshot.aggregates[.steps] = .init(metric: .steps, value: 0, start: today, end: date, lastSampleAt: date)
        XCTAssertEqual(HealthMovementFacts.today(snapshot.aggregates).first?.value, "0")
        let measured = TrackSignalSources.movementSeries(
            "steps", dates: [yesterday, today], snapshot: snapshot, history: [:], records: [], calendar: calendar
        )
        XCTAssertEqual(measured.points[today]?.value, 0)
        XCTAssertNil(measured.points[yesterday])
        XCTAssertNil(HealthFirstMovementSummaryResolver.resolve(health: snapshot, manual: [], now: yesterday).steps)
    }

    func testReplayedMovementImportsReplaceTheDayWithoutAddingManualSteps() throws {
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 29)))
        let next = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: date))
        let manual = try MovementContextRecord(startedAt: date, endedAt: date, steps: 500, source: .manual)
        let imported = HealthAggregateValue(metric: .steps, value: 5_210, start: date, end: next)
        let health = HealthMetricsSnapshot(
            aggregates: [.steps: imported], statuses: [.activity: .init(domain: .activity, signal: .recorded)]
        )
        let summary = HealthFirstMovementSummaryResolver.resolve(health: health, manual: [manual], now: date, calendar: calendar)
        XCTAssertEqual(summary.steps, 5_210)
        XCTAssertEqual(summary.source, .appleHealth)
        var history = health
        history.aggregates = [:]
        let series = TrackSignalSources.movementSeries(
            "steps", dates: [date, next], snapshot: history, history: [.steps: [imported, imported]],
            records: [manual], calendar: calendar
        )
        XCTAssertEqual(series.points.count, 1)
        XCTAssertEqual(series.points[date]?.value, 5_210)
        XCTAssertEqual(series.points[date]?.source, "Apple Health")
        XCTAssertNil(series.points[next])
        let fallback = HealthFirstMovementSummaryResolver.resolve(health: nil, manual: [manual], now: date, calendar: calendar)
        XCTAssertEqual(fallback.steps, 500)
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

import Foundation
import XCTest
@testable import LifeBoard

final class RetentionMilestoneTests: XCTestCase {
    private typealias Ledger = RetentionMilestones
    private typealias Name = Ledger.Name

    private func instant(_ iso: String = "2027-01-01T12:00:00Z") throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: iso))
    }

    private func fresh(at start: Date, zone: String = "UTC") throws -> Ledger {
        try XCTUnwrap(Ledger(start: start, timeZone: XCTUnwrap(TimeZone(identifier: zone)),
                             entryBuild: "11", platform: .iPhone, eligible: true, enabled: true))
    }

    private func restored(_ state: Ledger) throws -> Ledger {
        try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(state))
    }

    private func names(_ state: Ledger, at now: Date) -> Set<Name> {
        Set(state.milestones(at: now).map(\.name))
    }

    func testDisabledByDefaultIneligibleStartsAndRevokedStateRemainSilent() throws {
        let start = try instant()
        let zone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        XCTAssertNil(Ledger(start: start, timeZone: zone, entryBuild: "11", platform: .mac, eligible: true))
        XCTAssertNil(Ledger(start: start, timeZone: zone, entryBuild: "11", platform: .iPad,
                            eligible: false, enabled: true))
        XCTAssertNil(Ledger(start: start, timeZone: zone, entryBuild: "note", platform: .iPhone,
                            eligible: true, enabled: true))
        var state = try fresh(at: start)
        state.record(at: start)
        state.revoke()
        state = try restored(state)
        state.activity(at: start)
        XCTAssertNil(state.record(at: start))
        XCTAssertEqual(state.milestones(at: start), [])
        XCTAssertTrue(state.isExpired(at: start))
    }

    func testTenInstallationsReplayedTwiceIncludeSilentStarts() throws {
        let start = try instant()
        let late = start.addingTimeInterval(31 * 86_400)
        var unique = [UUID: Name]()
        for index in 0..<10 {
            var state = try fresh(at: start)
            state.activity(at: start.addingTimeInterval(10)) // A view or Skip alone earns nothing.
            for (day, count) in [(0, 6), (3, 4), (7, 2)] where index < count {
                let when = start.addingTimeInterval(Double(day * 86_400 + 30))
                let token = UUID()
                XCTAssertEqual(state.record(at: when, token: token), token)
                XCTAssertNil(state.record(at: when, token: token))
            }
            let first = state.milestones(at: start.addingTimeInterval(8 * 86_400))
            let replay = try restored(state).milestones(at: late)
            XCTAssertEqual(first, replay, "Changing upload date past day 30 must not re-key milestones")
            for row in first + replay {
                unique[row.retryKey] = row.name
            }
        }
        let totals = Dictionary(grouping: unique.values, by: { $0 }).mapValues(\.count)
        XCTAssertEqual(totals, [.start: 10, .activated: 6, .firstMinute: 6, .dayZero: 6,
                                .usefulWeek: 4, .daySeven: 2, .activatedDaySeven: 2])
    }

    func testSessionUsesInactivityAndKeepsDayZeroSeparateFromActivation() throws {
        let start = try instant()
        var active = try fresh(at: start)
        active.activity(at: start.addingTimeInterval(1_799))
        let when = start.addingTimeInterval(2_100)
        active.record(at: when)
        XCTAssertEqual(names(active, at: when), [.start, .activated, .dayZero])

        var inactive = try fresh(at: start)
        inactive.activity(at: start.addingTimeInterval(1_800))
        inactive.record(at: when)
        XCTAssertEqual(names(inactive, at: when), [.start, .dayZero])
        let next = start.addingTimeInterval(86_400)
        inactive.record(at: next)
        XCTAssertEqual(names(inactive, at: next), [.start, .dayZero, .dayOne, .usefulWeek])
    }

    func testUndoRemovesOnlyTheRelevantMilestonesAndBlocksDelayedRetries() throws {
        let start = try instant()
        var state = try fresh(at: start)
        let first = try XCTUnwrap(state.record(at: start.addingTimeInterval(60)))
        let second = try XCTUnwrap(state.record(at: start.addingTimeInterval(61)))
        let next = start.addingTimeInterval(86_400)
        state.record(at: next)
        XCTAssertEqual(names(state, at: next),
                       [.start, .firstMinute, .activated, .dayZero, .dayOne, .activatedDayOne, .usefulWeek])
        state.undo(first, at: next)
        state = try restored(state)
        XCTAssertNil(state.record(at: next, token: first))
        XCTAssertFalse(names(state, at: next).contains(.firstMinute))
        XCTAssertTrue(names(state, at: next).contains(.usefulWeek))
        state.undo(second, at: next)
        state.undo(second, at: next)
        XCTAssertEqual(names(state, at: next), [.start, .dayOne])
    }

    func testMidnightDaylightSavingAndFixedStartZoneAcrossRelaunch() throws {
        // The second local day is only 23 hours. These saves are 22 hours apart.
        let start = try instant("2027-03-13T23:59:45-08:00")
        var state = try fresh(at: start, zone: "America/Los_Angeles")
        state.record(at: start)
        state = try restored(state)
        let next = try instant("2027-03-14T22:59:45-07:00")
        state.record(at: next)
        XCTAssertTrue(names(state, at: next).isSuperset(of: [.dayOne, .usefulWeek]))
        let dayTwo = try instant("2027-03-15T00:00:00-07:00")
        var other = try fresh(at: start, zone: "America/Los_Angeles")
        other.record(at: dayTwo)
        XCTAssertEqual(names(other, at: dayTwo), [.start])
    }

    func testWindowsHaveExactBoundariesAndDistinctDays() throws {
        let start = try instant()
        var state = try fresh(at: start)
        func day(_ value: Int) -> Date { start.addingTimeInterval(Double(value) * 86_400) }
        XCTAssertNil(state.record(at: day(-1)))
        for number in [0, 0, 7, 8, 20] { state.record(at: day(number)) }
        XCTAssertEqual(names(state, at: day(20)),
                       [.start, .firstMinute, .activated, .dayZero, .daySeven, .activatedDaySeven])
        state.record(at: day(21))
        state.record(at: day(21))
        XCTAssertTrue(names(state, at: day(21)).contains(.weekFour))
        XCTAssertFalse(names(state, at: day(21)).contains(.weekFourTwice))
        state.record(at: day(27))
        XCTAssertTrue(names(state, at: day(27)).contains(.weekFourTwice))
        XCTAssertNil(state.record(at: day(28)))
        XCTAssertFalse(state.isExpired(at: day(34)))
        XCTAssertTrue(state.isExpired(at: day(35)))
        XCTAssertEqual(state.milestones(at: day(35)), [])
    }

    func testReportingContractCannotIncludeLocalIdentifiersOrActionData() throws {
        let start = try instant()
        var state = try fresh(at: start)
        let token = try XCTUnwrap(state.record(at: start))
        let rows = state.milestones(at: start)
        XCTAssertEqual(Set(rows.map(\.retryKey)).count, rows.count)
        for row in rows {
            XCTAssertNotEqual(row.retryKey, token)
            XCTAssertEqual(row.startWeek, "2026-W53")
            XCTAssertEqual(row.entryBuild, "11")
            XCTAssertEqual(row.platform, .iPhone)
            let data = try JSONEncoder().encode(row)
            let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(Set(fields.keys), ["schemaVersion", "name", "startWeek", "entryBuild",
                                              "platform", "ageBucket", "retryKey"])
        }
    }

    func testCohortWaitsForLastLocalDayAndSeventyTwoHourGrace() throws {
        let week = "2026-W53" // Latest local start Sunday 3 January in UTC−12.
        let d7 = try instant("2027-01-14T12:00:00Z")
        XCTAssertFalse(Ledger.matured(startWeek: week, at: d7.addingTimeInterval(-1)).contains(.daySeven))
        let mature = Ledger.matured(startWeek: week, at: d7)
        XCTAssertTrue(mature.isSuperset(of: [.daySeven, .usefulWeek, .activated, .dayOne]))
        XCTAssertFalse(mature.contains(.weekFour))
        let end = try instant("2027-02-03T12:00:00Z")
        XCTAssertEqual(Ledger.matured(startWeek: week, at: end), Set(Name.allCases))
        XCTAssertTrue(Ledger.matured(startWeek: "2027-W99", at: end).isEmpty)
    }

    func testLedgerBoundFailsClosedWithoutEvictingTheFirstToken() throws {
        let start = try instant()
        var state = try fresh(at: start)
        let first = try XCTUnwrap(state.record(at: start))
        for _ in 1..<Ledger.maximumTokens { state.record(at: start) }
        let next = start.addingTimeInterval(86_400)
        XCTAssertNil(state.record(at: next))
        XCTAssertNil(state.record(at: next, token: first))
        XCTAssertFalse(names(state, at: next).contains(.usefulWeek))
    }
}

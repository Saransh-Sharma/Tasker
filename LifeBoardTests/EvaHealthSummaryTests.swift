import XCTest
@testable import LifeBoard

final class EvaHealthSummaryTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    private let note = "Knee hurt after the hill"

    /// 2026-08-18, at the given hour and minute, or the day before.
    private func time(_ hour: Int, _ minute: Int, dayBefore: Bool = false) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar.date(from: DateComponents(
            year: 2026, month: 8, day: dayBefore ? 17 : 18, hour: hour, minute: minute
        ))!
    }

    private func event(_ domain: String, _ kind: String, at date: Date, value: Double?) -> NormalizedLifeEvent {
        // Water is the one health domain the Track projection calls standard.
        let sensitivity: DataSensitivity = domain == "hydration" ? .privateStandard : .privateSensitive
        var event = NormalizedLifeEventProjector(timeZone: utc).event(
            sourceID: UUID(), domain: domain, kind: kind, occurredAt: date, numericValue: value,
            sensitivity: sensitivity, provenance: note, evidenceDisplay: note, now: date
        )
        event.allowedDestinations.insert(.eva)
        event.redaction = EvidenceAuthorizationPolicy().redaction(sensitivity: sensitivity, destination: .eva)
        return event
    }

    private func healthSection(
        _ events: [NormalizedLifeEvent],
        grants: [EvaConsentPolicy.Grant] = [.health]
    ) -> EvaCloudContextSection? {
        EvaCloudContextProjection.sections(
            taskProjection: "", executiveState: nil, slashCommandState: nil, personalMemory: nil,
            evidence: EvaAuthorizedEvidenceContext(availability: .ready, events: events),
            consent: EvaConsentPolicy(schemaVersion: 2, revision: 1, grants: grants, updatedAt: time(0, 0))
        ).first { $0.category == .health }
    }

    private func rows(_ section: EvaCloudContextSection?) throws -> [[String: EvaJSONValue]] {
        guard case .array(let values) = try XCTUnwrap(section).payload else {
            XCTFail("The section should be a list of days")
            return []
        }
        return values.compactMap { value in
            if case .object(let row) = value { return row }
            return nil
        }
    }

    func testHealthSectionHasOnlyDailySummaries() throws {
        let events = [
            event("workout", "run", at: time(6, 37), value: 1_800),
            event("workout", "ride", at: time(18, 13), value: 1_500),
            event("movement", "movement", at: time(21, 41), value: 6_240),
            event("sleep", "sleepNote", at: time(7, 11, dayBefore: true), value: 25_800),
            event("hydration", "recorded", at: time(9, 23, dayBefore: true), value: 250),
            event("hydration", "recorded", at: time(15, 47, dayBefore: true), value: 500)
        ]

        let section = try XCTUnwrap(healthSection(events))
        let days = try rows(section)

        XCTAssertEqual(days.map { $0["reference"] }, [.string("DAY-2026-08-18"), .string("DAY-2026-08-17")])
        XCTAssertEqual(days.map { $0["occurredAt"] }, [
            .string("2026-08-18T00:00:00Z"), .string("2026-08-17T00:00:00Z")
        ])
        XCTAssertEqual(days.first?["source"], .string("Workouts 2"))
        XCTAssertEqual(days.last?["source"], .string("Sleep logged · Water 750 ml"))

        let sent = String(decoding: try JSONEncoder.evaCloud.encode(section), as: UTF8.self)
        for clock in ["06:37", "18:13", "21:41", "07:11", "09:23", "15:47"] {
            XCTAssertFalse(sent.contains(clock), "\(clock) is the time of a single record")
        }
        XCTAssertFalse(sent.contains(note))
        for event in events {
            XCTAssertFalse(sent.contains(String(event.sourceID.uuidString.prefix(8))))
        }
    }

    /// The 24-record cap still bounds what is read, and the day says it is partial.
    func testRecordsOverTheCapStayOutAndMarkTheDayPartial() throws {
        let events = (0 ..< 40).map { event("hydration", "recorded", at: time(8, $0), value: 50) }
        let day = try XCTUnwrap(try rows(healthSection(events)).first)
        XCTAssertEqual(day["source"], .string("Water 1200 ml"))
        XCTAssertEqual(day["freshness"], .string("partial"))
    }

    func testWithheldFieldsStayWithheld() throws {
        let section = try XCTUnwrap(healthSection([
            event("sleep", "sleepNote", at: time(7, 11), value: 25_800),
            event("movement", "movement", at: time(21, 41), value: 6_240),
            event("workout", "run", at: time(6, 37), value: 1_860),
            event("body", BodyMetricKind.bodyMass.rawValue, at: time(8, 5), value: 71.3)
        ]))

        XCTAssertEqual(try rows(section).map { $0["source"] }, [.string("Workouts 1 · Sleep logged")])
        XCTAssertEqual(try rows(section).compactMap { $0["value"] }, [])
        let sent = String(decoding: try JSONEncoder.evaCloud.encode(section), as: UTF8.self)
        for figure in ["25800", "430", "7.2", "6240", "1860", "31 min", "71.3"] {
            XCTAssertFalse(sent.contains(figure), "\(figure) was withheld before")
        }
    }

    func testNoHealthGrantSendsNothing() {
        XCTAssertNil(healthSection([event("movement", "movement", at: time(12, 0), value: 10)], grants: []))
    }
}

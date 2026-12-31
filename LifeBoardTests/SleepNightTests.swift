import XCTest
@testable import LifeBoard

final class SleepNightTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()

    /// 10:00 AM on a Wednesday.
    private lazy var now = calendar.date(from: DateComponents(year: 2026, month: 7, day: 15, hour: 10)) ?? Date()

    func testLastNightIsOnlyTheNightEndingToday() throws {
        let older = try note(from: -58, to: -50)
        XCTAssertNil(lastNight([older]), "The newest night is not last night when it ended before today")

        let recent = try note(from: -11, to: -3)
        let night = try XCTUnwrap(lastNight([older, recent]))
        XCTAssertEqual(night.notes.map(\.id), [recent.id])
        XCTAssertEqual(night.asleep, 8 * 3_600)
        XCTAssertFalse(night.isImported)
    }

    func testANapIsNotPartOfTheNight() throws {
        // 3 PM yesterday, then the night.
        let nap = try note(from: -19, to: -18)
        let sleep = try note(from: -11, to: -3)
        XCTAssertEqual(lastNight([nap, sleep])?.asleep, 8 * 3_600)
        XCTAssertNil(lastNight([nap]))

        let evening = calendar.date(byAdding: .hour, value: 8, to: now) ?? now
        let afternoonNap = try note(from: 4, to: 5)
        XCTAssertNil(SleepNights.lastNight(in: [afternoonNap], now: evening, calendar: calendar))
    }

    func testAppleHealthLeadsAndCountsOnlySleep() throws {
        let inBed = try note(from: -11, to: -3, source: .healthKit, stage: 0)
        let core = try note(from: -10.5, to: -7, source: .healthKit, stage: 3)
        let awake = try note(from: -7, to: -6.5, source: .healthKit, stage: 2)
        let deep = try note(from: -6.5, to: -3, source: .healthKit, stage: 4)
        // A second device saw part of the same sleep.
        let phone = try note(from: -10, to: -8, source: .healthKit, stage: 1)
        let typed = try note(from: -12, to: -3)
        let night = try XCTUnwrap(lastNight([typed, inBed, core, awake, deep, phone]))
        XCTAssertTrue(night.isImported)
        XCTAssertEqual(night.asleep, 7 * 3_600)
        XCTAssertEqual(SleepFact.text(night), "\(LifeBoardDuration.text(minutes: 420)) · Apple Health")
    }

    func testARatingStaysOnOneRecord() throws {
        let short = try note(from: -11, to: -10, source: .healthKit, stage: 3)
        var long = try note(from: -10, to: -3, source: .healthKit, stage: 3)
        XCTAssertNil(lastNight([short, long])?.rating, "Not rated until the person rates it")
        XCTAssertEqual(lastNight([short, long])?.ratedNote?.id, long.id)
        long.quality = 4
        XCTAssertEqual(lastNight([short, long])?.rating, 4)
    }

    private func lastNight(_ notes: [SleepNote]) -> SleepNight? {
        SleepNights.lastNight(in: notes, now: now, calendar: calendar)
    }

    /// Hours from `now`.
    private func note(
        from start: Double, to end: Double, source: WellnessCaptureSource = .manual, stage: Int? = nil
    ) throws -> SleepNote {
        try SleepNote(
            startedAt: now.addingTimeInterval(start * 3_600),
            endedAt: now.addingTimeInterval(end * 3_600),
            source: source,
            healthStageValue: stage
        )
    }
}

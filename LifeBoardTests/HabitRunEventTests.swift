import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// What `HabitRun` says happened, and when.
final class HabitRunEventTests: XCTestCase {
    private func days(_ range: ClosedRange<Int>, miss: Set<Int> = [], small: Set<Int> = [], off: Set<Int> = []) -> [HabitRun.Entry] {
        range.map { .init(number: $0, day: miss.contains($0) ? .notDone : small.contains($0) ? .small : off.contains($0) ? .off : .done) }
    }

    func testEndAndReconnectAreDated() {
        let run = HabitRun.daily(days(1...16, miss: [11, 12, 13, 14]))
        XCTAssertEqual(run.current, 12)
        XCTAssertEqual(Array(run.events.suffix(2)), [
            HabitRunEvent(number: 13, kind: .ended(at: 10)),
            HabitRunEvent(number: 16, kind: .reconnected(at: 12)),
        ])
    }

    func testCoverUsedAndEarnedAreDated() {
        // Seven show-ups with both covers in hand earn nothing; the next seven
        // finish on day 15.
        let run = HabitRun.daily(days(1...15, miss: [9]))
        XCTAssertEqual(run.events, [
            HabitRunEvent(number: 9, kind: .coverUsed(left: 1)),
            HabitRunEvent(number: 15, kind: .coverEarned(left: 2)),
        ])
        XCTAssertEqual(run.coversLeft, 2)
    }

    func testReconnectOfferNamesTheOldStreak() {
        let gone = HabitRun.daily(days(1...14, miss: [11, 12, 13, 14]))
        XCTAssertEqual(gone.reconnectOffer(on: 15), HabitReconnectOffer(previousStreak: 10, daysNeeded: 2))
        XCTAssertNotNil(gone.reconnectOffer(on: 20), "Seven days after the streak ended is in time")
        XCTAssertNil(gone.reconnectOffer(on: 21), "Eight is not")

        let oneBack = HabitRun.daily(days(1...15, miss: [11, 12, 13, 14]))
        XCTAssertEqual(oneBack.reconnectOffer(on: 15), HabitReconnectOffer(previousStreak: 10, daysNeeded: 1))
        XCTAssertNil(HabitRun.daily(days(1...16, miss: [11, 12, 13, 14])).reconnectOffer(on: 16), "Already back")
    }

    func testNoOfferWithinThirtyDaysOfTheLastReconnection() {
        let run = HabitRun.daily(days(1...30, miss: Set(11...15).union(26...30)))
        XCTAssertNil(run.reconnectOffer(on: 31))
    }

    /// The offer is a promise: showing up as asked must reconnect.
    func testEveryOfferIsKept() {
        for _ in 0..<2_000 {
            let count = Int.random(in: 1...120)
            let entries = (1...count).map { number in
                HabitRun.Entry(number: number, day: [.done, .done, .small, .notDone, .off].randomElement() ?? .done)
            }
            guard let offer = HabitRun.daily(entries).reconnectOffer(on: count + 1) else { continue }
            let back = (1...offer.daysNeeded).map { HabitRun.Entry(number: count + $0, day: .done) }
            let run = HabitRun.daily(entries + back)
            XCTAssertEqual(run.current, offer.previousStreak + 2)
            XCTAssertTrue(run.events.contains(.init(number: count + offer.daysNeeded, kind: .reconnected(at: run.current))))
        }
    }

    func testQuitHabitDatesASlipAndOffersNothing() {
        let run = HabitRun.daily(days(1...10, miss: [10]), allowsCover: false)
        XCTAssertEqual(run.events, [HabitRunEvent(number: 10, kind: .ended(at: 9))])
        XCTAssertFalse(run.usesCover)
        XCTAssertNil(run.reconnectOffer(on: 11))
    }

    func testAWeekBelowItsGoalEndsOnItsLastDay() {
        let run = HabitRun.periodic(
            [.init(showUps: 3, goal: 3, lastDay: 7), .init(showUps: 1, goal: 3, lastDay: 14), .init(showUps: 1, goal: 3, lastDay: 21)],
            firstIsPartial: false
        )
        XCTAssertEqual(run.events, [HabitRunEvent(number: 14, kind: .ended(at: 3))])
    }

    func testMarksCoverTheLastDaysAndStartWithTheHabit() {
        let entries = days(5...12, miss: [7], small: [6], off: [8]) + [.init(number: 14, day: .pending)]
        XCTAssertEqual(HabitRun.daily(entries).marks(last: 11, endingOn: 14).map(\.mark), [
            .notStarted, .done, .small, .covered, .dayOff, .done, .done, .done, .done, .dayOff, .openToday,
        ])
        XCTAssertEqual(HabitRun.daily(entries).marks(endingOn: 14).count, 30)
    }

    func testReaderMatchesTheStoredRule() async throws {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 9, hour: 12)))
        func date(_ daysAgo: Int) throws -> Date { try XCTUnwrap(calendar.date(byAdding: .day, value: -daysAgo, to: now)) }
        let created = try date(20)
        let habit = HabitDefinitionRecord(
            id: UUID(), lifeAreaID: UUID(), title: "Read", habitType: "check_in", kindRaw: HabitKind.positive.rawValue,
            trackingModeRaw: HabitTrackingMode.dailyCheckIn.rawValue, createdAt: created, updatedAt: created
        )
        let occurrences = try (0...20).map { daysAgo in
            let day = try date(daysAgo)
            return OccurrenceDefinition(
                id: UUID(), occurrenceKey: "k\(daysAgo)", scheduleTemplateID: UUID(), sourceType: .habit, sourceID: habit.id,
                scheduledAt: day, state: daysAgo == 1 ? .missed : .completed, isGenerated: true, createdAt: day, updatedAt: day
            )
        }
        let reader = HabitRunReader(
            habitRepository: HabitMemoryStore([habit]), occurrenceRepository: OccurrenceMemoryStore(occurrences),
            policies: nil, weekStartsOn: { .monday }
        )
        let loaded = try await reader.reading(for: habit.id, now: now)
        let reading = try XCTUnwrap(loaded)
        XCTAssertEqual(reading.run.current, 20)
        XCTAssertEqual(reading.run.events.last?.number, reading.today - 1)
        XCTAssertEqual(reading.date(of: reading.today - 1), calendar.startOfDay(for: try date(1)))
    }
}

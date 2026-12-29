import Combine
import XCTest
@testable import LifeBoard

/// A habit logged a moment ago belongs in History and Insights now.
@MainActor
final class RecordedLogReloadTests: XCTestCase {
    /// Habit days that change between two reads.
    private final class HabitLog: TrackHabitProjectionService, @unchecked Sendable {
        let habitID = UUID()
        let logged = LockedTestState(false)

        func occurrenceEvidence(
            from: Date, to: Date, now: Date, calendar: Calendar
        ) async throws -> [UUID: [HabitOccurrenceEvidence]] {
            [habitID: [HabitOccurrenceEvidence(
                habitID: habitID,
                day: PlanningDay(date: now, timeZone: calendar.timeZone, calendar: calendar),
                resolution: logged.read() ? .completed : .missing
            )]]
        }
    }

    func testAHabitLoggedTodayReachesHistoryAndTheEarlyCard() async throws {
        let repositories = try await TrackTestRepository.makePair()
        let habits = HabitLog()
        let store = TrackFoundationStore(
            repository: repositories.track,
            phaseIIRepository: repositories.phaseII,
            habitProjectionService: habits,
            correctionReceiptRepository: TrackTestRepository.makeReceipts()
        )
        func history() -> [TrackTimelineEntry.Content] {
            TrackTimeline.days(
                TrackTimelineSources(habits: store.habitOccurrenceHistory, habitTitles: [habits.habitID: "Read"]),
                filter: .all,
                since: .distantPast
            ).flatMap(\.entries).map(\.content)
        }
        func insight() async -> InsightWindow? {
            let events = await InsightsRecordHistory.load(from: store, habitTitles: [habits.habitID: "Read"])
            return InsightsRenderSnapshot.build(authorizedEvents: events, lens: .overview).window
        }

        await store.load()
        XCTAssertTrue(history().isEmpty)
        let before = await insight()
        XCTAssertNil(before, "Nothing logged is the only empty state")

        habits.logged.write(true)
        await store.load()
        XCTAssertEqual(history(), [.habit(id: habits.habitID, title: "Read", wasSkipped: false)])
        let after = await insight()
        XCTAssertEqual(after?.claim, "Day 1 of 14 · Habits on 1 of 1 day")
    }

    func testAFinishedTaskIsARecordedDay() throws {
        let task = DayCloseCompletionMark(
            id: UUID(), title: "Send the lease", completedAt: InsightsTestSupport.day(0).addingTimeInterval(3_600)
        )
        let events = InsightsRecordHistory.events(
            snapshot: [], water: [], habits: [:], habitTitles: [:], trackers: [], trackerEntries: [],
            finishedTasks: [task], now: InsightsTestSupport.now, calendar: InsightsTestSupport.calendar
        )
        let window = try XCTUnwrap(InsightWindow.make(
            events: events, now: InsightsTestSupport.now, calendar: InsightsTestSupport.calendar
        ))
        XCTAssertEqual(window.claim, "Day 1 of 14 · Tasks on 1 of 1 day")
        XCTAssertTrue(events.allSatisfy { $0.allowedDestinations.contains(.insights) })
    }

    func testHabitTaskAndMaintenanceSavesAskForAReload() {
        let center = NotificationCenter()
        let reloads = expectation(description: "One reload for each save")
        reloads.expectedFulfillmentCount = 3
        let subscription = RecordedLogChanges.publisher(center: center).sink { reloads.fulfill() }
        for name in RecordedLogChanges.names {
            center.post(name: name, object: nil)
        }
        wait(for: [reloads], timeout: 1)
        subscription.cancel()
    }
}

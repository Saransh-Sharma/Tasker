import XCTest
@testable import LifeBoard

@MainActor
final class JournalLibraryFilterTests: XCTestCase {
    private var scratch = URL(fileURLWithPath: "/")
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    override func setUp() async throws {
        scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("JournalLibraryFilterTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: scratch)
    }

    func testMonthGroupsAndYearCounts() {
        let days = [date(2025, 11, 3), date(2026, 12, 1), date(2026, 11, 20), date(2026, 12, 28)]
            .map { JournalDayValue(day: $0) }

        let groups = JournalLibraryGroups.months(days, calendar: calendar)
        XCTAssertEqual(groups.map(\.month), [date(2026, 12, 1), date(2026, 11, 1), date(2025, 11, 1)].map { calendar.startOfDay(for: $0) })
        XCTAssertEqual(groups[0].days.map(\.day), [date(2026, 12, 28), date(2026, 12, 1)], "Newest first")

        XCTAssertEqual(
            JournalLibraryGroups.years(days, calendar: calendar),
            [JournalYearCount(year: 2026, count: 3), JournalYearCount(year: 2025, count: 1)]
        )
        let counts = JournalLibraryGroups.monthCounts(days, year: 2026, calendar: calendar)
        XCTAssertEqual(JournalLibraryGroups.months(of: 2026, calendar: calendar).map { counts[$0] ?? 0 }.suffix(2), [1, 2])
    }

    func testWhenFilter() {
        let now = date(2026, 12, 29)
        func matches(_ filter: JournalWhenFilter, _ day: Date) -> Bool {
            filter.contains(day, now: now, calendar: calendar)
        }
        XCTAssertTrue(matches(.anyTime, date(2019, 1, 1)))
        XCTAssertTrue(matches(.thisMonth, date(2026, 12, 1)))
        XCTAssertFalse(matches(.thisMonth, date(2025, 12, 1)))
        XCTAssertTrue(matches(.year(2025), date(2025, 12, 31)))
        XCTAssertFalse(matches(.year(2025), date(2026, 1, 1)))
        let range = JournalWhenFilter.range(from: date(2026, 3, 1), to: date(2026, 3, 5))
        XCTAssertTrue(matches(range, date(2026, 3, 1)))
        XCTAssertTrue(matches(range, date(2026, 3, 5)))
        XCTAssertFalse(matches(range, date(2026, 3, 6)))
        XCTAssertEqual(JournalWhenFilter.year(2024).title, "2024", "A year is not a number with a separator")
    }

    func testWriteForPastDay() async throws {
        let repository = try await TrackTestRepository.make()
        let store = try JournalTestStore.make(repository, scratch: scratch)
        let receipts = DurableReceiptStore(directory: scratch.appendingPathComponent("Receipts", isDirectory: true))
        await store.load()
        let past = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -17, to: Date()))
        let other = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -18, to: Date()))

        // Three pages, three drafts.
        await store.saveDraftText("Today’s words", promptID: nil)
        store.dayDrafts.save("Past words", for: past)
        store.dayDrafts.save("Other words", for: other)
        XCTAssertEqual(store.dayDrafts.text(for: past), "Past words")

        let saved = await store.saveEntry("Past words", promptID: nil, on: past, receipts: receipts)
        XCTAssertTrue(saved)
        let fetched = try await repository.fetchJournalDay(containing: past)
        let day = try XCTUnwrap(fetched)
        XCTAssertEqual(day.day, Calendar.current.startOfDay(for: past))
        XCTAssertEqual(day.blocks.map(\.text), ["Past words"])
        let block = try XCTUnwrap(day.blocks.first)
        XCTAssertTrue(Calendar.current.isDate(block.createdAt, inSameDayAs: past))
        XCTAssertFalse(JournalBlockTextEdit.isEdited(block))
        XCTAssertNil(store.today)
        XCTAssertEqual(store.draft?.text, "Today’s words", "Today’s draft is untouched")
        XCTAssertEqual(store.dayDrafts.text(for: past), "")
        XCTAssertEqual(store.dayDrafts.text(for: other), "Other words")

        let receipt = try XCTUnwrap(receipts.latest(for: .journal))
        let outcome = await store.undo(receipt, receipts: receipts)
        XCTAssertEqual(outcome, .undone)
        XCTAssertEqual(store.dayDrafts.text(for: past), "Past words")
        XCTAssertEqual(store.draft?.text, "Today’s words")
        XCTAssertTrue(store.allDays.isEmpty)
    }

    func testAFutureDayCannotBeWritten() async throws {
        let repository = try await TrackTestRepository.make()
        let store = try JournalTestStore.make(repository, scratch: scratch)
        let receipts = DurableReceiptStore(directory: scratch.appendingPathComponent("Receipts", isDirectory: true))
        let tomorrow = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: Date()))

        XCTAssertFalse(JournalWritableDay.contains(tomorrow))
        XCTAssertTrue(JournalWritableDay.contains(Date()))
        let saved = await store.saveEntry("Not yet", promptID: nil, on: tomorrow, receipts: receipts)
        XCTAssertFalse(saved)
        let stored = try await repository.fetchJournalDay(containing: tomorrow)
        XCTAssertNil(stored)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }
}

import LifeBoardContracts
import XCTest
@testable import LifeBoard

/// The Journal widget knows a date and whether the journal is locked.
final class JournalWidgetSnapshotTests: XCTestCase {
    private let locale = Locale(identifier: "en_US")
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()
    private var day: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 28))! }
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 9))! }

    /// A new field here needs a reason: the file is read outside the app.
    func testTheSnapshotHasNoFieldForJournalText() throws {
        let snapshot = JournalWidgetSnapshot(lastEntryDay: day, isLocked: false)
        XCTAssertEqual(Mirror(reflecting: snapshot).children.compactMap(\.label).sorted(), ["isLocked", "lastEntryDay"])

        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        XCTAssertEqual(json.keys.sorted(), ["isLocked", "lastEntryDay"])
        XCTAssertFalse(json.values.contains { $0 is String }, "No text of any kind")
    }

    func testItSaysTheDateOfTheLastEntry() {
        let entry = copy(.init(lastEntryDay: day, isLocked: false))
        XCTAssertEqual(entry.label, "Last entry")
        XCTAssertEqual(entry.fact, "Dec 28")

        let lastYear = calendar.date(byAdding: .year, value: -1, to: day)
        XCTAssertEqual(copy(.init(lastEntryDay: lastYear, isLocked: false)).fact, "Dec 28, 2025")
    }

    func testALockedJournalSaysOnlyJournal() throws {
        let defaults = try testDefaults()
        let url = try temporaryFile()
        JournalWidgetSnapshot.publish(lastEntryDay: day, to: url, defaults: defaults)
        XCTAssertEqual(JournalWidgetSnapshot.load(from: url, defaults: defaults).lastEntryDay, day)

        // The lock is turned on after the app last wrote.
        try JournalPrivacyPolicyPersistence.save(.init(requiresAuthentication: true), to: defaults)
        let locked = JournalWidgetSnapshot.load(from: url, defaults: defaults)
        XCTAssertNil(locked.lastEntryDay)
        XCTAssertEqual(copy(locked).label, "Journal")
        XCTAssertNil(copy(locked).fact)

        // Written while locked, the file does not hold the date either.
        JournalWidgetSnapshot.publish(lastEntryDay: day, to: url, defaults: defaults)
        let stored = try JSONDecoder().decode(JournalWidgetSnapshot.self, from: Data(contentsOf: url))
        XCTAssertEqual(stored, .init(lastEntryDay: nil, isLocked: true))
    }

    func testUnreadableSettingsCountAsLocked() throws {
        let defaults = try testDefaults()
        defaults.set(Data("?".utf8), forKey: JournalWidgetSnapshot.privacyPolicyKey)
        let url = try temporaryFile()
        JournalWidgetSnapshot.publish(lastEntryDay: day, to: url, defaults: defaults)
        XCTAssertTrue(JournalWidgetSnapshot.load(from: url, defaults: defaults).isLocked)
    }

    func testTheWidgetReadsTheLockWhereTheAppKeepsIt() {
        XCTAssertEqual(JournalWidgetSnapshot.privacyPolicyKey, JournalPrivacyPolicyPersistence.defaultsKey)
    }

    private func copy(_ snapshot: JournalWidgetSnapshot) -> JournalWidgetCopy {
        JournalWidgetCopy(snapshot, now: now, locale: locale, calendar: calendar)
    }

    private func testDefaults() throws -> UserDefaults {
        let suite = "JournalWidgetSnapshotTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    private func temporaryFile() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent(AppGroupConstants.journalWidgetFileName)
    }
}

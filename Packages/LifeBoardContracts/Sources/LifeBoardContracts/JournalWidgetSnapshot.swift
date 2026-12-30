import Foundation

public extension AppGroupConstants {
    static let journalWidgetFileName = "JournalWidgetSnapshot.json"

    static var journalWidgetURL: URL? {
        containerURL?.appendingPathComponent(journalWidgetFileName)
    }
}

/// All the Journal widget may know: the day of the last entry. There is no
/// field for text, a mood or a title, so no surface can print one by accident.
public struct JournalWidgetSnapshot: Codable, Equatable, Sendable {
    /// The gallery's Journal widget since launch; a placed one keeps its place.
    public static let widgetKind = "LifeBoard.journal.v2"
    /// Where the app keeps the journal's privacy settings, in the app group.
    public static let privacyPolicyKey = "lifeboard.journal.privacy-policy.v1"

    /// `nil` with no entries, or while the journal is locked.
    public let lastEntryDay: Date?
    public let isLocked: Bool

    public init(lastEntryDay: Date?, isLocked: Bool) {
        self.lastEntryDay = isLocked ? nil : lastEntryDay
        self.isLocked = isLocked
    }

    public static func publish(
        lastEntryDay: Date?,
        to url: URL? = AppGroupConstants.journalWidgetURL,
        defaults: UserDefaults? = UserDefaults(suiteName: AppGroupConstants.suiteName)
    ) {
        let snapshot = JournalWidgetSnapshot(lastEntryDay: lastEntryDay, isLocked: isJournalLocked(in: defaults))
        guard let url, let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Asks for the lock again: it may have been turned on since the app wrote.
    public static func load(
        from url: URL? = AppGroupConstants.journalWidgetURL,
        defaults: UserDefaults? = UserDefaults(suiteName: AppGroupConstants.suiteName)
    ) -> JournalWidgetSnapshot {
        let stored = url
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(JournalWidgetSnapshot.self, from: $0) }
        return .init(
            lastEntryDay: stored?.lastEntryDay,
            isLocked: stored?.isLocked == true || isJournalLocked(in: defaults)
        )
    }

    private struct PrivacyPolicy: Decodable {
        let requiresAuthentication: Bool
    }

    /// Settings that cannot be read count as locked.
    private static func isJournalLocked(in defaults: UserDefaults?) -> Bool {
        guard let data = defaults?.data(forKey: privacyPolicyKey) else { return false }
        return (try? JSONDecoder().decode(PrivacyPolicy.self, from: data))?.requiresAuthentication ?? true
    }
}

public struct JournalWidgetCopy: Equatable, Sendable {
    /// Dropped before the fact when the text is large.
    public let label: String
    public let fact: String?

    public init(_ snapshot: JournalWidgetSnapshot, now: Date, locale: Locale = .current, calendar: Calendar = .current) {
        guard snapshot.isLocked == false, let day = snapshot.lastEntryDay else {
            label = String(localized: "Journal")
            fact = nil
            return
        }
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .month(.abbreviated).day()
        if calendar.isDate(day, equalTo: now, toGranularity: .year) == false { style = style.year() }
        label = String(localized: "Last entry")
        fact = day.formatted(style)
    }
}

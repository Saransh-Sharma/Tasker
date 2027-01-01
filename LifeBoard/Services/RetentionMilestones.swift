import Foundation

/// Local-only Growth pilot. This state is for protected device storage, never
/// ProductTelemetry. Only `Milestone` describes the candidate reporting contract.
struct RetentionMilestones: Codable, Sendable {
    enum Platform: String, Codable, Sendable {
        case iPhone, iPad, mac
    }

    enum Name: String, Codable, CaseIterable, Sendable {
        case start, activated, firstMinute, dayZero, dayOne, daySeven
        case usefulWeek, weekFour, weekFourTwice, activatedDayOne, activatedDaySeven

        fileprivate var ageBucket: String {
            switch self {
            case .start: "start"
            case .activated, .firstMinute: "firstSession"
            case .dayZero: "day0"
            case .dayOne, .activatedDayOne: "day1"
            case .daySeven, .activatedDaySeven: "day7"
            case .usefulWeek: "week1"
            case .weekFour, .weekFourTwice: "week4"
            }
        }
    }

    /// No installation ID, action token, event time, category or user content.
    struct Milestone: Encodable, Equatable, Sendable {
        let schemaVersion = 1
        let name: Name
        let startWeek: String
        let entryBuild: String
        let platform: Platform
        let ageBucket: String
        let retryKey: UUID
    }

    private struct Cohort: Codable, Sendable {
        let start: Date
        let timeZone: TimeZone
        let entryBuild: String
        let platform: Platform
        let retryKeys: [Name: UUID]
        var setupToken = UUID()

        var calendar: Calendar {
            var calendar = Calendar(identifier: .iso8601)
            calendar.timeZone = timeZone
            return calendar
        }

        func day(_ date: Date) -> Int? {
            let calendar = calendar
            return calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: date)
            ).day
        }
    }

    private struct Observation: Codable, Sendable {
        enum Timing: String, Codable, Sendable {
            case firstMinute, firstSession, later, undone
        }
        let day: Int
        let timing: Timing
    }

    // Keep a bounded retry/undo ledger. Never evict an older token to let a
    // delayed duplicate manufacture another active day.
    static let maximumTokens = 2_048
    private var cohort: Cohort?
    var setupToken: UUID? { cohort?.setupToken }
    var firstSessionOpen: Bool { lastActivity != nil }
    private var lastActivity: Date?
    private var observations: [UUID: Observation] = [:]

    init?(start: Date, timeZone: TimeZone, entryBuild: String, platform: Platform,
          eligible: Bool, enabled: Bool = false) {
        guard eligible, enabled, start.timeIntervalSince1970.isFinite,
              Self.validBuild(entryBuild) else { return nil }
        cohort = Cohort(
            start: start, timeZone: timeZone, entryBuild: entryBuild, platform: platform,
            retryKeys: Dictionary(uniqueKeysWithValues: Name.allCases.map { ($0, UUID()) })
        )
        lastActivity = start
    }

    private static func validBuild(_ build: String) -> Bool {
        !build.isEmpty && build.utf8.count <= 18 && build.utf8.allSatisfy { (48...57).contains($0) }
    }

    func isExpired(at date: Date) -> Bool {
        guard let cohort else { return true }
        return (cohort.day(date) ?? 35) >= 35
    }

    mutating func revoke() {
        cohort = nil
        lastActivity = nil
        observations.removeAll()
    }

    /// Foregrounding or interaction can keep session one open. They do not
    /// count as a save. Once the gap reaches 30 minutes, session one is over.
    mutating func activity(at date: Date) {
        guard let lastActivity, date >= lastActivity else { return }
        self.lastActivity = date.timeIntervalSince(lastActivity) < 1_800 ? date : nil
    }

    /// Call only after a successful user write. A retry must reuse the original
    /// random token, never a task ID or a value derived from private content.
    @discardableResult
    mutating func record(at date: Date, token: UUID = UUID()) -> UUID? {
        guard let cohort, date >= cohort.start, observations[token] == nil,
              observations.count < Self.maximumTokens,
              let day = cohort.day(date), (0..<28).contains(day) else { return nil }
        activity(at: date)
        let timing: Observation.Timing
        if lastActivity == nil {
            timing = .later
        } else {
            timing = date.timeIntervalSince(cohort.start) <= 60 ? .firstMinute : .firstSession
        }
        observations[token] = Observation(day: day, timing: timing)
        return token
    }

    /// Leave a tombstone so replaying a delayed success cannot undo the undo.
    mutating func undo(_ token: UUID, at date: Date) {
        guard let cohort, date >= cohort.start, !isExpired(at: date),
              let item = observations[token], item.timing != .undone else { return }
        observations[token] = Observation(day: item.day, timing: .undone)
        activity(at: date)
    }

    /// Rebuild candidates after undo. These are observations, not final rates.
    /// Delivery time and the separate analytics ID rotation do not change them.
    func milestones(at date: Date) -> [Milestone] {
        guard let cohort, date >= cohort.start, !isExpired(at: date),
              Self.validBuild(cohort.entryBuild) else { return [] }
        let saved = observations.values.filter { $0.timing != .undone }
        let days = Set(saved.map(\.day))
        let activated = saved.contains { $0.timing == .firstMinute || $0.timing == .firstSession }
        var earned: Set<Name> = [.start]
        if activated { earned.insert(.activated) }
        if saved.contains(where: { $0.timing == .firstMinute }) { earned.insert(.firstMinute) }
        if days.contains(0) { earned.insert(.dayZero) }
        if days.contains(1) {
            earned.insert(.dayOne)
            if activated { earned.insert(.activatedDayOne) }
        }
        if days.contains(7) {
            earned.insert(.daySeven)
            if activated { earned.insert(.activatedDaySeven) }
        }
        if days.intersection(0...6).count >= 2 { earned.insert(.usefulWeek) }
        let fourthWeek = days.intersection(21...27).count
        if fourthWeek >= 1 { earned.insert(.weekFour) }
        if fourthWeek >= 2 { earned.insert(.weekFourTwice) }

        let week = Self.weekLabel(cohort.start, calendar: cohort.calendar)
        return Name.allCases.compactMap { name in
            guard earned.contains(name), let key = cohort.retryKeys[name] else { return nil }
            return Milestone(name: name, startWeek: week, entryBuild: cohort.entryBuild,
                             platform: cohort.platform, ageBucket: name.ageBucket, retryKey: key)
        }
    }

    private static func weekLabel(_ date: Date, calendar: Calendar) -> String {
        String(format: "%04d-W%02d", calendar.component(.yearForWeekOfYear, from: date),
               calendar.component(.weekOfYear, from: date))
    }

    /// Reporting helper. Wait for a Sunday starter in UTC−12 (the last local
    /// day to close globally), then allow 72 hours for late observations.
    /// Maturity does not require retaining or joining individual installations.
    static func matured(startWeek: String, at date: Date) -> Set<Name> {
        var calendar = Calendar(identifier: .iso8601)
        guard startWeek.utf8.count == 8, let year = Int(startWeek.prefix(4)),
              let week = Int(startWeek.suffix(2)), let zone = TimeZone(secondsFromGMT: -43_200)
        else { return [] }
        calendar.timeZone = zone
        let parts = DateComponents(weekday: 2, weekOfYear: week, yearForWeekOfYear: year)
        guard let monday = calendar.date(from: parts), weekLabel(monday, calendar: calendar) == startWeek,
              let elapsed = calendar.dateComponents([.day], from: monday, to: date).day else { return [] }
        return Set(Name.allCases.filter { name in
            let lastDay: Int
            switch name {
            case .start, .dayZero: lastDay = 0
            case .activated, .firstMinute, .dayOne, .activatedDayOne: lastDay = 1
            case .usefulWeek: lastDay = 6
            case .daySeven, .activatedDaySeven: lastDay = 7
            case .weekFour, .weekFourTwice: lastDay = 27
            }
            return elapsed >= 7 + lastDay + 3
        })
    }
}

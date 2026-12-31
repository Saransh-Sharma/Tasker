import Foundation

/// How long a memory is kept. "Never" is stored as no choice at all.
enum EvaMemoryForgetAfter: String, Codable, CaseIterable, Identifiable, Sendable {
    case never
    case thirtyDays
    case ninetyDays
    case oneYear

    var id: String { rawValue }

    var title: String {
        switch self {
        case .never: String(localized: "Never")
        case .thirtyDays: String(localized: "30 days")
        case .ninetyDays: String(localized: "90 days")
        case .oneYear: String(localized: "1 year")
        }
    }

    func date(from start: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .never: nil
        case .thirtyDays: calendar.date(byAdding: .day, value: 30, to: start)
        case .ninetyDays: calendar.date(byAdding: .day, value: 90, to: start)
        case .oneYear: calendar.date(byAdding: .year, value: 1, to: start)
        }
    }
}

extension EvaMemoryStatement {
    /// Counted from the day it is chosen, not from the day the memory was
    /// saved: "30 days" on an old memory must not delete it at once.
    mutating func setForgetAfter(_ choice: EvaMemoryForgetAfter, now: Date = Date(), calendar: Calendar = .current) {
        forgetAfter = choice == .never ? nil : choice
        expiresAt = choice.date(from: now, calendar: calendar)
    }

    func isExpired(at now: Date) -> Bool {
        expiresAt.map { $0 <= now } ?? false
    }
}

extension EvaMemoryStoreV3 {
    /// Changes the words and nothing else: same id, saved date and expiry.
    mutating func edit(id: UUID, text: String) {
        guard let index = statements.firstIndex(where: { $0.id == id }) else { return }
        statements[index].text = String(text.prefix(Self.maxStatementCharacters))
    }

    mutating func setForgetAfter(_ choice: EvaMemoryForgetAfter, id: UUID, now: Date = Date()) {
        guard let index = statements.firstIndex(where: { $0.id == id }) else { return }
        statements[index].setForgetAfter(choice, now: now)
    }

    mutating func removeExpired(now: Date = Date()) {
        statements.removeAll { $0.isExpired(at: now) }
    }
}

extension EvaMemoryDefaultsStoreV3 {
    /// Call once at launch. `load()` already drops expired memories before
    /// anything can read or send them; this also takes them off the device
    /// when Eva is not opened.
    static func forgetExpired() {
        _ = load()
    }
}

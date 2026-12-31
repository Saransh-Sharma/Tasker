import Foundation

/// The last five searches, newest first.
enum SearchRecents {
    static let limit = 5

    static func adding(_ typed: String, to recents: [String]) -> [String] {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.isEmpty == false else { return recents }
        let others = recents.filter { $0.caseInsensitiveCompare(text) != .orderedSame }
        return Array(([text] + others).prefix(limit))
    }
}

/// Kept on this device only.
@MainActor
struct SearchRecentsStore {
    static let key = "search.recents.v1"

    var defaults: UserDefaults = .standard

    func load() -> [String] {
        Array((defaults.stringArray(forKey: Self.key) ?? []).prefix(SearchRecents.limit))
    }

    func save(_ recents: [String]) {
        defaults.set(recents, forKey: Self.key)
    }

    func clear() {
        defaults.removeObject(forKey: Self.key)
    }
}

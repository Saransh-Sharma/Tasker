import Foundation

/// Where a hit sits in the list. Titles first, then text inside open records,
/// then finished ones.
enum SearchRank: Int, Comparable, Sendable {
    case titleStart, title, body, doneTitle, doneBody

    static func < (left: SearchRank, right: SearchRank) -> Bool {
        left.rawValue < right.rawValue
    }
}

/// What was typed, ready to compare. Nil until there are two characters.
struct SearchQuery: Equatable, Sendable {
    static let shortest = 2

    let text: String
    private let words: [String]

    init?(_ typed: String) {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= Self.shortest else { return nil }
        self.text = text
        words = Self.folded(text).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// The rank of a record that holds every word typed, or nil.
    func rank(title: String, body: [String?] = [], isDone: Bool = false) -> SearchRank? {
        let title = Self.folded(title)
        if words.allSatisfy({ title.contains($0) }) {
            guard isDone == false else { return .doneTitle }
            return title.hasPrefix(words[0]) ? .titleStart : .title
        }
        let body = Self.folded(body.compactMap { $0 }.joined(separator: "\n"))
        guard words.allSatisfy({ title.contains($0) || body.contains($0) }) else { return nil }
        return isDone ? .doneBody : .body
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }
}

import Foundation

/// Checks a finished reply against the reply rules both Eva prompts state.
///
/// Pure and read-only: it reports, it never rewrites. The Worker’s eval runs
/// `Services/EVACloud/tools/reply-rules.ts`, which holds the same patterns; both
/// sides are tested against `Services/EVACloud/eval/reply-rules-corpus.json`.
enum EvaReplyRules {
    enum Violation: Equatable, Sendable {
        case tooLong
        case firstPerson
        case bannedOpener(String)
        case offerAtEnd
        case unknownNumber(String)
    }

    static let sentenceLimit = 2

    /// - Parameters:
    ///   - numbersInContext: every number the reply may use, written the way a
    ///     reply writes it ("2:00", not "14:00:00Z"). `numbers(in:)` reads them
    ///     from text.
    ///   - askedForDetail: true when the question asked for more than the short
    ///     answer, which lifts the length rule only.
    static func violations(
        in reply: String,
        numbersInContext: Set<String>,
        askedForDetail: Bool = false
    ) -> [Violation] {
        let text = plainText(reply)
        let units = sentences(in: text)
        var found: [Violation] = []

        if askedForDetail == false, units.count > sentenceLimit { found.append(.tooLong) }
        if firstMatch(Pattern.firstPerson, in: text) != nil { found.append(.firstPerson) }
        if let opener = firstMatch(Pattern.opener, in: text) { found.append(.bannedOpener(opener)) }
        if let last = units.last, firstMatch(Pattern.offer, in: last) != nil { found.append(.offerAtEnd) }

        let known = Set(numbersInContext.map(normalized))
        found += numbers(in: reply).filter { known.contains($0) == false }.map(Violation.unknownNumber)
        return found
    }

    /// Numbers in order of first use, without repeats. Digits and the words two
    /// to twelve count; "one" does not, because it is mostly a pronoun. Evidence
    /// ids and list markers are not numbers.
    static func numbers(in text: String) -> [String] {
        var seen = Set<String>()
        return allMatches(Pattern.number, in: plainText(text))
            .map(normalized)
            .filter { seen.insert($0).inserted }
    }

    // MARK: - Reading

    private enum Pattern {
        static let evidenceID = #"\s*\[[A-Z]{1,3}-[0-9A-Za-z]{4,}\]"#
        static let lineMarker = #"(?m)^[ \t]*(?:(?:[-*•>]|#{1,6}|\d{1,2}[.)])[ \t]+)+"#
        static let emphasis = #"\*\*|__|`"#
        /// Quoted text is a name, so its words and full stops are not Eva’s.
        static let quoted = #"“[^”\n]*?([.!?…]?)”|"[^"\n]*?([.!?…]?)""#
        static let sentenceEnd =
            #"(?<![aApP]\.[mM]|\b[DdMm]r|\bMrs|\bMs|\bSt|\bvs|\be\.g|\bi\.e)([.!?…]+[)\]’']*)[ \t]+(?!\p{Ll})"#
        static let firstPerson = #"^I(?=$|[\s,’'])"#
        /// "Great Expectations is due" opens with a name, not with praise.
        static let opener =
            #"^(?:(?:[Ss]ure|[Gg]reat)(?![\p{L}\p{N}])(?!\s(?!I(?:$|[\s’']))\p{Lu})|[Ii]t seems(?!\p{L}))"#
        static let offer =
            #"(?i)\b(?:let me know|want me to|like me to|would you like (?:to|help|a|some)\b|happy to help|here to help|need anything|feel free to|(?:shall|should|can|could) I\b|I can also)|\banything else\?"#
        static let number =
            #"(?i)(?<![\p{L}\p{N}])(?:\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:[:.]\d+)*|(?:two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)(?![\p{L}\p{N}]))"#
    }

    private static let numberWords = [
        "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7",
        "eight": "8", "nine": "9", "ten": "10", "eleven": "11", "twelve": "12"
    ]

    private static func plainText(_ text: String) -> String {
        replacing(
            Pattern.emphasis,
            in: replacing(Pattern.lineMarker, in: replacing(Pattern.evidenceID, in: text, with: ""), with: ""),
            with: ""
        )
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Each line counts, so a five-line list is five sentences.
    private static func sentences(in plainText: String) -> [String] {
        let unquoted = replacing(Pattern.quoted, in: plainText, with: "Q$1$2")
        return replacing(Pattern.sentenceEnd, in: unquoted, with: "$1\n")
            .components(separatedBy: .newlines)
            .filter { $0.rangeOfCharacter(from: .alphanumerics) != nil }
    }

    private static func normalized(_ number: String) -> String {
        if let digits = numberWords[number.lowercased()] { return digits }
        return replacing(#"^0+(?=\d)"#, in: number.replacingOccurrences(of: ",", with: ""), with: "")
    }

    private static func replacing(_ pattern: String, in text: String, with template: String) -> String {
        text.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        text.range(of: pattern, options: .regularExpression).map { String(text[$0]) }
    }

    private static func allMatches(_ pattern: String, in text: String) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        return expression
            .matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { match in Range(match.range, in: text).map { String(text[$0]) } }
    }
}

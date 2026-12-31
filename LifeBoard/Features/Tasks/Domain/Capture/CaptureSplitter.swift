import Foundation

/// One text that holds several tasks.
struct CaptureSplit: Equatable, Sendable {
    let texts: [String]
    /// Written on lines of their own. One long line is only offered as several.
    let isByLine: Bool
}

/// Splits only where the person clearly started another task: a new line, "; ",
/// " and then ", or a numbered or bulleted list. A plain "and" or a comma is as
/// often inside one task ("bread and butter", "Fri, 3 Aug").
enum CaptureSplitter {
    private static let maximumTasks = 50
    private static let maximumLength = 200
    private static let marker = #"^\s*(?:(?:[-*\x{2022}\x{2013}]|\d{1,2}[.)]|\[[ x]?\])\s+)+"#

    static func split(_ text: String) -> CaptureSplit? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix("?") == false, QuickCaptureSavePolicy.looksLikeProse(trimmed) == false else { return nil }
        let lines = trimmed.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.isEmpty == false }
        if lines.count > 1 {
            // A heading or a question in it makes it a message, not a list.
            guard lines.contains(where: { $0.hasSuffix(":") || $0.hasSuffix("?") }) == false else { return nil }
            return tasks(lines).map { CaptureSplit(texts: $0, isByLine: true) }
        }
        let pieces = numbered(trimmed) ?? parts(of: trimmed, separator: #"(?:^|\s)\x{2022}\s+"#)
            ?? parts(of: trimmed, separator: #"\s*;\s+(?:and\s+then\s+)?|,?\s+and\s+then\s+"#)
        return pieces.flatMap(tasks).map { CaptureSplit(texts: $0, isByLine: false) }
    }

    /// Nil unless every part could be a task and there are at least two.
    private static func tasks(_ parts: [String]) -> [String]? {
        let texts = parts
            .map { $0.replacingOccurrences(of: marker, with: "", options: [.regularExpression, .caseInsensitive]) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { text in text.contains { $0.isLetter || $0.isNumber } }
        guard (2...maximumTasks).contains(texts.count),
              texts.allSatisfy({ $0.count <= maximumLength }) else { return nil }
        return texts
    }

    /// "1. Buy milk 2. Call mom": only when the numbers count up from 1.
    private static func numbered(_ text: String) -> [String]? {
        let hidden = TaskCaptureParser.hidingQuotes(in: text)
        let marks = TaskCaptureParser.allRegexMatches(#"(?:^|\s)(\d{1,2})[.)]\s+(?=\S)"#, in: hidden)
        let numbers = marks.compactMap { TaskCaptureParser.captured($0.groups, 1, in: hidden).flatMap(Int.init) }
        guard numbers.count > 1, numbers == Array(1...numbers.count),
              marks.first?.range.lowerBound == hidden.startIndex else { return nil }
        return pieces(of: text, between: marks.map { NSRange($0.range, in: hidden) })
    }

    /// Nil when the separator is not there. Separators in quotes do not count.
    private static func parts(of text: String, separator: String) -> [String]? {
        let hidden = TaskCaptureParser.hidingQuotes(in: text)
        let marks = TaskCaptureParser.allRegexMatches(separator, in: hidden)
        return marks.isEmpty ? nil : pieces(of: text, between: marks.map { NSRange($0.range, in: hidden) })
    }

    private static func pieces(of text: String, between separators: [NSRange]) -> [String] {
        let source = text as NSString
        var start = 0
        var pieces: [String] = []
        for separator in separators {
            pieces.append(source.substring(with: NSRange(location: start, length: separator.location - start)))
            start = NSMaxRange(separator)
        }
        pieces.append(source.substring(from: start))
        return pieces
    }
}

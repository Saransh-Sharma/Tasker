import Foundation

/// Finds sentences where a reply says it changed something the app did not
/// change, and replaces them with "No changes made". English only: a reply in
/// another language passes through untouched.
enum EvaWriteClaimDetector {
    enum Action: Hashable, Sendable { case create, move, complete, delete, change }

    /// One change the app really made in this chat.
    struct AppliedChange: Equatable, Sendable {
        let title: String
        let actions: Set<Action>
    }

    static var replacement: String { String(localized: "No changes made") }

    /// The reply with every unsupported claim taken out. The first becomes
    /// "No changes made"; the rest go.
    static func corrected(_ reply: String, applied: [AppliedChange]) -> String {
        var didReplace = false
        let lines = reply.components(separatedBy: "\n").compactMap { line -> String? in
            var kept: [String] = []
            var changed = false
            for sentence in sentences(in: line) {
                guard let actions = claimedActions(in: sentence),
                      isSupported(sentence, actions: actions, by: applied) == false else {
                    kept.append(sentence)
                    continue
                }
                changed = true
                if didReplace == false {
                    didReplace = true
                    kept.append(replacement + ". ")
                }
            }
            guard changed else { return line }
            let text = kept.joined().trimmingCharacters(in: .whitespaces)
            // Alone on its line it is a label, so it takes no period.
            if text == replacement + "." { return replacement }
            return text.isEmpty ? nil : text
        }
        return didReplace ? lines.joined(separator: "\n") : reply
    }

    /// What the sentence says was done, or `nil` when it claims nothing.
    static func claimedActions(in sentence: String) -> Set<Action>? {
        let text = normalized(sentence)
        guard text.isEmpty == false, text.hasSuffix("?") == false else { return nil }
        if matches(text, #"^(?:done|all set)[.!]$"#) { return Set(verbs.values.flatMap { $0 }) }
        // A condition or a fact about the past is not a claim about now.
        guard matches(text, #"\b(?:if|when|once|unless|until|before|after) (?:i|eva)\b"#) == false,
              matches(text, #"\b(?:times|twice|once|since|ago|yesterday|earlier|last (?:night|week|month|year|time)|by you)\b"#) == false
        else { return nil }

        let verb = "(" + verbs.keys.sorted().joined(separator: "|") + ")"
        let adverbs = "(?:(?:just|already|now|also|successfully|went ahead and|gone ahead and) )*"
        // "I've put together", "I've created a plan": words, not records.
        let notWriting = #"(?! up\b)(?! (?:a|an|this)(?: \w+){0,2} (?:plan|list|summary|outline|draft|breakdown|table|version)\b)"#
        let patterns = [
            #"\b(?:i|we|eva|lifeboard)(?:'ve|'s| have| has)? "# + adverbs + verb + #"\b"# + notWriting,
            #"\b(?:has|have) "# + adverbs + "been " + adverbs + verb + #"\b"#,
            #"(?:\bis|\bare|'s) now "# + verb + #" (?:for|to|on|at)\b"#,
            "^" + verb + #" (?:it|that|them|this|your|the|all|both|\d+|["“])"#,
            "^(moved|rescheduled|pushed|shifted) .+ to (?:today|tomorrow|next|mon|tue|wed|thu|fri|sat|sun|\\d)"
        ]
        var actions: Set<Action> = []
        for (index, pattern) in patterns.enumerated() {
            guard let found = firstCapture(in: text, pattern: pattern) else { continue }
            // "3 tasks have been completed" states a fact about the day.
            if index == 1, passiveFacts.contains(found) { continue }
            // "Completed 3 tasks" states a fact; "Set the timer" is advice.
            if index == 3, ["completed", "logged", "set"].contains(found) { continue }
            actions.formUnion(verbs[found] ?? [])
        }
        return actions.isEmpty ? nil : actions
    }

    private static let passiveFacts: Set<String> = ["completed", "logged", "scheduled", "booked", "saved", "set"]

    private static let verbs: [String: Set<Action>] = [
        "moved": [.move], "rescheduled": [.move], "pushed": [.move], "shifted": [.move],
        "deferred": [.move], "postponed": [.move], "delayed": [.move], "set": [.move, .change],
        "scheduled": [.move, .create], "booked": [.move, .create],
        "created": [.create], "added": [.create], "logged": [.create], "saved": [.create, .change],
        "completed": [.complete], "marked": [.complete, .change],
        "deleted": [.delete], "removed": [.delete], "cleared": [.delete], "canceled": [.delete], "cancelled": [.delete],
        "updated": [.change, .move], "changed": [.change, .move], "renamed": [.change]
    ]

    private static func isSupported(_ sentence: String, actions: Set<Action>, by applied: [AppliedChange]) -> Bool {
        let fitting = applied.filter { $0.actions.isDisjoint(with: actions) == false }
        guard fitting.isEmpty == false else { return false }
        if fitting.contains(where: { sentence.localizedCaseInsensitiveContains($0.title) }) { return true }
        // It names something else in quotes, so it is not about these.
        return sentence.contains("“") == false && sentence.contains("\"") == false
    }

    /// Straight apostrophes, one space, no list marker or emphasis marks.
    private static func normalized(_ sentence: String) -> String {
        sentence
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"[*_`]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^\s*(?:[-•>#]+|\d+[.)])\s+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
            .lowercased()
    }

    private static func sentences(in line: String) -> [String] {
        var result: [String] = []
        line.enumerateSubstrings(in: line.startIndex..., options: .bySentences) { _, _, enclosing, _ in
            result.append(String(line[enclosing]))
        }
        return result
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func firstCapture(in text: String, pattern: String) -> String? {
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}

extension EvaWriteClaimDetector.AppliedChange {
    init(card: EvaProposalCard) {
        let actions: Set<EvaWriteClaimDetector.Action> = switch card.kind {
        case .create: [.create]
        case .edit: [.move, .complete, .change]
        case .move, .shorten, .deferred: [.move, .change]
        case .drop: [.move, .delete]
        case .delete: [.delete]
        case .unchanged, .noOp, .needsReview: []
        }
        self.init(title: card.title, actions: actions)
    }

    /// Changes the cards in a chat record as applied and not undone.
    static func applied(in messages: [ChatMessageRenderModel]) -> [Self] {
        messages.flatMap { message -> [Self] in
            guard let payload = message.cardPayload else { return [] }
            if let proposal = payload.evaProposal {
                guard payload.status == .applied else { return [] }
                return proposal.cards.filter { proposal.appliedCardIDs.contains($0.id) }.map(Self.init(card:))
            }
            guard payload.cardType == .undo, payload.status != .undone else { return [] }
            return payload.captureReferences.map { Self(title: $0.title, actions: [.create]) }
        }
    }
}

import Foundation

/// A value the person removed from a capture. Its words stay in the title.
///
/// Keyed by the recognized words, so reading the same text again does not bring
/// the value back, and editing those words lets the parser read them afresh.
public struct CaptureDismissal: Codable, Hashable, Sendable {
    /// One chip's worth of meaning: a date and its time are dismissed together.
    public enum Field: String, Codable, Hashable, Sendable {
        case when, duration, repeatPattern, priority, project, tag, context, reminder, deadline

        init(_ kind: CaptureTokenPiece.Kind) {
            switch kind {
            case .date, .time: self = .when
            case .duration: self = .duration
            case .repeatPattern: self = .repeatPattern
            case .priority: self = .priority
            case .project: self = .project
            case .tag: self = .tag
            case .context: self = .context
            case .reminder: self = .reminder
            case .deadline: self = .deadline
            }
        }

        init(_ field: CaptureValueField) {
            switch field {
            case .when: self = .when
            case .reminder: self = .reminder
            case .duration: self = .duration
            case .repeatPattern: self = .repeatPattern
            }
        }
    }

    public let field: Field
    public let words: [String]

    /// The dismissal for a chip shown for `text`, or nil when the chip did not
    /// come from words the parser recognizes there.
    init?(
        chip: InterpretationChip,
        in text: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        // "3-4pm" is both a time and a length; the chip says which one it is.
        let shown = chip.valueField.map { Field($0) }
        let claimed = TaskCaptureParser.pieces(text, now: now, calendar: calendar)
            .filter { chip.sourceTexts.contains($0.text) && (shown == nil || Field($0.kind) == shown) }
        guard let first = claimed.first else { return nil }
        field = Field(first.kind)
        words = claimed.map { Self.normalized($0.text) }
    }

    func covers(_ kind: CaptureTokenPiece.Kind, _ text: String) -> Bool {
        field == Field(kind) && words.contains(Self.normalized(text))
    }

    /// The dismissals `text` still honours: those whose words are unchanged.
    static func active(
        _ dismissals: [CaptureDismissal],
        in text: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [CaptureDismissal] {
        guard dismissals.isEmpty == false else { return [] }
        let pieces = TaskCaptureParser.pieces(text, now: now, calendar: calendar)
        return dismissals.filter { dismissal in
            let current = pieces
                .filter { Field($0.kind) == dismissal.field }
                .map { normalized($0.text) }
            // Each tag is its own chip; every other field has one.
            return dismissal.field == .tag
                ? dismissal.words.allSatisfy(current.contains)
                : dismissal.words == current
        }
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

extension LifeThreadIntentResolution {
    func honouring(_ dismissals: [CaptureDismissal]) -> LifeThreadIntentResolution {
        honouring(CaptureEdits(dismissals: dismissals))
    }
}

extension InterpretationChip {
    public var isRemovable: Bool { sourceTexts.isEmpty == false }

    /// Chips still shown for the same words, now with another value. Taking the
    /// date away moves a "remind me" to later today.
    static func changed(from old: [InterpretationChip], to new: [InterpretationChip]) -> [InterpretationChip] {
        new.filter { chip in
            chip.isRemovable && old.contains { $0.sourceTexts == chip.sourceTexts && $0.label != chip.label }
        }
    }

    /// The value with its name, for VoiceOver: "Reminder today 8:00 PM".
    var spokenValue: String {
        switch systemImage {
        case "bell":
            let day = [String(localized: "Today"), String(localized: "Tomorrow")].first { label.hasPrefix($0) }
            let value = day.map { $0.lowercased() + label.dropFirst($0.count) } ?? label
            return String(localized: "Reminder \(value)")
        case "repeat":
            return String(localized: "Repeat \(label)")
        default:
            return label
        }
    }
}

extension LifeThreadComposerCoordinator {
    /// Clears one value from the preview. The draft text is not touched.
    func dismiss(_ chip: InterpretationChip) {
        guard case .captureDraft(let draft)? = interpretation?.resolution,
              let dismissal = CaptureDismissal(chip: chip, in: draft.text) else { return }
        captureDismissals.append(dismissal)
        showInterpretation(for: draft.reading(captureEdits))
    }

    /// Editing the words of a removed or picked value lets the parser read them again.
    func dropStaleEdits(since oldText: String) {
        captureEdits.keepCurrent(from: oldText, to: draftText)
    }
}

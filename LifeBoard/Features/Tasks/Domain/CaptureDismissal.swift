import Foundation

/// A value the person removed from a capture. Its words stay in the title.
///
/// Keyed by the recognized words, so reading the same text again does not bring
/// the value back, and editing those words lets the parser read them afresh.
public struct CaptureDismissal: Codable, Hashable, Sendable {
    /// One chip's worth of meaning: a date and its time are dismissed together.
    public enum Field: String, Codable, Hashable, Sendable {
        case when, duration, repeatPattern, priority, project, tag, context, reminder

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
        let claimed = TaskCaptureParser.pieces(text, now: now, calendar: calendar)
            .filter { chip.sourceTexts.contains($0.text) }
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

extension LifeThreadCaptureDraft {
    /// The same draft with its values read again, minus the dismissed ones.
    func honouring(_ dismissals: [CaptureDismissal]) -> LifeThreadCaptureDraft {
        guard dismissals.isEmpty == false, let seed, seed.parsedCapture != nil else { return self }
        return LifeThreadCaptureDraft(
            id: id,
            kind: kind,
            text: text,
            attachments: attachments,
            destination: destination,
            seed: CaptureSeed(
                rawText: seed.rawText,
                parsedCapture: TaskCaptureParser.parse(text, dismissing: dismissals),
                inputSource: seed.inputSource
            )
        )
    }
}

extension LifeThreadIntentResolution {
    func honouring(_ dismissals: [CaptureDismissal]) -> LifeThreadIntentResolution {
        guard dismissals.isEmpty == false else { return self }
        switch self {
        case .captureDraft(let draft):
            return .captureDraft(draft.honouring(dismissals))
        case .clarification(let request):
            return .clarification(ClarificationRequest(
                question: request.question,
                options: request.options.map { option in
                    ClarificationOption(
                        id: option.id,
                        label: option.label,
                        systemImage: option.systemImage,
                        resolution: option.resolution.honouring(dismissals)
                    )
                },
                originalText: request.originalText
            ))
        case .answer, .transactionPreview, .navigation, .surfaceAction:
            return self
        }
    }
}

extension InterpretationChip {
    public var isRemovable: Bool { sourceTexts.isEmpty == false }
}

extension LifeThreadComposerCoordinator {
    /// Clears one value from the preview. The draft text is not touched.
    func dismiss(_ chip: InterpretationChip) {
        guard case .captureDraft(let draft)? = interpretation?.resolution,
              let dismissal = CaptureDismissal(chip: chip, in: draft.text) else { return }
        captureDismissals.append(dismissal)
        showInterpretation(for: draft.honouring(captureDismissals))
    }

    /// Editing the words of a dismissed value lets the parser read them again.
    func dropStaleDismissals() {
        guard captureDismissals.isEmpty == false else { return }
        captureDismissals = CaptureDismissal.active(captureDismissals, in: draftText)
    }
}

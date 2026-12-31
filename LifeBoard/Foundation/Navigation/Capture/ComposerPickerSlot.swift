import SwiftUI

/// Which chip’s picker is open, and which chip was set last.
struct ComposerPickerFocus: Equatable {
    var open: CaptureValueField?
    /// The chip the person just set. Its new value is not news to them.
    var edited: CaptureValueField?
}

/// Content at its own height while there is room, and scrolling inside whatever
/// is left when there is not. The composer stands on the keyboard, so on a small
/// phone anything rigid above the field ends up under the status bar.
struct ComposerFittingScroll<Content: View>: View {
    /// One row of controls stays in reach however little room there is.
    private static var minimumHeight: CGFloat { 52 }

    @ViewBuilder let content: Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ScrollView(.vertical) {
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.never)
        .frame(minHeight: min(contentHeight, Self.minimumHeight), maxHeight: max(contentHeight, 1))
    }
}

/// The choices for the chip that is open, when the text still has that chip.
struct ComposerOpenPicker: View {
    let interpretation: ComposerInterpretation
    let edits: CaptureEdits
    @Binding var picker: ComposerPickerFocus
    let onPick: (CaptureValueChange) -> Void

    var body: some View {
        if let field = picker.open, let parsed = interpretation.taskCapture, isShown(field) {
            ComposerValuePicker(field: field, parsed: parsed) { change, isFinished in
                picker = ComposerPickerFocus(open: isFinished ? nil : field, edited: field)
                onPick(change)
            }
            .id(field)
            .frame(maxWidth: .infinity, alignment: .leading)
            .transition(.opacity)
        }
    }

    private func isShown(_ field: CaptureValueField) -> Bool {
        ComposerChipItem.items(for: interpretation, edits: edits).contains { $0.field == field }
    }
}

extension LifeThreadComposerHost {
    /// Between the field and the keyboard, in the room that is left.
    @ViewBuilder
    var openValuePicker: some View {
        if valuePicker.open != nil, showsInterpretationRow, let interpretation = composer.interpretation {
            ComposerFittingScroll {
                ComposerOpenPicker(
                    interpretation: interpretation,
                    edits: composer.captureEdits,
                    picker: $valuePicker,
                    onPick: { change in
                        composer.choose(change)
                        // The picker sets edited before this callback. Intermediate
                        // choices stay in the picker without moving the caret.
                        guard valuePicker.open == nil, let field = valuePicker.edited,
                              let index = ComposerFactCaret.index(
                                after: field, in: composer.draftText,
                                dismissing: composer.captureDismissals
                              ) else { return }
                        factSelection = TextSelection(insertionPoint: index)
                    }
                )
                .padding(12)
            }
            .background(
                Color.lifeboard(.surfaceSecondary),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .transition(.opacity)
        }
    }
}

/// The original text is never rewritten by an edit. Use the parser's UTF-16
/// ranges, so a second mention, emoji or a preceding fragment cannot put the
/// caret in the wrong word. A fact supplied solely by a picker has no range.
enum ComposerFactCaret {
    static func index(
        after field: CaptureValueField,
        in text: String,
        dismissing dismissals: [CaptureDismissal] = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String.Index? {
        let kinds: Set<CaptureTokenPiece.Kind> = switch field {
        case .when: [.date, .time]
        case .repeatPattern: [.repeatPattern]
        case .duration: [.duration]
        case .reminder: [.reminder]
        }
        let pieces = TaskCaptureParser.pieces(text, now: now, calendar: calendar, dismissing: dismissals)
        return pieces.compactMap { piece -> String.Index? in
            guard kinds.contains(piece.kind), let range = piece.sourceRange else { return nil }
            return Range(CaptureHighlightMapper.trimmed(range, in: text), in: text)?.upperBound
        }.max()
    }
}

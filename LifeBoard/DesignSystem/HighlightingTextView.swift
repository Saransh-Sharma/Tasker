import SwiftUI
import UIKit

/// One recognized span in the composer's draft, in UTF-16 units of the draft.
///
/// Kinds mirror what the capture parser recognizes; the composer maps parser
/// pieces onto these so this file stays free of the parser's own types.
struct CaptureHighlight: Equatable, Hashable {
    enum Kind: Hashable {
        case date, time, duration, repeatPattern, project, tag, context, priority
    }

    let range: NSRange
    let kind: Kind
}

/// Pure range hygiene for highlights, so a stale or overlapping range from
/// the parser can never reach `NSTextStorage` (which traps on out-of-bounds
/// ranges) and so the ranges are stable while the person keeps typing.
enum CaptureHighlightRanges {
    /// Drops ranges that fall outside `text`, then drops any range that
    /// overlaps an earlier (by location) one. Order is by location.
    static func sanitized(_ highlights: [CaptureHighlight], in text: String) -> [CaptureHighlight] {
        let length = text.utf16.count
        var accepted: [CaptureHighlight] = []
        for highlight in highlights.sorted(by: { $0.range.location < $1.range.location }) {
            let range = highlight.range
            guard range.location >= 0, range.length > 0, NSMaxRange(range) <= length else { continue }
            if let last = accepted.last, NSMaxRange(last.range) > range.location { continue }
            accepted.append(highlight)
        }
        return accepted
    }
}

/// The colours a host hands the text view. Resolved from semantic tokens at
/// the call site so this file never names a literal colour.
struct HighlightingTextPalette {
    var text: UIColor
    var dateInk: UIColor
    var tokenInk: UIColor
    var tokenBackground: UIColor

    func attributes(for kind: CaptureHighlight.Kind) -> [NSAttributedString.Key: Any] {
        // Underlined as well as tinted: colour alone would not say it.
        let underline = NSUnderlineStyle.single.rawValue
        switch kind {
        case .date, .time, .duration, .repeatPattern:
            return [.foregroundColor: dateInk, .underlineStyle: underline]
        case .project, .tag, .context, .priority:
            return [.foregroundColor: tokenInk, .backgroundColor: tokenBackground, .underlineStyle: underline]
        }
    }
}

/// Colours the recognized words of the text field it sits behind.
///
/// The field stays SwiftUI’s own `TextField`, so focus, the keyboard bar,
/// VoiceOver and its identifier are untouched. An earlier version put a separate
/// `UITextView` in its place; accessibility then saw a text view where the field
/// had been, and SwiftUI focus had nothing to attach to. A growing `TextField`
/// is drawn by a `UITextView`, and this only adds attributes to that view’s
/// storage. If the view cannot be found, the text simply stays plain.
struct CaptureHighlightTint: UIViewRepresentable {
    /// The draft the ranges belong to; also what makes each edit repaint.
    let text: String
    let highlights: [CaptureHighlight]
    let palette: HighlightingTextPalette

    func makeUIView(context: Context) -> CaptureHighlightProbe { CaptureHighlightProbe() }

    func updateUIView(_ view: CaptureHighlightProbe, context: Context) {
        view.paint(highlights, in: text, palette: palette)
    }
}

enum CaptureHighlightPainter {
    /// Adds attributes only. The characters and the selection never change, so
    /// painting cannot fight the keyboard over the text.
    @MainActor
    static func paint(_ highlights: [CaptureHighlight], on view: UITextView, palette: HighlightingTextPalette) {
        let storage = view.textStorage
        let full = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.removeAttribute(.backgroundColor, range: full)
        storage.removeAttribute(.underlineStyle, range: full)
        storage.addAttribute(.foregroundColor, value: palette.text, range: full)
        for highlight in CaptureHighlightRanges.sanitized(highlights, in: storage.string) {
            storage.addAttributes(palette.attributes(for: highlight.kind), range: highlight.range)
        }
        storage.endEditing()
        // Whatever is typed next is plain again, even right after a token.
        var typing = view.typingAttributes
        typing[.foregroundColor] = palette.text
        typing[.backgroundColor] = nil
        typing[.underlineStyle] = nil
        view.typingAttributes = typing
    }
}

/// An invisible view behind the field that finds the text view drawing it.
final class CaptureHighlightProbe: UIView {
    private struct Request {
        let highlights: [CaptureHighlight]
        let text: String
        let palette: HighlightingTextPalette
    }

    private static let attempts = 4
    private var request: Request?
    private weak var field: UITextView?
    private var hasPainted = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) { nil }

    func paint(_ highlights: [CaptureHighlight], in text: String, palette: HighlightingTextPalette) {
        request = Request(highlights: highlights, text: text, palette: palette)
        paintSoon(attemptsLeft: Self.attempts)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { paintSoon(attemptsLeft: Self.attempts) }
    }

    /// After the current update, when the field holds the text the ranges
    /// belong to. A newer edit brings its own request.
    private func paintSoon(attemptsLeft: Int) {
        guard attemptsLeft > 0 else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.paintNow() == false else { return }
            self.paintSoon(attemptsLeft: attemptsLeft - 1)
        }
    }

    private func paintNow() -> Bool {
        guard let request, window != nil else { return true }
        guard request.highlights.isEmpty == false || hasPainted else { return true }
        guard let field = locatedField(), field.text == request.text else { return false }
        // An input method is still composing; its own marks must stay.
        guard field.markedTextRange == nil else { return true }
        CaptureHighlightPainter.paint(request.highlights, on: field, palette: request.palette)
        hasPainted = request.highlights.isEmpty == false
        return true
    }

    private func locatedField() -> UITextView? {
        if let field, field.window === window { return field }
        let area = convert(bounds, to: nil)
        var ancestor = superview
        while let view = ancestor {
            if let match = Self.textView(in: view, meeting: area) {
                field = match
                return match
            }
            ancestor = view.superview
        }
        return nil
    }

    private static func textView(in view: UIView, meeting area: CGRect) -> UITextView? {
        if let text = view as? UITextView {
            return text.convert(text.bounds, to: nil).intersects(area) ? text : nil
        }
        for child in view.subviews {
            if let match = textView(in: child, meeting: area) { return match }
        }
        return nil
    }
}

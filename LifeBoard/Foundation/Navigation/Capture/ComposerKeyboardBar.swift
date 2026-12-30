import SwiftUI

/// How tall the capture field stands. After a two-line paste it stayed one
/// line tall and showed the second, so the lines already in the draft are a
/// floor rather than something the field has to measure.
enum ComposerFieldLines {
    static let most = 4

    static func range(for draft: String) -> ClosedRange<Int> {
        // A Windows line break is a single Character in Swift. Counting
        // literal LF alone collapses CRLF, CR and Unicode separators.
        let lines = 1 + draft.reduce(0) { $1.isNewline ? $0 + 1 : $0 }
        return min(most, max(1, lines))...most
    }
}

/// The capture keyboard's keys and Done, each on its own clay chip.
///
/// `keyboardBar` leaves its keys on the system's clear glass. Eva's and the
/// editor's bars lie over paper; this one lies over the lake, and at night its
/// dark ink was drawn on dark water.
private struct ComposerKeyboardBar<Leading: View>: ViewModifier {
    let isFocused: Bool
    let endEditing: () -> Void
    let doneIdentifier: String
    let leading: Leading

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    // Only this field's keyboard; see `KeyboardBar`.
                    if isFocused {
                        leading
                        Spacer()
                        Button(action: endEditing) { ComposerKeyLabel("Done") }
                            .buttonStyle(.lifeBoardChip)
                            .accessibilityHint("Closes the keyboard")
                            .accessibilityIdentifier(doneIdentifier)
                    }
                }
                .sharedBackgroundVisibility(.hidden)
            }
            .accessibilityAction(.escape, endEditing)
    }
}

/// A key's words in card ink, whatever tint the toolbar hands down.
struct ComposerKeyLabel: View {
    private let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title)
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            // With the chip's padding, 44 pt even for "#".
            .frame(minWidth: 20)
    }
}

extension View {
    func composerKeyboardBar<Leading: View>(
        isFocused: FocusState<Bool>.Binding,
        doneIdentifier: String,
        @ViewBuilder leading: () -> Leading
    ) -> some View {
        modifier(ComposerKeyboardBar(
            isFocused: isFocused.wrappedValue,
            endEditing: { isFocused.wrappedValue = false },
            doneIdentifier: doneIdentifier,
            leading: leading()
        ))
    }
}

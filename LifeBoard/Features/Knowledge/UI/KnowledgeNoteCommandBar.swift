import LifeBoardDomain
import LifeBoardTokens
import LifeBoardUI
import PhotosUI
import SwiftUI

/// The note editor's bottom tools. Never wider than the space it is given: a
/// bar that insisted on its full width pushed the whole editor off both edges.
struct KnowledgeNoteCommandBar: View {
    /// Bold, italic and highlight need the rich editor.
    let hasTextStyles: Bool
    let isImportingPhoto: Bool
    @Binding var photoSelection: PhotosPickerItem?
    let symbol: (KnowledgeBlockKind) -> String
    let onInsert: (KnowledgeBlockKind) -> Void
    let onAttachFile: () -> Void
    let onLinkNote: () -> Void
    let onCommand: (KnowledgeEditorCommand) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            tools(showsTextStyles: hasTextStyles)
            // On a phone the text styles move into the format menu.
            tools(showsTextStyles: false)
            ScrollView(.horizontal) { tools(showsTextStyles: false) }
                .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: 680, minHeight: 54)
        .lifeBoardSystemGlass(.regular, in: Capsule(), interactive: true)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    private func tools(showsTextStyles: Bool) -> some View {
        HStack(spacing: 4) {
            Menu {
                ForEach(KnowledgeBlockKind.allCases, id: \.self) { kind in
                    Button(kind.displayTitle, systemImage: symbol(kind)) { onInsert(kind) }
                }
            } label: {
                Image(systemName: "plus").minimumHitTarget()
            }
            .accessibilityLabel("Insert")
            button("Checklist", symbol: "checklist") { onInsert(.checklist) }
            if isImportingPhoto {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("Importing photo")
            } else {
                PhotosPicker(selection: $photoSelection, matching: .images, preferredItemEncoding: .current) {
                    Image(systemName: "photo").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Choose a photo")
            }
            button("Photo or file", symbol: "paperclip", action: onAttachFile)
            button("Link note", symbol: "link", action: onLinkNote)
            Spacer(minLength: 0)
            if showsTextStyles {
                button("Bold", symbol: "bold") { onCommand(.bold) }
                button("Italic", symbol: "italic") { onCommand(.italic) }
                button("Highlight", symbol: "highlighter") { onCommand(.highlight) }
            }
            formatMenu(includesTextStyles: hasTextStyles && showsTextStyles == false)
        }
    }

    private func formatMenu(includesTextStyles: Bool) -> some View {
        Menu {
            if includesTextStyles {
                Button("Bold", systemImage: "bold") { onCommand(.bold) }
                Button("Italic", systemImage: "italic") { onCommand(.italic) }
                Button("Highlight", systemImage: "highlighter") { onCommand(.highlight) }
                Divider()
            }
            Button("Paragraph", systemImage: "text.alignleft") { onCommand(.block(.paragraph)) }
            Button("Heading", systemImage: "textformat.size") { onCommand(.block(.heading2)) }
            Button("Quote", systemImage: "quote.opening") { onCommand(.block(.quote)) }
            Button("Code", systemImage: "chevron.left.forwardslash.chevron.right") { onCommand(.block(.code)) }
            Button("Indent", systemImage: "increase.indent") { onCommand(.indent(1)) }
            Button("Outdent", systemImage: "decrease.indent") { onCommand(.indent(-1)) }
            Divider()
            Button("Underline", systemImage: "underline") { onCommand(.underline) }
            Button("Strike", systemImage: "strikethrough") { onCommand(.strikethrough) }
            Button("Inline code", systemImage: "chevron.left.forwardslash.chevron.right") { onCommand(.inlineCode) }
        } label: {
            Image(systemName: "textformat").minimumHitTarget()
        }
        .accessibilityLabel("Formatting and blocks")
    }

    private func button(_ label: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).minimumHitTarget()
        }
        .accessibilityLabel(label)
    }
}

/// A title that wraps must be a multi-line field, where Return would add a
/// line. A title is one paragraph, so Return moves on to the note instead.
struct KnowledgeTitleReturn: ViewModifier {
    @Binding var title: String
    let onReturn: () -> Void

    func body(content: Content) -> some View {
        content.onChange(of: title) { _, value in
            guard value.contains(where: \.isNewline) else { return }
            title = Self.singleParagraph(value)
            onReturn()
        }
    }

    static func singleParagraph(_ value: String) -> String {
        value.split(whereSeparator: \.isNewline).joined(separator: " ")
    }
}

import SwiftUI

struct FlowPromptChipsView: View {
    let prompts: [EvaStarterPrompt]
    let hasDraft: Bool
    @Environment(\.dynamicTypeSize) private var textSize
    let onSelectPrompt: (EvaStarterPrompt) -> Void

    var body: some View {
        LazyVGrid(
            columns: [GridItem(textSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 146), spacing: Theme.Spacing.xs, alignment: .leading)],
            alignment: .leading,
            spacing: Theme.Spacing.xs
        ) {
            ForEach(prompts) { prompt in
                Button {
                    onSelectPrompt(prompt)
                } label: {
                    HStack(spacing: Theme.Spacing.xs) {
                        Image(systemName: promptIcon(for: prompt))
                            .lifeboardFont(.eyebrow)
                            .frame(width: 20, height: 20)
                        Text(prompt.title)
                            .font(ClayTypography.chip)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(ClayColorTokens.violetDeep)
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, Theme.Spacing.xs)
                    .frame(minHeight: 44)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                            .fill(Color(SemanticColorTokens.inkPrimary).opacity(0.07))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(prompt.submissionText))
                .accessibilityHint(hasDraft ? Text("Asks before replacing your draft.") : Text("Sends this prompt to Eva."))
                .accessibilityIdentifier("eva.guide.prompt.\(prompt.id)")
                .lifeboardPressFeedback()
            }
        }
    }

    func promptIcon(for prompt: EvaStarterPrompt) -> String {
        prompt.style == .slashCommand ? "command" : "arrow.up.message"
    }
}

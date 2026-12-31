import SwiftUI

/// Eva before the first message: one line of fact about today and up to three
/// openers made from the person's own records. Everything else lives in the
/// header's menu. With nothing true to say, it shows nothing.
struct ChatEmptyStateView: View {
    let identity: AssistantIdentitySnapshot
    let presentationMode: ChatPresentationMode
    /// Openers staged by onboarding; they fill the places today leaves free.
    let starterPrompts: [EvaStarterPrompt]
    let onSelectStarterPrompt: (EvaStarterPrompt) -> Void
    let canChooseStarter: Bool
    let hasDraft: Bool

    @State private var facts = EvaEmptyStateFacts.empty
    @State private var factsRevision = 0

    private var isActivationPresentation: Bool {
        if case .activation = presentationMode { return true }
        return false
    }

    var body: some View {
        if isActivationPresentation {
            activationEmptyState
        } else {
            factsEmptyState
        }
    }

    private var factsEmptyState: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            if let line = facts.line {
                Text(line)
                    .lifeboardFont(.headline)
                    .foregroundStyle(EvaChatSunriseGlass.navy)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("chat.emptyState.facts")
            }
            VStack(spacing: Theme.Spacing.sm) {
                ForEach(facts.openers(filledWith: starterPrompts)) { starterChip($0) }
            }
        }
        .frame(maxWidth: 680, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.lg)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.emptyState.container")
        .task(id: factsRevision) { facts = await EvaEmptyStateFactsLoader.load() }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("HomeTaskMutationEvent"))) { _ in
            factsRevision += 1
        }
    }

    private func starterChip(_ chip: EvaHomePromptChip) -> some View {
        Button {
            onSelectStarterPrompt(chip.prompt)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.md) {
                Image(systemName: chip.icon)
                    .lifeboardFont(.callout)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(EvaChatSunriseGlass.primary)
                    .accessibilityHidden(true)
                Text(chip.prompt.title)
                    .lifeboardFont(.callout)
                    .foregroundStyle(EvaChatSunriseGlass.navy)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Theme.Spacing.md)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            // Stationary paper keeps the words readable over the moving lake.
            .background(Color.lifeboard(.surfacePrimary), in: .rect(cornerRadius: Radius.row))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                    .strokeBorder(EvaChatSunriseGlass.glassBorder, lineWidth: 1)
            }
            .contentShape(.rect(cornerRadius: Radius.row))
        }
        .disabled(!canChooseStarter)
        .buttonStyle(.plain)
        .accessibilityIdentifier("chat.starter.\(chip.id)")
        .accessibilityHint(hasDraft ? Text("Asks before replacing your draft") : Text("Sends this message"))
        .lifeboardPressFeedback()
    }

    /// The activation lockup.
    ///
    /// It scrolls rather than sitting between two `Spacer`s. The composer's
    /// bottom inset plus the keyboard can leave less height than this content
    /// needs, and a squeezed `VStack` compressed the lockup into the composer's
    /// top edge and re-centred itself on every keyboard frame. Scrolling also
    /// gives a threadless chat somewhere to attach interactive keyboard
    /// dismissal, which previously only existed on the transcript.
    ///
    /// The surrounding card is gone deliberately: `surfacePrimary` at `.e1` on
    /// Eva's cream canvas has almost no edge, so it read as a wide empty slab
    /// with the daypart celestial leaking around it rather than as a card.
    private var activationEmptyState: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    // The Lottie seat that was here renders a 16:9 animation
                    // inside a circle, so at this size the artwork collapsed to
                    // a sliver and the seat read as an empty disc.
                    EvaMascotView(placement: .chatEmptyHeader, size: .card)

                    VStack(spacing: Theme.Spacing.xs) {
                        Text("\(identity.askAction) anything")
                            .font(.lifeboard(.title2))
                            .foregroundStyle(Color.lifeboard(.textPrimary))
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("chat.emptyState.title")
                    }
                }
                .padding(.horizontal, Theme.Spacing.xl)
                .padding(.vertical, Theme.Spacing.lg)
                .frame(maxWidth: .infinity)
                .frame(minHeight: proxy.size.height, alignment: .center)
                .enhancedStaggeredAppearance(index: 0)
            }
            .scrollBounceBehavior(.basedOnSize)
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.emptyState.container")
    }
}

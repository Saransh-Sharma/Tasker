import SwiftUI

struct ChatEmptyStateView: View {
    let identity: AssistantIdentitySnapshot
    let presentationMode: ChatPresentationMode
    let starterPrompts: [EvaStarterPrompt]
    let commandSuggestions: [SlashCommandDescriptor]
    let onSelectStarterPrompt: (EvaStarterPrompt) -> Void
    let onSelectSuggestion: (SlashCommandDescriptor) -> Void
    let canChooseStarter: Bool
    let hasDraft: Bool
    let onOpenEvaGuide: () -> Void
    var onReviewContext: (() -> Void)? = nil

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lifeBoardMotionContext) private var motionContext

    var isActivationPresentation: Bool {
        if case .activation = presentationMode {
            return true
        }
        return false
    }

    var dayOverviewStarterPrompt: EvaStarterPrompt {
        EvaStarterPrompt.dayOverviewPrompt
    }

    var body: some View {
        if V2FeatureFlags.evaStructuredComposer && isActivationPresentation == false {
            structuredPlanEmptyState
        } else if isActivationPresentation {
            activationEmptyState
        } else {
            legacyEmptyState
        }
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
    var activationEmptyState: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    // The same mascot the structured empty state uses. The
                    // Lottie seat that was here renders a 16:9 animation inside
                    // a circle, so at this size the artwork collapsed to a
                    // sliver and the seat read as an empty disc.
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

    var legacyEmptyState: some View {
        VStack(spacing: Theme.Spacing.lg) {
            Spacer()

            ZStack {
                Circle()
                    .fill(EvaChatSunriseGlass.assistantSurface)
                    .frame(width: 80, height: 80)
                    .overlay(
                        Circle()
                            .stroke(EvaChatSunriseGlass.assistantBorder.opacity(0.78), lineWidth: 1)
                    )
                Image(systemName: "bubble.left.and.text.bubble.right")
                    .lifeboardFont(.heroDisplay)
                    .foregroundStyle(EvaChatSunriseGlass.primary)
                    .symbolEffect(
                        .wiggle.byLayer,
                        options: .repeat(.periodic(delay: 3.0)),
                        // Idle motion: withdrawn under Calm and energy pressure too.
                        isActive: !reduceMotion
                            && motionContext.allowsSpatialMotion
                            && motionContext.comfortProfile != .calm
                    )
            }
            VStack(spacing: Theme.Spacing.xs) {
                Text("\(identity.askAction) anything")
                    .font(.lifeboard(.title2))
                    .foregroundStyle(EvaChatSunriseGlass.navy)
                    .accessibilityIdentifier("chat.emptyState.title")
                Text("Type / for commands")
                    .font(.lifeboard(.callout))
                    .foregroundStyle(EvaChatSunriseGlass.navyMuted)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.vertical, Theme.Spacing.lg)
            .lifeBoardWidgetGlass(cornerRadius: Theme.CornerRadius.xl)
            .enhancedStaggeredAppearance(index: 0)

            promptCarousel
                .enhancedStaggeredAppearance(index: 2)

            Spacer()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.emptyState.container")
    }

    var structuredPlanEmptyState: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    HStack(alignment: .center, spacing: Theme.Spacing.sm) {
                        EvaMascotView(placement: .chatEmptyHeader, size: .avatar)
                        Text("Hi there")
                            .lifeboardFont(.screenTitle)
                            .foregroundStyle(EvaChatSunriseGlass.primary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(alignment: .trailing) {
                        HomeCardScene(style: .init(kind: .evaConversation, preset: .wide),
                                      assetName: FeatureHeaderScene.eva.assetName)
                            .frame(height: 62)
                            .offset(y: -5)
                            .opacity(typeSize.isAccessibilitySize ? 0.14 : 1)
                            .allowsHitTesting(false)
                    }

                    Text("What do you need to plan?")
                        .lifeboardFont(.title1)
                        .foregroundStyle(EvaChatSunriseGlass.navy)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)

                    // What the assistant can see and change, said once, with
                    // the place to change it.
                    Text("\(identity.displayName) sees your tasks, habits, and calendar. You approve every change.")
                        .lifeboardFont(.callout)
                        .foregroundStyle(EvaChatSunriseGlass.navyMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("chat.emptyState.scope")

                    if typeSize.isAccessibilitySize {
                        Text("Type / for commands")
                            .lifeboardFont(.callout)
                            .foregroundStyle(EvaChatSunriseGlass.navy)
                    }

                    let actions = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.sm))
                        : AnyLayout(HStackLayout(spacing: Theme.Spacing.sm))
                    actions {
                        guideButton
                        if let onReviewContext {
                            Button("What \(identity.displayName) sees", action: onReviewContext)
                                .lifeboardFont(.caption1)
                                .foregroundStyle(EvaChatSunriseGlass.primary)
                                .frame(minHeight: 44)
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("chat.emptyState.reviewContext")
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.top, Theme.Spacing.xl)

            Spacer(minLength: Theme.Spacing.xl)

            // A horizontal scroller inside the AX welcome can inherit the
            // shortest chip height and clip the other example prompts.
            if typeSize.isAccessibilitySize {
                VStack(spacing: Theme.Spacing.md) {
                    ForEach(promptChips) { chip in structuredExampleChip(chip) }
                }
                .padding(.horizontal, Theme.Spacing.xl)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.md) {
                        ForEach(promptChips) { chip in
                            structuredExampleChip(chip)
                                .containerRelativeFrame(.horizontal) { width, _ in
                                    min(320, width * 0.82)
                                }
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.bottom, Theme.Spacing.sm)
                }
                .contentMargins(.horizontal, Theme.Spacing.xl, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.emptyState.container")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Openers handed over by onboarding lead, when there are any.
    ///
    /// `starterPrompts` is empty in normal presentation *unless* onboarding
    /// staged a set composed from the person's own Life Map answers. Those are
    /// far better first questions than the curated defaults — they name the
    /// user's areas, capacity, and calendar — so they go first, and the curated
    /// chips follow as alternatives rather than being replaced.
    var promptChips: [EvaHomePromptChip] {
        let curated = EvaChiefOfStaffGuideContent.homePromptChips(for: identity)
        guard starterPrompts.isEmpty == false else { return curated }
        let staged = starterPrompts.map {
            EvaHomePromptChip(id: $0.id, icon: $0.isRecommended ? "sparkles" : "arrow.turn.down.right", prompt: $0)
        }
        let stagedIDs = Set(staged.map(\.id))
        return staged + curated.filter { stagedIDs.contains($0.id) == false }
    }

    var guideButton: some View {
        Button(action: onOpenEvaGuide) {
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: "sparkles")
                    .lifeboardFont(.meta)
                Text("Guide")
                    .font(.lifeboard(.caption1))
                    .fontWeight(.semibold)
            }
            .foregroundStyle(EvaChatSunriseGlass.primary)
            .padding(.horizontal, Theme.Spacing.md)
            .frame(minHeight: 44)
            .lifeBoardWidgetGlass(.resting, cornerRadius: Radius.pill)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(identity.displayName) help")
        .accessibilityHint("Opens the guide")
        .accessibilityIdentifier("eva.structured.help")
        .lifeboardPressFeedback()
    }

    func structuredExampleChip(_ chip: EvaHomePromptChip) -> some View {
        Button {
            onSelectStarterPrompt(chip.prompt)
        } label: {
            HStack(alignment: .center, spacing: Theme.Spacing.md) {
                Image(systemName: chip.icon)
                    .lifeboardFont(.callout)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(EvaChatSunriseGlass.primary)
                    .frame(width: 36, height: 36)
                    .background(EvaChatSunriseGlass.assistantSurface, in: Circle())
                    .overlay { Circle().strokeBorder(EvaChatSunriseGlass.assistantBorder, lineWidth: 1) }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(chip.prompt.title)
                        .lifeboardFont(.callout)
                        .fontWeight(.semibold)
                        .foregroundStyle(EvaChatSunriseGlass.navy)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                    if chip.prompt.submissionText != chip.prompt.title {
                        Text(chip.prompt.submissionText)
                            .lifeboardFont(.caption1)
                            .foregroundStyle(EvaChatSunriseGlass.navyMuted)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(Theme.Spacing.md)
            .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
            // Stationary paper keeps previews readable over the moving lake.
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
        .accessibilityLabel(Text(chip.prompt.submissionText))
        .accessibilityHint(hasDraft ? Text("Asks before replacing your draft") : Text("Sends this message"))
        .lifeboardPressFeedback()
    }

    /// Only the legacy (pre-structured-composer) empty state renders this.
    /// During activation the starters live on the composer's own rail instead,
    /// so they ride the keyboard with the field they fill in.
    @ViewBuilder
    var promptCarousel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.sm) {
                ForEach(commandSuggestions, id: \.id) { descriptor in
                    commandSuggestionChip(for: descriptor)
                }
            }
            .padding(.horizontal, Theme.Spacing.xl)
        }
    }

    func commandSuggestionChip(for descriptor: SlashCommandDescriptor) -> some View {
        Button {
            onSelectSuggestion(descriptor)
        } label: {
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: descriptor.id.icon)
                    .font(.lifeboard(.caption1))
                Text(descriptor.command)
                    .font(.lifeboard(.callout))
            }
            .foregroundStyle(EvaChatSunriseGlass.primary)
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.sm)
            .lifeBoardWidgetGlass(.resting, cornerRadius: Radius.pill)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(EvaChatSunriseGlass.assistantBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Run command \(descriptor.command)")
        .accessibilityIdentifier("chat.command_suggestion.\(descriptor.id.rawValue)")
        .lifeboardPressFeedback()
    }
}

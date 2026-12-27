import SwiftUI

struct EvaActivationIntroView: View {
    @Environment(\.lifeboardTokens) private var tokens
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lifeboardLayoutClass) private var layoutClass

    let onContinue: () -> Void
    let onDismiss: () -> Void

    @StateObject private var assistantIdentity = AssistantIdentityModel()

    private let trustChips = [String(localized: "Private by design"), String(localized: "Works offline too")]

    private var spacing: SemanticSpacingTokens {
        tokens.spacing
    }

    private var heroHeight: CGFloat {
        layoutClass.isPad ? 420 : 356
    }

    private var stageHorizontalPaddingOverride: CGFloat? {
        layoutClass.isPad ? nil : 0
    }

    var body: some View {
        EvaActivationStageView(
            showsAmbientBackground: true,
            contentHorizontalPaddingOverride: stageHorizontalPaddingOverride,
            contentTopPaddingOverride: 0,
            footer: {
                EvaFooterButtons(
                    primaryTitle: String(localized: "Turn on \(assistantIdentity.snapshot.displayName)"),
                    secondaryTitle: String(localized: "Not now"),
                    isPrimaryDisabled: false,
                    onPrimary: onContinue,
                    onSecondary: onDismiss
                )
            }
        ) {
            VStack(alignment: .leading, spacing: spacing.sectionGap) {
                mediaPanel
                copySection
            }
        }
        .accessibilityIdentifier("eva.activation.intro")
        .observeScenicPanel("evaIntro")
    }

    private var mediaPanel: some View {
        ZStack {
            RoundedRectangle(cornerRadius: layoutClass.isPad ? Theme.CornerRadius.modal : 0, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.lifeboard(.surfacePrimary).opacity(0.24),
                            Color.lifeboard(.accentWash).opacity(0.62),
                            Color.lifeboard(.surfacePrimary)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // Eva's panoramic scene. It used to sit behind the Eva root header,
            // where the live atmosphere left almost nothing of it visible; here
            // it paints the activation hero, over the gradient and under the
            // mascot.
            Color.clear
                .featureHeaderArtwork(
                    .eva,
                    cornerRadius: layoutClass.isPad ? Theme.CornerRadius.modal : 0
                )
                .accessibilityHidden(true)

            EvaMascotView(
                placement: .chatHelp,
                size: .custom(layoutClass.isPad ? 240 : 204),
                decorative: false,
                accessibilityLabel: assistantIdentity.snapshot.displayName,
                mascotID: assistantIdentity.snapshot.mascotID
            )

            if reduceMotion == false {
                EvaLoopingLottieContainer(size: 76)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(Theme.Spacing.md)
            }
        }
        .accessibilityIdentifier("eva.activation.intro.hero")
        .frame(maxWidth: .infinity)
        .frame(height: heroHeight)
        .overlay(
            RoundedRectangle(cornerRadius: layoutClass.isPad ? Theme.CornerRadius.modal : 0, style: .continuous)
                .stroke(Color.lifeboard(.strokeHairline), lineWidth: layoutClass.isPad ? 1 : 0)
        )
        .enhancedStaggeredAppearance(index: 0)
    }

    private var copySection: some View {
        copyPanel(alignment: .leading)
            .frame(maxWidth: layoutClass.isPad ? 720 : .infinity, alignment: .leading)
            .padding(.horizontal, layoutClass.isPad ? 0 : spacing.screenHorizontal)
    }

    private func copyPanel(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: spacing.s16) {
            EvaContentHeader(
                title: String(
                    format: String(localized: "Meet %@"),
                    locale: Locale.current,
                    assistantIdentity.snapshot.displayName
                ),
                bodyText: String(localized: "Plans your day with you. Runs in the cloud or on \(DeviceNoun.this)."),
                eyebrow: assistantIdentity.snapshot.displayName
            )
            .enhancedStaggeredAppearance(index: 1)

            EvaFlowLayout(spacing: spacing.s8, rowSpacing: spacing.s8) {
                ForEach(Array(trustChips.enumerated()), id: \.offset) { _, chip in
                    EvaInfoPill(title: chip)
                }
            }
            .enhancedStaggeredAppearance(index: 2)

            Text("No sign-up needed, and you choose what Eva can use.")
                .font(.lifeboard(.caption1))
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .frame(maxWidth: .infinity, alignment: .leading)
                .enhancedStaggeredAppearance(index: 3)
        }
        .animation(reduceMotion ? nil : LifeBoardAnimation.heroReveal, value: layoutClass)
    }
}

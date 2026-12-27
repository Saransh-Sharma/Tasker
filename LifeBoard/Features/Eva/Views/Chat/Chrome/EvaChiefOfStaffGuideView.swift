import SwiftUI

struct EvaChiefOfStaffGuideView: View {
    let hasDraft: Bool
    let canChoose: Bool
    let onSelectPrompt: (EvaStarterPrompt) -> Void

    @Environment(\.dismiss) var dismiss
    @Environment(\.dynamicTypeSize) var textSize
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @StateObject private var assistantIdentity = AssistantIdentityModel()

    var sections: [EvaChiefOfStaffGuideSection] {
        EvaChiefOfStaffGuideContent.sections(for: assistantIdentity.snapshot)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                guideBackground

                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                        hero

                        ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                            sectionCard(section)
                                .enhancedStaggeredAppearance(index: index + 1)
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.vertical, Theme.Spacing.lg)
                }
            }
            .navigationTitle("\(assistantIdentity.snapshot.displayName) guide")
            #if os(iOS) || os(visionOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") {
                        dismiss()
                    }
                    .accessibilityIdentifier("eva.guide.close")
                }
            }
        }
        .accessibilityIdentifier("eva.guide.sheet")
    }

    var guideBackground: some View {
        ZStack {
            EvaChatSunriseBackground()

            LinearGradient(
                colors: [
                    ClayColorTokens.role(.assistant).softSurface.opacity(reduceTransparency ? 0.62 : 0.36),
                    ClayColorTokens.canvas.opacity(0.08),
                    ClayColorTokens.coolCanvas.opacity(0.34)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        }
        .accessibilityHidden(true)
    }

    var hero: some View {
        ClaySurfaceCard(
            cornerRadius: RadiusTokens.largeCard,
            borderColor: ClayColorTokens.role(.assistant).border.opacity(0.82),
            fill: Color(SemanticColorTokens.foundationSurfaceSolid),
            shadow: ShadowToken(color: ClayColorTokens.elevationShadow, radius: 24, x: 0, y: 12),
            usesMaterialBackground: false
        ) {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                HStack(alignment: .top, spacing: Theme.Spacing.md) {
                    if !textSize.isAccessibilitySize { mascotWell.accessibilityHidden(true) }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("What \(assistantIdentity.snapshot.displayName) can do")
                            .font(ClayTypography.sectionTitle)
                            .foregroundStyle(ClayColorTokens.navy)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("You approve every change.")
                            .font(ClayTypography.bodyStrong)
                            .foregroundStyle(ClayColorTokens.navyMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(Theme.Spacing.lg)
        }
        .overlay(alignment: .topTrailing) {
            Image(systemName: "sparkles")
                .lifeboardFont(.title2)
                .foregroundStyle(Color.lifeboard(.link, on: .card))
                .padding(Theme.Spacing.lg)
                .accessibilityHidden(true)
        }
        .enhancedStaggeredAppearance(index: 0)
    }

    var mascotWell: some View {
        ZStack {
            Circle()
                .fill(ClayColorTokens.role(.assistant).softSurface.opacity(0.86))
                .overlay {
                    Circle()
                        .stroke(ClayColorTokens.role(.assistant).border.opacity(0.84), lineWidth: 1)
                }

            Circle()
                .fill(ClayColorTokens.glassStrong.opacity(0.56))
                .frame(width: 42, height: 42)

            EvaMascotView(placement: .chiefOfStaffGuide, size: .custom(36))
                .frame(width: 40, height: 40)
        }
        .frame(width: 52, height: 52)
        .lifeboardElevation(.e2, cornerRadius: Radius.pill)
        .accessibilityHidden(true)
    }

    func sectionCard(_ section: EvaChiefOfStaffGuideSection) -> some View {
        let assistantStyle = ClayColorTokens.role(.assistant)

        return ClaySurfaceCard(
            cornerRadius: RadiusTokens.card,
            borderColor: assistantStyle.border.opacity(0.76),
            fill: Color(SemanticColorTokens.foundationSurfaceSolid),
            shadow: ShadowToken(color: ClayColorTokens.elevationShadow, radius: 18, x: 0, y: 8),
            usesMaterialBackground: false
        ) {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                HStack(alignment: .top, spacing: Theme.Spacing.md) {
                    if !textSize.isAccessibilitySize { sectionIconWell(section.icon, style: assistantStyle).accessibilityHidden(true) }

                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text(section.title)
                            .font(ClayTypography.cardTitle)
                            .foregroundStyle(ClayColorTokens.navy)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(section.body)
                            .font(ClayTypography.body)
                            .foregroundStyle(ClayColorTokens.navyMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                FlowPromptChipsView(
                    prompts: section.prompts,
                    hasDraft: hasDraft,
                    onSelectPrompt: { prompt in
                        guard canChoose else { return }
                        onSelectPrompt(prompt)
                        dismiss()
                    }
                )
                .disabled(!canChoose)
            }
            .padding(Theme.Spacing.md)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("eva.guide.section.\(section.id)")
    }

    func sectionIconWell(_ icon: String, style: RoleStyle) -> some View {
        Image(systemName: icon)
            .lifeboardFont(.title2)
            .foregroundStyle(style.deep) // `base` glyphs sat at 1.4–2.7:1 on `softSurface`
            .frame(width: 44, height: 44)
            .background(style.softSurface.opacity(0.92), in: RoundedRectangle(cornerRadius: RadiusTokens.iconWell, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: RadiusTokens.iconWell, style: .continuous)
                    .stroke(style.border.opacity(0.86), lineWidth: 1)
            }
            .accessibilityHidden(true)
    }

}

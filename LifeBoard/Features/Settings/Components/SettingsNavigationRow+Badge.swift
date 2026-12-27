import SwiftUI

extension SettingsNavigationRow {
    func badgeForeground(for tone: SettingsTone) -> Color {
        switch tone {
        case .accent:
            return Color.lifeboard(.accentPrimary)
        case .neutral:
            return Color.lifeboard(.textSecondary)
        case .success:
            return Color.lifeboard(.statusSuccess)
        case .warning:
            return Color.lifeboard(.statusWarning)
        case .danger:
            return Color.lifeboard(.statusDanger)
        }
    }

    func badgeBackground(for tone: SettingsTone) -> Color {
        switch tone {
        case .accent:
            return Color.lifeboard(.accentWash)
        case .neutral:
            return Color.lifeboard(.surfaceSecondary)
        case .success:
            return Color.lifeboard(.statusSuccess).opacity(0.14)
        case .warning:
            return Color.lifeboard(.statusWarning).opacity(0.14)
        case .danger:
            return Color.lifeboard(.statusDanger).opacity(0.14)
        }
    }
}

struct SettingsHeroCard: View {
    let eyebrow: String
    let title: String
    let subtitle: String
    let statusItems: [SettingsStatusDescriptor]
    var accessibilityIdentifier: String? = nil

    @Environment(\.lifeboardLayoutClass) private var layoutClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.lifeboardTokens) private var tokens

    private var spacing: SemanticSpacingTokens {
        tokens.spacing
    }

    private var cornerRadius: CGFloat {
        SettingsMetrics.cardCornerRadius
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing.s16) {
            VStack(alignment: .leading, spacing: spacing.s8) {
                Text(eyebrow)
                    .lifeboardFont(.eyebrow)
                    .foregroundStyle(heroInk)

                Text(title)
                    .lifeboardFont(.screenTitle)
                    .foregroundStyle(heroInk)
                    .lineLimit(2)

                if subtitle.isEmpty == false {
                    Text(subtitle)
                        .lifeboardFont(.callout)
                        .foregroundStyle(heroInk)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : (layoutClass.isPad ? 2 : 3))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if statusItems.isEmpty == false {
                ViewThatFits(in: .horizontal) {
                    if !dynamicTypeSize.isAccessibilitySize {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(statusItems.prefix(3)) { item in
                                SettingsStatusChip(descriptor: item)
                                    .fixedSize(horizontal: true, vertical: true)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(statusItems.prefix(3)) { item in
                            SettingsStatusChip(descriptor: item, expands: true)
                        }
                    }
                }
            }
        }
        .padding(.top, 24)
        .padding(.horizontal, SettingsMetrics.screenHorizontal)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, minHeight: 208, alignment: .topLeading)
        .background(heroBackground)
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(heroInk.opacity(0.18), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .lifeboardElevation(.e2, cornerRadius: cornerRadius, includesBorder: false)
        .applyOptionalAccessibilityIdentifier(accessibilityIdentifier)
    }

    @ViewBuilder
    private var heroBackground: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(SemanticColorTokens.foundationSettingsHeroStart),
                    Color(SemanticColorTokens.foundationSettingsHeroMiddle),
                    Color(SemanticColorTokens.foundationSettingsHeroEnd)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Color(SemanticColorTokens.foundationOnSettingsHero).opacity(0.025)
        }
    }

    private var heroInk: Color {
        Color(SemanticColorTokens.foundationOnSettingsHero)
    }

}

struct SettingsStatusChip: View {
    let descriptor: SettingsStatusDescriptor
    var expands = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var caption: some View {
        Text(descriptor.title).lifeboardFont(.caption2).foregroundStyle(heroInk)
    }

    private var value: some View {
        Text(descriptor.value).lifeboardFont(.bodyStrong).foregroundStyle(heroInk)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            // At accessibility sizes the symbol would expand into the value.
            // Its adjacent caption already conveys the same information.
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: descriptor.systemImage)
                    .font(.lifeboard(.caption2))
                    .foregroundStyle(iconColor)
                    .frame(minWidth: 14)
                    .accessibilityHidden(true)
            }

            ViewThatFits(in: .horizontal) {
                if expands && !dynamicTypeSize.isAccessibilitySize {
                    HStack(spacing: 8) {
                        caption.fixedSize()
                        Spacer(minLength: 0)
                        value.fixedSize()
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    caption
                    value
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: expands ? .infinity : nil, minHeight: SettingsMetrics.chipMinHeight, alignment: .leading)
        .accessibilityElement(children: .combine)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.lifeboard(.surfacePrimary).opacity(0.34))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(heroInk.opacity(0.16), lineWidth: 1)
        )
    }

    private var iconColor: Color {
        heroInk
    }

    private var heroInk: Color {
        Color(SemanticColorTokens.foundationOnSettingsHero)
    }
}

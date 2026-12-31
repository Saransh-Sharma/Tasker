import SwiftUI

/// Feather the light outside the actual bounds of the words. The center
/// stays constant as bright clouds, the moon and lake glints pass behind it.
/// Nothing in this layer participates in layout, hit testing or speech.
struct ScenicReadingLight: View {
    let inverse: Bool
    var wide = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque

    private var field: Color {
        if inverse { return ScenicPalette.night.zenith }
        return Color.lifeboard(.bgCanvas)
    }

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.height > 2, !(wide && (scheme == .dark || inverse)) {
                let reach: CGFloat = wide ? 28 : 12
                let core = field.opacity(opaque || contrast == .increased ? 1 : 0.76)
                let horizontal = reach / (proxy.size.width + 2 * reach)
                let vertical = reach / (proxy.size.height + 2 * reach)
                feather(core, edge: horizontal, from: .leading, to: .trailing)
                    .mask { feather(field, edge: vertical, from: .top, to: .bottom) }
                    .padding(-reach)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func feather(_ color: Color, edge: CGFloat, from: UnitPoint, to: UnitPoint) -> LinearGradient {
        LinearGradient(stops: [
            .init(color: color.opacity(0), location: 0),
            .init(color: color, location: edge),
            .init(color: color, location: 1 - edge),
            .init(color: color.opacity(0), location: 1)
        ], startPoint: from, endPoint: to)
    }
}

/// A fixed, appearance-aware ground immediately beneath native status and
/// navigation items. A pushed route can show a different bar and title at
/// the same time as the root behind it during an interactive back gesture.
struct ScenicNavigationWash: View {
    let pushed: Bool
    let night: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { geometry in
            let depth = geometry.safeAreaInsets.top
            // Native status symbols follow the device appearance even when
            // the chosen sky does not. Tint the sky at their altitude, then
            // let its own color return before the reading area.
            let inverted = night != (scheme == .dark)
            if depth > 0 && (pushed || inverted) {
                let solid = opaque || contrast == .increased
                let mist = night ? ScenicPalette.midday.horizon : ScenicPalette.night.zenith
                let color = pushed ? Color.lifeboard(.bgCanvas) : mist
                let strength: Double = solid ? 1 : (pushed ? 0.92 : 0.78)
                // Clear the bottom of the status area before the first line
                // of the title. A solid wash must not turn that line pale.
                let shelf = pushed ? depth : depth * 0.72
                let reach = depth + (pushed ? 32 : 8)
                LinearGradient(stops: [
                    .init(color: color.opacity(strength), location: 0),
                    .init(color: color.opacity(strength), location: shelf / reach),
                    .init(color: color.opacity(strength * 0.78), location: (shelf * 0.7 + reach * 0.3) / reach),
                    .init(color: color.opacity(strength * 0.20), location: (shelf * 0.3 + reach * 0.7) / reach),
                    .init(color: color.opacity(0), location: 1)
                ], startPoint: .top, endPoint: .bottom)
                .frame(height: reach)
                .offset(y: -depth)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// A control owns its ground separately from the title and other controls.
/// This preserves the original hit rectangle when the system turns glass off.
struct ScenicHeaderControl: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let solid = opaque || contrast == .increased
        content
            .buttonStyle(.plain)
            .fontWeight(.semibold)
            .foregroundStyle(Color.lifeboard(.textPrimary))
            .tint(Color.lifeboard(.textPrimary))
            .background(Color.lifeboard(.surfacePrimary).opacity(solid ? 1 : 0.86), in: Circle())
            .lifeBoardSystemGlass(.regular, in: Circle(), interactive: true)
            .overlay {
                if contrast == .increased {
                    Circle().strokeBorder(Color.lifeboard(.textSecondary), lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
            }
    }
}

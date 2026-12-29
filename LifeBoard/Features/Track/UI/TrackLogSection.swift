import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// Four equal tiles that log or open a log. Never scrolls sideways.
struct TrackLogSection: View {
    let store: TrackFoundationStore
    @Binding var showsMood: Bool
    @Binding var editingMood: MoodEnergyCheckInValue?
    @Binding var showsSleep: Bool
    @Binding var editingSleep: SleepContextRecord?
    let onOpenSleep: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Log")
            LazyVGrid(columns: columns, spacing: 8) {
                waterTile
                moodTile
                sleepTile
                trackersTile
            }
        }
    }

    private var columns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: 8, alignment: .top),
            count: Self.columnCount(for: dynamicTypeSize)
        )
    }

    /// Four across, two by two once a name no longer fits a quarter, and one
    /// at the two largest sizes, where "Trackers" would break mid-word.
    nonisolated static func columnCount(for size: DynamicTypeSize) -> Int {
        if size >= .accessibility4 { return 1 }
        return size >= .xxLarge ? 2 : 4
    }

    private var waterTile: some View {
        // The write plays its own haptic, so the tap does not add a second.
        TrackLogButton(identifier: "track.quick.water", playsSelectionHaptic: false) {
            Task {
                await store.repeatLastWater()
                await trackOfferHealthConnect()
            }
        } label: {
            TrackLogTile(
                title: String(localized: "Water"),
                detail: "+\(WaterAmounts.text(store.water.buttonAmounts.first ?? 250, store.water.unit))",
                symbol: "drop.fill"
            )
        }
    }

    private var moodTile: some View {
        TrackLogButton(identifier: "track.quick.mood") {
            editingMood = nil
            showsMood = true
        } label: {
            TrackLogTile(title: String(localized: "Mood"), symbol: "face.smiling")
        }
    }

    private var sleepTile: some View {
        TrackLogButton(identifier: "track.quick.sleep") {
            if let onOpenSleep {
                onOpenSleep()
            } else {
                editingSleep = nil
                showsSleep = true
            }
        } label: {
            TrackLogTile(title: String(localized: "Sleep"), symbol: "moon.zzz")
        }
    }

    private var trackersTile: some View {
        NavigationLink {
            BehaviorAreaRouteView(repository: store.phaseIIRepository, initialArea: .trackers)
        } label: {
            TrackLogTile(title: String(localized: "Trackers"), symbol: "square.grid.3x3.fill")
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { Haptic.pick.play() })
        .accessibilityIdentifier("track.quick.trackers")
    }
}

private struct TrackLogButton<Label: View>: View {
    let identifier: String
    var playsSelectionHaptic = true
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button {
            if playsSelectionHaptic { Haptic.pick.play() }
            action()
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .lifeBoardPressResponse(.control, haptic: nil)
        .accessibilityIdentifier(identifier)
    }
}

private struct TrackLogTile: View {
    let title: String
    var detail: String?
    let symbol: String

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .lifeboardFont(.headline)
                .frame(minWidth: 32, minHeight: 32)
                .accessibilityHidden(true)
            Text(title)
                .lifeboardFont(.meta)
                .fontWeight(.semibold)
                .multilineTextAlignment(.center)
            if let detail {
                Text(detail)
                    .lifeboardFont(.caption2)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .multilineTextAlignment(.center)
            }
        }
        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 4)
        .padding(.vertical, 8)
        // Fills its cell, so the four stay one height beside "+250 mL".
        .frame(maxWidth: .infinity, minHeight: 80, maxHeight: .infinity)
        .background { surface }
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }

    /// Glass, because a log tile is a control rather than content. The control
    /// keeps its shape and tap target with opaque surfaces.
    @ViewBuilder
    private var surface: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        if reduceTransparency || contrast == .increased
            || VisualAppearanceFixture.active?.usesReducedTransparency == true {
            shape
                .fill(Color.lifeboard(.bgElevated))
                .overlay(shape.stroke(Color.lifeboard(.strokeStrong), lineWidth: 1))
        } else {
            // Keep the paper outside the glass effect. The system can
            // change its content's appearance over a dark mountain.
            Color.clear.lifeBoardSystemGlass(.regular, in: shape, interactive: true)
                .overlay {
                    shape.fill(Color(SemanticColorTokens.foundationSurfaceSolid).opacity(0.84))
                        .allowsHitTesting(false)
                }
        }
    }
}

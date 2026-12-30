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
            SectionHeader("Log").boundedToScrollPort(requiresWholeLine: true)
            // Keep control identities while wrapping. Measure every title
            // before sizing each row, including a wrapped amount or large font.
            LogTileLayout(columns: Self.columnCount(for: dynamicTypeSize)) {
                waterTile
                moodTile
                sleepTile
                trackersTile
            }
            .fixedSize(horizontal: false, vertical: true)
            .boundedToScrollPort()
        }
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
                .font(.headline)
                .frame(minWidth: 32, minHeight: 32)
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
            if let detail {
                Text(detail)
                    .font(.footnote.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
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
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text([title, detail].compactMap { $0 }.joined(separator: ", ")))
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
                    shape.fill(Color(SemanticColorTokens.foundationSurfaceSolid))
                        .allowsHitTesting(false)
                }
        }
    }
}

/// Equal cells grow with the tallest label. Reflow moves the original
/// buttons so focus survives changes in type size and split-view width.
private struct LogTileLayout: Layout {
    let columns: Int
    private let gap: CGFloat = 8

    private func metrics(_ width: CGFloat, _ views: Subviews) -> (count: Int, width: CGFloat, height: CGFloat) {
        let count = min(columns, max(1, Int((width + gap) / 80)))
        let cell = max(1, (width + gap) / CGFloat(count) - gap)
        let proposal = ProposedViewSize(width: cell, height: nil)
        let height = views.reduce(CGFloat(80)) { max($0, $1.sizeThatFits(proposal).height) }
        return (count, cell, ceil(height))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 360
        let m = metrics(width, subviews)
        let rows = (subviews.count + m.count - 1) / m.count
        return CGSize(width: width, height: CGFloat(rows) * (m.height + gap) - gap)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let m = metrics(bounds.width, subviews)
        for (index, child) in subviews.enumerated() {
            let origin = CGPoint(
                x: bounds.minX + CGFloat(index % m.count) * (m.width + gap),
                y: bounds.minY + CGFloat(index / m.count) * (m.height + gap)
            )
            child.place(at: origin, anchor: .topLeading, proposal: .init(width: m.width, height: m.height))
        }
    }
}

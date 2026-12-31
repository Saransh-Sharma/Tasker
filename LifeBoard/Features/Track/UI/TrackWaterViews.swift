import LifeBoardTokens
import LifeBoardUI
import SwiftUI

struct TrackHydrationHistoryRow: View {
    let store: TrackFoundationStore
    let log: HydrationLog

    var body: some View {
        let amount = HydrationMeasurementService.milliliters(log.amount, unit: log.unit)
        let text = WaterAmounts.text(milliliters: amount, in: store.water.unit)
        HStack(spacing: 12) {
            Image(systemName: "drop.fill").foregroundStyle(Color(SemanticColorTokens.foundationSageInk))
            VStack(alignment: .leading, spacing: 4) {
                Text(text).font(.lifeboard(.bodyEmphasis))
                Text(log.timestamp.formatted(date: .omitted, time: .shortened) + (log.correctedAt == nil ? "" : String(localized: " · edited")))
                    .font(.lifeboard(.caption1)).foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            Spacer()
            Menu {
                Button("Add 50 mL") { Task { await store.correctHydration(log, amountMilliliters: amount + 50) } }
                Button("Remove 50 mL") { Task { await store.correctHydration(log, amountMilliliters: max(0, amount - 50)) } }
                if let receipt = store.activeCorrection(domain: .hydration, sourceID: log.id) {
                    Button("Undo last edit", systemImage: "arrow.uturn.backward") {
                        Task { await store.undoCorrection(receipt) }
                    }
                }
                Button("Delete entry", systemImage: "trash", role: .destructive) { Task { await store.deleteHydration(log, offersUndo: true) } }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Actions for \(text) at \(log.timestamp.formatted(date: .omitted, time: .shortened))")
        }
        .padding(.vertical, 8)
        .accessibilityIdentifier("track.hydration.history.\(log.id.uuidString)")
    }
}

/// After a hydration log lands (and its fill animates), gently invite a
/// not-yet-connected user to mirror water with Apple Health. Never blocks.
@MainActor
func trackOfferHealthConnect() async {
    await HealthCoordinator.shared.jitCoordinator.offerConnectAfterReward(
        leadDomain: .hydration,
        trigger: "track_hydration_quick_add"
    )
}

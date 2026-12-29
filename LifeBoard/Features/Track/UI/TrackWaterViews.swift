import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// Water from its row on Today: the day's total, its target and its logs.
struct TrackWaterSheet: View {
    let store: TrackFoundationStore
    @Environment(\.dismiss) private var dismiss
    @State private var showsTarget = false

    var body: some View {
        PresentationScaffold(mode: .utility, readableWidth: 520) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        TrackHydrationTile(
                            store: store,
                            showsHydrationTarget: $showsTarget,
                            isInSheet: true
                        )
                        TrackDeletionReceiptBar(store: store, domains: [.hydration])
                        ForEach(TrackSectionCopy.hydrationHistory(store, days: 1)) { log in
                            TrackHydrationHistoryRow(store: store, log: log)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
                .navigationTitle("Water")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                            .keyboardShortcut(.cancelAction)
                            .accessibilityIdentifier("track.water.close")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $showsTarget) {
            HydrationTargetComposer(currentTarget: store.snapshot.hydrationTargetMilliliters) { milliliters in
                await store.setHydrationTarget(milliliters)
                return store.errorMessage == nil
            }
        }
        .alert("Couldn’t save changes", isPresented: Binding(
            get: { store.errorMessage != nil && showsTarget == false },
            set: { if $0 == false { store.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
        .accessibilityIdentifier("track.water.sheet")
    }
}

struct TrackHydrationTile: View {
    let store: TrackFoundationStore
    @Binding var showsHydrationTarget: Bool
    /// A sheet covers the root's pinned receipt and its Health invitation, so
    /// there the tile shows its own receipt and offers nothing.
    var isInSheet = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Water", systemImage: "drop.fill")
                .font(.lifeboard(.headline))
            if case let .fact(today) = TrackTodayRows.water(
                amount: store.snapshot.hydrationAmountMilliliters,
                target: store.snapshot.hydrationTargetMilliliters
            ).value {
                Text(today).font(.title3.weight(.semibold))
            }
            if let amount = store.snapshot.hydrationAmountMilliliters, let target = store.snapshot.hydrationTargetMilliliters, target > 0 {
                ProgressView(value: min(1, amount / target)).tint(Color(SemanticColorTokens.foundationSageInk))
                Button("Edit target") { showsHydrationTarget = true }
                    .font(.subheadline.weight(.semibold)).tint(Color(SemanticColorTokens.foundationSunInk))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("track.hydration.target")
            } else {
                Button("Set target") { showsHydrationTarget = true }
                    .font(.subheadline.weight(.semibold)).tint(Color(SemanticColorTokens.foundationSunInk))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("track.hydration.target")
            }
            HStack(spacing: 8) {
                Button("+250 mL") { add(250) }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("track.hydration.add250")
                Button("+500 mL") { add(500) }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("track.hydration.add500")
            }
            .buttonStyle(.lifeBoardChip)
            if isInSheet, let receipt = store.hydrationReceipt {
                ReceiptBar(
                    receipt,
                    undo: { Task { await store.undoLastHydration() } },
                    onDismiss: { store.clearHydrationReceipt() }
                )
                .accessibilityIdentifier("track.hydration.tile.receipt")
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .trackClayCard()
        .lifeBoardMotion(.contentInsertion, value: store.hydrationReceipt?.id)
        .accessibilityIdentifier("track.hydration")
    }

    private func add(_ milliliters: Double) {
        Task {
            await store.quickAddHydration(milliliters, anchor: .hydrationTile)
            if isInSheet == false { await trackOfferHealthConnect() }
        }
    }
}

struct TrackHydrationHistoryRow: View {
    let store: TrackFoundationStore
    let log: HydrationLog

    var body: some View {
        let amount = HydrationMeasurementService.milliliters(log.amount, unit: log.unit)
        HStack(spacing: 12) {
            Image(systemName: "drop.fill").foregroundStyle(Color(SemanticColorTokens.foundationSageInk))
            VStack(alignment: .leading, spacing: 4) {
                Text("\(Int(amount)) mL").font(.lifeboard(.bodyEmphasis))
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
            .accessibilityLabel("Actions for \(Int(amount)) mL at \(log.timestamp.formatted(date: .omitted, time: .shortened))")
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

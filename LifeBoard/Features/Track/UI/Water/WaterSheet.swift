import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// The one place water is logged by hand: the last amount first, two more, a
/// custom amount, the target and the unit.
struct WaterSheet: View {
    let store: WaterLogStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        PresentationScaffold(mode: .utility, readableWidth: 520) {
            NavigationStack {
                WaterSheetContent(store: store)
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
    }
}

/// The sheet without its chrome, for a host that brings its own Close.
struct WaterSheetContent: View {
    let store: WaterLogStore
    @State private var showsTarget = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                WaterTotal(store: store)
                WaterAddButtons(store: store) { amount in
                    Task { await store.add(amount, in: store.unit) }
                }
                WaterCustomAmount(store: store)
                settings
                entries
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("track.hydration.composer")
        }
        .navigationTitle("Water")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { receiptBar }
        .task { await store.load() }
        .sheet(isPresented: $showsTarget) {
            HydrationTargetComposer(currentTarget: store.targetMilliliters, unit: store.unit) {
                await store.setTarget(milliliters: $0)
            }
        }
        .alert("Couldn’t update water", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if $0 == false { store.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 16) {
            WaterTargetButton(store: store) { showsTarget = true }
            OptionRail(
                String(localized: "Unit"),
                selection: Binding(get: { store.unit }, set: { store.setUnit($0) }),
                values: WaterUnit.choices,
                identifierPrefix: "track.water.unit",
                title: { WaterUnit.symbol($0) }
            )
        }
    }

    @ViewBuilder private var entries: some View {
        if store.todayLogs.isEmpty == false {
            VStack(alignment: .leading, spacing: 4) {
                SectionHeader("Today")
                ForEach(store.todayLogs) { log in
                    WaterEntryRow(log: log, unit: store.unit) { Task { await store.delete(log) } }
                }
            }
        }
    }

    private var receiptBar: some View {
        Group {
            if let receipt = store.receipt {
                ReceiptBar(
                    receipt,
                    undo: { Task { await store.undo() } },
                    onDismiss: { store.clearReceipt() }
                )
                .id(receipt.id)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityIdentifier("track.water.receipt")
            }
        }
        .lifeBoardMotion(.contentInsertion, value: store.receipt?.id)
    }
}

/// "750 of 2,000 mL" and how far along that is.
struct WaterTotal: View {
    let store: WaterLogStore

    var body: some View {
        if case let .fact(today) = TrackTodayRows.water(
            amount: store.totalMilliliters, target: store.targetMilliliters, unit: store.unit
        ).value {
            VStack(alignment: .leading, spacing: 8) {
                Text(today).font(.title3.weight(.semibold)).monospacedDigit()
                if let total = store.totalMilliliters, let target = store.targetMilliliters, target > 0 {
                    ProgressView(value: min(1, total / target))
                        .tint(Color(SemanticColorTokens.foundationSageInk))
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

struct WaterAddButtons: View {
    let store: WaterLogStore
    /// The amount is in the store's unit.
    let onAdd: (Double) -> Void

    var body: some View {
        AdaptiveStack(spacing: 8) {
            ForEach(Array(store.buttonAmounts.enumerated()), id: \.offset) { index, amount in
                let text = WaterAmounts.text(amount, store.unit)
                Button("+\(text)") { onAdd(amount) }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityLabel("Add \(text)")
                    .accessibilityIdentifier("track.water.add.\(index)")
            }
        }
        .buttonStyle(.lifeBoardChip)
    }
}

struct WaterTargetButton: View {
    let store: WaterLogStore
    let action: () -> Void

    var body: some View {
        Button(store.targetMilliliters == nil ? "Set target" : "Edit target", action: action)
            .font(.subheadline.weight(.semibold))
            .tint(Color(SemanticColorTokens.foundationSunInk))
            .frame(minHeight: 44)
            .accessibilityIdentifier("track.hydration.target")
    }
}

private struct WaterCustomAmount: View {
    let store: WaterLogStore
    @State private var text = ""
    @FocusState private var isTyping: Bool

    private var amount: Int? {
        guard let value = try? Int(text, format: .number),
              (1...WaterAmounts.limit(in: store.unit)).contains(value) else { return nil }
        return value
    }

    var body: some View {
        HStack(spacing: 12) {
            TextField("Other amount", text: $text)
                .lifeboardFont(.body)
                .padKeyboard(.numberPad, isFocused: $isTyping)
                .focused($isTyping)
                .accessibilityIdentifier("track.water.custom")
            Text(WaterUnit.symbol(store.unit))
                .lifeboardFont(.support)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            Button("Add", action: add)
                .buttonStyle(.lifeBoardChip)
                .disabled(amount == nil)
                .accessibilityIdentifier("track.water.custom.add")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .frame(minHeight: 52)
        .lifeBoardClaySurface(.well, cornerRadius: Radius.field)
    }

    private func add() {
        guard let amount else { return }
        let entered = text
        isTyping = false
        Task {
            // A save that did not land keeps what was typed.
            if await store.add(Double(amount), in: store.unit) != nil, text == entered { text = "" }
        }
    }
}

private struct WaterEntryRow: View {
    let log: HydrationLog
    let unit: HydrationUnit
    let onDelete: () -> Void

    var body: some View {
        let amount = WaterAmounts.text(
            milliliters: HydrationMeasurementService.milliliters(log.amount, unit: log.unit), in: unit
        )
        let time = log.timestamp.formatted(date: .omitted, time: .shortened)
        HStack(spacing: 12) {
            Text(amount).lifeboardFont(.bodyEmphasis)
            Text(time)
                .lifeboardFont(.support)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            Spacer(minLength: 0)
            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete \(amount) at \(time)")
        }
        .monospacedDigit()
        .accessibilityElement(children: .contain)
    }
}

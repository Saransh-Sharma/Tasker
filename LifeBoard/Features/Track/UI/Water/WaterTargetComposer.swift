import LifeBoardUI
import SwiftUI

/// Edits the daily target in the unit water is shown in. `save` takes mL.
struct HydrationTargetComposer: View {
    let unit: HydrationUnit
    let save: (Double) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var amount: Double
    @State private var commitPhase: LifeBoardComposerPhase = .idle

    init(
        currentTarget: Double?,
        unit: HydrationUnit = WaterUnit.load(),
        save: @escaping (Double) async -> Bool
    ) {
        self.unit = unit
        self.save = save
        let current = currentTarget.map {
            HydrationMeasurementService.convert($0, from: .milliliters, to: unit).rounded()
        }
        _amount = State(initialValue: current ?? (unit == .fluidOunces ? 64 : 2_000))
    }

    var body: some View {
        ComposerScaffold(
            title: String(localized: "Water target"),
            identifier: "track.hydration.target.composer"
        ) {
            HydrationTargetSection(amount: $amount, unit: unit)
        } commit: {
            ComposerCommitBar(
                title: String(localized: "Save target"),
                phase: commitPhase,
                isEnabled: amount > 0,
                identifier: "track.hydration.target.commit",
                action: commit
            )
        }
        // No completion burst: DESIGN.md keeps it for completions.
    }

    private func commit() {
        if case .running = commitPhase { return }
        commitPhase = .running(progress: nil)
        let milliliters = HydrationMeasurementService.milliliters(amount, unit: unit)
        Task {
            if await save(milliliters) {
                commitPhase = .success(receipt: .init())
                dismiss()
            } else {
                commitPhase = .recoverableFailure(.init(
                    message: String(localized: "Couldn’t save target."),
                    recovery: .retry
                ))
            }
        }
    }
}

private struct HydrationTargetSection: View {
    @Binding var amount: Double
    let unit: HydrationUnit

    private var isOunces: Bool { unit == .fluidOunces }

    var body: some View {
        ComposerSection {
            ValueDrum(
                "Daily target",
                value: $amount,
                in: 0...(isOunces ? 170 : 5_000),
                step: isOunces ? 1 : 50,
                coarseStep: isOunces ? 8 : 500,
                unit: WaterUnit.symbol(unit),
                fractionDigits: 0,
                identifier: "track.hydration.target.value"
            )
            OptionRail(
                "Common targets",
                selection: $amount,
                values: isOunces ? [48, 64, 80, 100] : [1_500, 2_000, 2_500, 3_000],
                identifierPrefix: "track.hydration.target.preset",
                title: { WaterAmounts.text($0, unit) }
            )
        }
    }
}

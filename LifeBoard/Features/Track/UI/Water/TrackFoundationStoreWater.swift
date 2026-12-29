import Foundation

/// Water logged from Track's own controls. The record, receipt and Undo belong
/// to `water`; this reloads what the rest of Track shows.
extension TrackFoundationStore {
    var hydrationReceipt: ActionReceiptPresentation? { water.receipt }

    /// Returns the log it wrote, or nil when nothing was saved.
    @discardableResult
    func quickAddHydration(_ milliliters: Double) async -> HydrationLog? {
        await addWater(milliliters, in: .milliliters)
    }

    /// Repeats the last amount, as the first button does.
    @discardableResult
    func repeatLastWater() async -> HydrationLog? {
        guard let amount = water.buttonAmounts.first else { return nil }
        return await addWater(amount, in: water.unit)
    }

    @discardableResult
    func addWater(_ amount: Double, in unit: HydrationUnit) async -> HydrationLog? {
        let log = await water.add(amount, in: unit)
        await finishWaterChange()
        return log
    }

    func setHydrationTarget(_ milliliters: Double) async {
        if await water.setTarget(milliliters: milliliters) {
            await load()
        } else {
            errorMessage = String(localized: "Couldn’t save target.")
        }
    }

    func clearHydrationReceipt() {
        water.clearReceipt()
    }

    func undoLastHydration() async {
        await water.undo()
        await finishWaterChange()
    }

    /// A reload clears `errorMessage`, so water's own problem goes in after it.
    private func finishWaterChange() async {
        let problem = water.errorMessage
        water.errorMessage = nil
        await load()
        if let problem { errorMessage = problem }
    }
}

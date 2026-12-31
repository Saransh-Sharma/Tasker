import Foundation
import Observation

/// Water's records, target and unit, with one receipt. Every place that logs
/// water in Track, Health and quick capture opens the same sheet over this.
@MainActor
@Observable
final class WaterLogStore {
    /// Newest first.
    private(set) var todayLogs: [HydrationLog] = []
    private(set) var targetMilliliters: Double?
    private(set) var lastLog: HydrationLog?
    private(set) var unit: HydrationUnit
    private(set) var receipt: ActionReceiptPresentation?
    var errorMessage: String?

    private let repository: any TrackFoundationRepository
    private let defaults: UserDefaults
    /// `ReceiptBar` closes before its Undo runs, so this outlives the receipt.
    @ObservationIgnored private var undoLast: (@MainActor () async throws -> Void)?

    init(repository: any TrackFoundationRepository, defaults: UserDefaults = .standard) {
        self.repository = repository
        self.defaults = defaults
        unit = WaterUnit.load(from: defaults)
    }

    /// Nil until something is logged today: unknown is not 0.
    var totalMilliliters: Double? {
        guard todayLogs.isEmpty == false else { return nil }
        return todayLogs.reduce(0) { $0 + HydrationMeasurementService.milliliters($1.amount, unit: $1.unit) }
    }

    /// In `unit`; the first repeats the last amount.
    var buttonAmounts: [Double] { WaterAmounts.buttons(last: lastLog, in: unit) }

    func load(now: Date = Date()) async {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        let start = calendar.date(byAdding: .day, value: -29, to: today) ?? today
        do {
            let history = try await repository.fetchHydrationLogs(from: start, to: end)
            let target = try await repository.fetchHydrationTarget()
            adopt(
                history: history,
                targetMilliliters: target.map { HydrationMeasurementService.milliliters($0.amount, unit: $0.unit) },
                now: now
            )
        } catch {
            errorMessage = String(localized: "Couldn’t load water. Try again.")
        }
    }

    /// Takes what another store already read.
    func adopt(history: [HydrationLog], targetMilliliters: Double?, now: Date = Date()) {
        let today = history.filter { Calendar.current.isDate($0.timestamp, inSameDayAs: now) }
            .sorted { $0.timestamp > $1.timestamp }
        if todayLogs != today { todayLogs = today }
        let last = WaterAmounts.last(in: history)
        if lastLog != last { lastLog = last }
        if self.targetMilliliters != targetMilliliters { self.targetMilliliters = targetMilliliters }
    }

    /// Saves first, then the haptic and the receipt.
    @discardableResult
    func add(_ amount: Double, in unit: HydrationUnit) async -> HydrationLog? {
        let log = HydrationLog(amount: amount, unit: unit)
        do {
            try await repository.saveHydrationLog(log)
        } catch {
            Haptic.fail.play()
            errorMessage = String(localized: "Couldn’t log water. Try again.")
            return nil
        }
        Haptic.commit.play()
        let added = WaterAmounts.text(amount, unit)
        let repository = repository
        offerUndo(String(localized: "Added \(added) of water")) {
            // The repository also queues removal of the Apple Health copy.
            try await repository.deleteHydrationLog(id: log.id)
        }
        await load()
        SystemSurfaceRefresher.requestRefreshSoon()
        return log
    }

    func delete(_ log: HydrationLog) async {
        do {
            try await repository.deleteHydrationLog(id: log.id)
        } catch {
            Haptic.fail.play()
            errorMessage = String(localized: "Couldn’t delete water entry.")
            return
        }
        Haptic.commit.play()
        let repository = repository
        offerUndo(String(localized: "Deleted water entry")) {
            try await repository.saveHydrationLog(log)
        }
        await load()
        SystemSurfaceRefresher.requestRefreshSoon()
    }

    /// Hides the receipt; Undo still works until the next change replaces it.
    func clearReceipt() {
        receipt = nil
    }

    func undo() async {
        guard let action = undoLast else { return }
        let shown = receipt
        undoLast = nil
        receipt = nil
        do {
            try await action()
        } catch {
            Haptic.fail.play()
            undoLast = action
            receipt = shown
            errorMessage = String(localized: "Couldn’t undo. Try again.")
            return
        }
        await load()
        SystemSurfaceRefresher.requestRefreshSoon()
    }

    func setTarget(milliliters: Double) async -> Bool {
        do {
            let existing = try await repository.fetchHydrationTarget()
            try await repository.saveHydrationTarget(.init(
                id: existing?.id ?? UUID(), amount: milliliters, unit: .milliliters, updatedAt: Date()
            ))
        } catch {
            return false
        }
        await load()
        SystemSurfaceRefresher.requestRefreshSoon()
        return true
    }

    func setUnit(_ value: HydrationUnit) {
        unit = value
        WaterUnit.save(value, to: defaults)
    }

    private func offerUndo(_ message: String, action: @escaping @MainActor () async throws -> Void) {
        undoLast = action
        receipt = ActionReceiptPresentation(message: message)
    }
}

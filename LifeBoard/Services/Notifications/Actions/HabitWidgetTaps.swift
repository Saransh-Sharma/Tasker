import Foundation
import LifeBoardContracts
import LifeBoardDomain

/// Applies habit widget taps with no screen open, and says so in the app.
@MainActor
final class HabitWidgetTaps {
    static let shared = HabitWidgetTaps()

    private(set) var logged: [(commandID: UUID, receipt: HabitLogReceipt)] = []
    private var logger: HabitTodayLogger?
    private let read: () -> [HabitAmountActionCommand]
    private let remove: (Set<UUID>) -> Void
    private let defaults: UserDefaults
    private lazy var drain = HabitAmountActionDrain(
        read: read, remove: remove, defaults: defaults,
        apply: { [weak self] in await self?.apply($0) ?? .retryLater }
    )

    init(
        read: @escaping () -> [HabitAmountActionCommand] = { HabitAmountActionQueue.read() },
        remove: @escaping (Set<UUID>) -> Void = { HabitAmountActionQueue.remove(ids: $0) },
        defaults: UserDefaults = .standard
    ) {
        self.read = read
        self.remove = remove
        self.defaults = defaults
    }

    /// Returns how many taps were applied.
    @discardableResult
    func apply(with logger: HabitTodayLogger) async -> Int {
        self.logger = logger
        return await drain.run()
    }

    /// "Logged from widget", once, for every tap that still stands.
    func takeReceipt() -> ShellReceipt? {
        let receipts = logged.map(\.receipt)
        logged = []
        guard let logger, receipts.isEmpty == false else { return nil }
        let message = receipts.count == 1
            ? String(localized: "Logged from widget")
            : String(localized: "\(receipts.count) logged from widget")
        return .habitLogs(receipts, message: message, logger: logger)
    }

    private func apply(_ command: HabitAmountActionCommand) async -> HabitAmountActionDrain.Outcome {
        guard let logger else { return .retryLater }
        let change: HabitAmountChange = switch command.kind {
        case .step: .add(command.delta)
        case .complete, .abstain: .set(1)
        case .reset: .set(0)
        }
        do {
            let row = try await logger.row(command.habitID)
            guard let receipt = try await logger.log(row, change: change, on: command.logDate) else {
                // A stale control can request a check-in that already exists.
                // Its Undo must leave that earlier check-in alone.
                return .impossible
            }
            if let undone = command.undoes, let index = logged.firstIndex(where: { $0.commandID == undone }) {
                logged.remove(at: index)
            } else if command.undoes == nil {
                logged.append((command.commandID, receipt))
            }
            return .applied
        } catch HabitRuntimeError.habitNotFound, HabitRuntimeError.occurrenceNotFound {
            return .impossible
        } catch is HabitAmountError {
            return .impossible
        } catch {
            logError(event: "habit_widget_tap_unsaved", message: "Could not save a widget tap", fields: ["error": String(describing: error)])
            return .retryLater
        }
    }
}

extension ShellReceipt {
    /// A receipt for habit logs made outside the app. Undo takes the last one
    /// back first, so two taps on one habit end where they began.
    static func habitLogs(_ receipts: [HabitLogReceipt], message: String, logger: HabitTodayLogger) -> ShellReceipt {
        ShellReceipt(message: message) {
            do {
                for receipt in receipts.reversed() {
                    try await logger.restore(receipt.before, of: logger.row(receipt.habitID))
                }
                return true
            } catch {
                logError(event: "outside_habit_log_undo_unsaved", message: "Could not undo a habit log", fields: ["error": String(describing: error)])
                return false
            }
        }
    }
}

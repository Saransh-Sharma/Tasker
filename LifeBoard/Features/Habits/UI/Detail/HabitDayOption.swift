import Foundation
import LifeBoardDomain

/// The answers a day of a habit can have, offered when it is tapped.
enum HabitDayOption: String, CaseIterable, Identifiable, Sendable {
    case done, small, clean, slip, skipped, notDone

    var id: String { rawValue }

    /// - Parameters:
    ///   - logsAmounts: false where only a check-in can be saved.
    static func options(for row: HabitLibraryRow, isToday: Bool, logsAmounts: Bool = true) -> [HabitDayOption] {
        switch (row.kind, row.trackingMode) {
        case (.negative, .lapseOnly):
            // Clean unless a slip says otherwise, so today has nothing to confirm.
            return isToday ? [.slip, .notDone] : [.clean, .slip]
        case (.negative, .dailyCheckIn):
            return [.clean, .slip, .skipped, .notDone]
        case (.positive, _):
            let offersSmall = logsAmounts && smallAmount(for: row.targetConfig, isToday: isToday) != nil
            return offersSmall ? [.done, .small, .skipped, .notDone] : [.done, .skipped, .notDone]
        }
    }

    /// What Small logs: the habit's small version, else half of its amount.
    ///
    /// Half only counts because the day is marked done with it, and one more
    /// step on today's ring would take that mark away. So today asks for a real
    /// small version; the ring logs any other amount.
    static func smallAmount(for config: HabitTargetConfig?, isToday: Bool) -> Double? {
        if let saved = savedSmallAmount(for: config) { return saved }
        guard isToday == false, var amount = config?.dayAmount else { return nil }
        amount.setSmall(amount.suggestedSmall)
        return amount.small.flatMap(HabitAmountRule.target(for:))
    }

    fileprivate static func savedSmallAmount(for config: HabitTargetConfig?) -> Double? {
        guard let config, let goal = HabitAmountRule.target(for: config.effectiveTarget),
              let small = HabitAmountRule.countingAmount(for: config), small < goal else { return nil }
        return small
    }

    func title(for kind: HabitKind) -> String {
        switch self {
        case .done: String(localized: "Done")
        case .small: String(localized: "Small")
        case .clean: String(localized: "Clean day")
        case .slip: String(localized: "Slip")
        case .skipped: String(localized: "Skipped")
        case .notDone: kind == .negative ? String(localized: "Not logged") : String(localized: "Not done")
        }
    }

    var symbol: String {
        switch self {
        case .done: "checkmark.circle"
        case .small: "leaf"
        case .clean: "shield.lefthalf.filled"
        case .slip: "arrow.uturn.backward.circle"
        case .skipped: "forward.end"
        case .notDone: "circle"
        }
    }

    /// Whether the day already has this answer.
    func isCurrent(state: HabitDetailDayCellState, mark: HabitDayMarkKind) -> Bool {
        switch self {
        case .done: state == .success && mark != .small
        case .small: state == .success && mark == .small
        case .clean: state == .success
        case .slip: state == .lapsed
        case .skipped: state == .skipped
        case .notDone: state == .empty || state == .notScheduled
        }
    }
}

extension HabitTodayLogger {
    /// Gives a day one answer, with a receipt that can take it back. Nil when
    /// the day already had it.
    func set(
        _ option: HabitDayOption, of row: HabitLibraryRow, on day: Date,
        now: Date = Date(), calendar: Calendar = .current
    ) async throws -> HabitLogReceipt? {
        let requested = calendar.startOfDay(for: day)
        guard requested <= calendar.startOfDay(for: now) else { return nil }
        if let created = row.createdAt, requested < calendar.startOfDay(for: created) { return nil }
        let isToday = calendar.isDate(day, inSameDayAs: now)
        let moment = isToday ? now : day
        guard let receipt = try await write(option, of: row, on: moment, isToday: isToday) else { return nil }
        guard isToday == false else { return receipt }
        // The other receipts speak of today, so an earlier day is named.
        let date = HabitPauseState.day(day, calendar: calendar)
        return HabitLogReceipt(
            habitID: receipt.habitID, message: String(localized: "\(date) · \(option.title(for: row.kind))"),
            before: receipt.before, amount: receipt.amount, countsNow: false, isCheckIn: receipt.isCheckIn
        )
    }

    private func write(
        _ option: HabitDayOption, of row: HabitLibraryRow, on day: Date, isToday: Bool
    ) async throws -> HabitLogReceipt? {
        switch option {
        case .done, .clean:
            let goal = row.targetConfig.flatMap { HabitAmountRule.target(for: $0.effectiveTarget) } ?? 1
            // More than the target stays as it was logged.
            let logged = await amounts?.currentAmount(habitID: row.habitID, on: day) ?? 0
            return try await log(row, change: .set(max(goal, logged)), on: day)
        case .small:
            guard let small = HabitDayOption.smallAmount(for: row.targetConfig, isToday: isToday) else { return nil }
            if HabitDayOption.savedSmallAmount(for: row.targetConfig) != nil {
                return try await log(row, change: .set(small), on: day)
            }
            return try await logHalf(small, of: row, on: day)
        case .skipped:
            return try await skip(row, on: day)
        case .notDone:
            let before = try await snapshot(of: row.habitID, on: day)
            guard before.state != .none || before.amount > 0 else { return nil }
            try await restore(HabitLogSnapshot(day: day, state: .none, amount: 0), of: row)
            return HabitLogReceipt(
                habitID: row.habitID, message: HabitLogEvent.cleared.message(title: row.title, kind: row.kind),
                before: before, amount: 0, countsNow: false
            )
        case .slip:
            return try await logSlip(row, on: day)
        }
    }

    /// Without a small version of its own, half the amount is not enough to
    /// count, so the day is marked done with it. The streak reads a done day
    /// below its target as small.
    private func logHalf(_ amount: Double, of row: HabitLibraryRow, on day: Date) async throws -> HabitLogReceipt? {
        guard let amounts else { return nil }
        let before = try await snapshot(of: row.habitID, on: day)
        guard before.amount != amount || before.state != .success else { return nil }
        do {
            _ = try await amounts.execute(habitID: row.habitID, change: .set(amount), on: day)
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                resolve.execute(habitID: row.habitID, action: .complete, on: day) { continuation.resume(with: $0) }
            }
        } catch {
            try? await restore(before, of: row)
            throw error
        }
        return HabitLogReceipt(
            habitID: row.habitID, message: HabitLogEvent.small(streak: nil).message(title: row.title, kind: row.kind),
            before: before, amount: amount, countsNow: false
        )
    }
}

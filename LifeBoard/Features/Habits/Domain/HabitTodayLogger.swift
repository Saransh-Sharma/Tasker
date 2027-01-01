import Foundation
import LifeBoardDomain

/// A day of a habit as it stood before a log, so Undo can put it back exactly.
struct HabitLogSnapshot: Equatable, Sendable {
    let day: Date
    let state: HabitDayState
    let amount: Double
}

/// What was logged, in the words the receipt shows, and how to take it back.
struct HabitLogReceipt: Identifiable, Equatable, Sendable {
    let id: UUID
    let habitID: UUID
    let message: String
    let before: HabitLogSnapshot
    /// Today's amount after the save, for the ring.
    let amount: Double
    /// The day counts now and did not before.
    let countsNow: Bool
    /// A manual check-in may be partial or backdated, independently of today's streak.
    let isCheckIn: Bool
    /// An undo retry gets a new presentation ID but still reverses the original action.
    private var retryingReceiptID: UUID?
    var actionID: UUID? { retryingReceiptID ?? (isCheckIn ? id : nil) }

    init(
        id: UUID = UUID(), habitID: UUID, message: String,
        before: HabitLogSnapshot, amount: Double, countsNow: Bool, isCheckIn: Bool? = nil
    ) {
        self.id = id
        self.habitID = habitID
        self.message = message
        self.before = before
        self.amount = amount
        self.countsNow = countsNow
        self.isCheckIn = isCheckIn ?? (countsNow || (amount.isFinite && amount > before.amount))
    }

    /// Only screen-initiated writes call this. Background replay also uses the logger.
    func recordManualCheckIn(pilot: RetentionPilot = .shared) {
        if isCheckIn { pilot.saved(.habit, token: id) }
    }

    /// The same way back, under words that say the last try did not save.
    var undoFailed: HabitLogReceipt {
        var copy = HabitLogReceipt(
            habitID: habitID, message: String(localized: "Couldn’t undo. Try again."),
            before: before, amount: amount, countsNow: false, isCheckIn: false
        )
        copy.retryingReceiptID = actionID
        return copy
    }
}

/// Logs a habit from any ring: reads the day, saves through the shared use
/// cases, then reads back what was saved. The receipt never guesses.
struct HabitTodayLogger: Sendable {
    let library: GetHabitLibraryUseCase
    let history: GetHabitHistoryUseCase
    let resolve: ResolveHabitOccurrenceUseCase
    let reset: ResetHabitOccurrenceUseCase
    /// Without it an amount habit is logged as a plain check-in.
    let amounts: LogHabitAmountUseCase?

    /// Nil when the change would leave the day as it is.
    func log(_ row: HabitLibraryRow, change: HabitAmountChange, on day: Date = Date()) async throws -> HabitLogReceipt? {
        if let amounts, let target = row.targetConfig?.effectiveTarget, let goal = HabitAmountRule.target(for: target) {
            return try await logAmount(row, target: target, goal: goal, change: change, on: day, amounts: amounts)
        }
        let before = try await snapshot(of: row.habitID, on: day)
        let wasDone = before.state == .success
        let isDone = HabitAmountRule.apply(change, to: wasDone ? 1 : 0, target: 1) >= 1
        guard isDone != wasDone else { return nil }
        if isDone {
            try await mark(row.habitID, as: row.kind == .negative ? .abstained : .complete, on: day)
        } else {
            try await clear(row.habitID, on: day)
        }
        let event: HabitLogEvent = isDone ? .done(streak: await savedStreak(of: row.habitID)) : .cleared
        return HabitLogReceipt(
            habitID: row.habitID, message: event.message(title: row.title, kind: row.kind),
            before: before, amount: before.amount, countsNow: isDone
        )
    }

    private func logAmount(
        _ row: HabitLibraryRow,
        target: HabitTarget,
        goal: Double,
        change: HabitAmountChange,
        on day: Date,
        amounts: LogHabitAmountUseCase
    ) async throws -> HabitLogReceipt? {
        let state = try await snapshot(of: row.habitID, on: day).state
        let saved = try await amounts.execute(habitID: row.habitID, change: change, on: day)
        guard saved.before != saved.after || saved.resolvedNow || saved.unresolvedNow else { return nil }

        let small = HabitAmountRule.countingAmount(for: row.targetConfig).flatMap { $0 < goal ? $0 : nil }
        let event: HabitLogEvent
        if saved.after >= goal, saved.before < goal {
            event = .done(streak: await savedStreak(of: row.habitID))
        } else if let small, saved.before < small, saved.after >= small {
            event = .small(streak: await savedStreak(of: row.habitID))
        } else {
            event = .amount(saved.after, target: target)
        }
        return HabitLogReceipt(
            habitID: row.habitID, message: event.message(title: row.title, kind: row.kind),
            before: HabitLogSnapshot(day: day, state: state, amount: saved.before),
            amount: saved.after, countsNow: saved.resolvedNow
        )
    }

    /// A slip on a quit habit, a fact about the day.
    func logSlip(_ row: HabitLibraryRow, on day: Date = Date()) async throws -> HabitLogReceipt {
        let before = try await snapshot(of: row.habitID, on: day)
        try await mark(row.habitID, as: .lapsed, on: day)
        let event = HabitLogEvent.slip(cleanDays: await cleanDays(of: row, through: day))
        return HabitLogReceipt(
            habitID: row.habitID, message: event.message(title: row.title, kind: row.kind),
            before: before, amount: before.amount, countsNow: false
        )
    }

    /// A day off: it never counts either way.
    func skip(_ row: HabitLibraryRow, on day: Date = Date()) async throws -> HabitLogReceipt? {
        let before = try await snapshot(of: row.habitID, on: day)
        guard before.state != .skipped else { return nil }
        try await mark(row.habitID, as: .skip, on: day)
        return HabitLogReceipt(
            habitID: row.habitID, message: HabitLogEvent.skipped.message(title: row.title, kind: row.kind),
            before: before, amount: before.amount, countsNow: false
        )
    }

    /// Puts the day back to the state and amount it had.
    func restore(_ before: HabitLogSnapshot, of row: HabitLibraryRow) async throws {
        let habitID = row.habitID
        if let amounts, before.amount > 0 {
            _ = try await amounts.execute(habitID: habitID, change: .set(before.amount), on: before.day)
        } else {
            // Clears the amount too, back to nothing rather than to zero.
            try await clear(habitID, on: before.day)
        }
        // The amount alone cannot say skipped, slipped, or done without one.
        guard try await snapshot(of: habitID, on: before.day).state != before.state else { return }
        switch before.state {
        case .success: try await mark(habitID, as: row.kind == .negative ? .abstained : .complete, on: before.day)
        case .skipped: try await mark(habitID, as: .skip, on: before.day)
        case .failure: try await mark(habitID, as: .lapsed, on: before.day)
        case .none, .future: try await clear(habitID, on: before.day, keepsAmount: true)
        }
    }

    func snapshot(of habitID: UUID, on day: Date) async throws -> HabitLogSnapshot {
        let windows = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[HabitHistoryWindow], Error>) in
            history.execute(habitIDs: [habitID], endingOn: day, dayCount: 1) { continuation.resume(with: $0) }
        }
        let amount = await amounts?.currentAmount(habitID: habitID, on: day) ?? 0
        return HabitLogSnapshot(day: day, state: windows.first { $0.habitID == habitID }?.marks.last?.state ?? .none, amount: amount)
    }

    /// The streak as saved, or nil when it cannot be read: the log itself
    /// already succeeded, so the receipt goes without the number.
    private func savedStreak(of habitID: UUID) async -> Int? {
        let row = try? await withCheckedThrowingContinuation { (continuation: CheckedContinuation<HabitLibraryRow?, Error>) in
            library.execute(habitID: habitID, includeArchived: true) { continuation.resume(with: $0) }
        }
        return row?.currentStreak
    }

    /// Every clean day since the habit began. Nil when that cannot be read.
    private func cleanDays(of row: HabitLibraryRow, through day: Date) async -> Int? {
        guard let createdAt = row.createdAt else { return nil }
        let calendar = Calendar.current
        let span = calendar.dateComponents([.day], from: calendar.startOfDay(for: createdAt), to: calendar.startOfDay(for: day)).day ?? 0
        let windows = try? await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[HabitHistoryWindow], Error>) in
            history.execute(habitIDs: [row.habitID], endingOn: day, dayCount: max(0, span) + 1) { continuation.resume(with: $0) }
        }
        return windows?.first { $0.habitID == row.habitID }?.marks.filter { $0.state == .success }.count
    }

    private func mark(_ habitID: UUID, as action: HabitOccurrenceAction, on day: Date) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            resolve.execute(habitID: habitID, action: action, on: day) { continuation.resume(with: $0) }
        }
    }

    private func clear(_ habitID: UUID, on day: Date, keepsAmount: Bool = false) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            reset.execute(habitID: habitID, on: day, keepsAmount: keepsAmount) { continuation.resume(with: $0) }
        }
    }
}

/// What a log did, and the one line that says so.
enum HabitLogEvent: Equatable {
    case done(streak: Int?)
    case small(streak: Int?)
    case slip(cleanDays: Int?)
    case amount(Double, target: HabitTarget)
    case cleared
    case skipped

    func message(title: String, kind: HabitKind) -> String {
        switch self {
        case .done(let streak):
            if kind == .negative { return HomeHabitCopy.stayedCleanReceipt(title) }
            return HabitResilienceCopy.receipt(title: title, note: Self.streakNote(streak))
        case .small(let streak):
            return Self.streakNote(streak).map { note in String(localized: "Small day · \(note)") }
                ?? String(localized: "Small day · \(title)")
        case .slip(let cleanDays):
            switch cleanDays {
            case .none: return HomeHabitCopy.slipReceipt(title)
            case 1: return String(localized: "Slip logged · 1 clean day in total")
            case .some(let days): return String(localized: "Slip logged · \(days) clean days in total")
            }
        case .amount(let value, let target):
            return String(localized: "\(title) · \(Self.text(for: value, target: target))")
        case .cleared:
            return kind == .negative ? String(localized: "\(title) cleared") : String(localized: "\(title) marked not done")
        case .skipped:
            return String(localized: "\(title) skipped today")
        }
    }

    private static func streakNote(_ streak: Int?) -> String? {
        guard let streak, streak >= 1 else { return nil }
        return HomeHabitCopy.streakAccessibility(streak)
    }

    private static func text(for value: Double, target: HabitTarget) -> String {
        HabitRingGeometry.accessibilityValue(
            value: value,
            target: HabitAmountRule.target(for: target) ?? 0,
            unit: { if case let .quantitative(_, unit) = target { return unit }; return "" }(),
            isTimed: { if case .timed = target { return true }; return false }()
        )
    }
}

import Foundation

/// What `DayCloseStore` reads back from the receipts it wrote earlier.
///
/// The receipt is the record that a day was started or closed, so the time and
/// the Undo have to come from it rather than from the store that happened to
/// write it: that store is gone as soon as the screen is.
extension DayCloseReading {
    /// The newest applied receipt for a day-scoped source, or `nil` when there
    /// is none or it could not be read. The caller still knows from
    /// `hasAppliedReceipt` that the day is closed; it just has no time to show.
    func newestAppliedRecord(source: String, since: Date) async -> PlanningReceiptRecord? {
        let records = (try? await fetchMutationReceipts(since: since)) ?? []
        return records
            .filter { $0.state == .applied && $0.receipt.source == source }
            .max { $0.effectiveAt < $1.effectiveAt }
    }
}

extension PlanningReceiptRecord {
    /// When the change took effect. Receipts written before `appliedAt` existed
    /// fall back to when they were made.
    var effectiveAt: Date { appliedAt ?? receipt.createdAt }
}

extension DayCloseStore {
    /// True when today was started by the low-use policy rather than by a tap.
    /// Survives a relaunch, because the receipt it describes does.
    public var startedAutomatically: Bool {
        guard let openReceipt else { return false }
        return automaticStarts.isAutomatic(receiptID: openReceipt.id)
    }

    /// Focus sessions become receipt-shaped so the ribbon builder has one input
    /// type regardless of how a session ended.
    ///
    /// Focused time is wall-clock minus pauses, not the target. Reporting the
    /// target would credit a person for a 50-minute block they abandoned after
    /// six, which is exactly the kind of flattering lie this screen exists not to
    /// tell. Sessions still running are skipped — a session with no end has no
    /// measured duration yet.
    static func receipt(from session: FocusSessionV2) -> FocusExecutionReceipt? {
        guard let endedAt = session.endedAt else { return nil }
        let elapsed = endedAt.timeIntervalSince(session.startedAt)
        let focused = max(0, elapsed - session.accumulatedPauseDuration)
        return FocusExecutionReceipt(
            id: session.id,
            sessionID: session.id,
            taskID: session.taskID,
            timeBlockID: session.timeBlockID,
            targetDuration: session.targetDuration,
            actualFocusedDuration: focused,
            interruptionCount: session.interruptionCount,
            outcome: session.outcome ?? .stopped,
            energyAfter: session.energyAfter,
            reflection: session.reflection,
            startedAt: session.startedAt,
            endedAt: endedAt
        )
    }
}

/// Remembers which starts were automatic, and which days asked not to be.
///
/// Undoing an automatic start has to stick: the policy that started the day
/// still holds a moment later, so without this the next load starts it again.
/// Only the days are kept here. Whether a day is started is still the receipt's
/// to say.
public final class DayOpenAutoStartLog: @unchecked Sendable {
    private let defaults: UserDefaults
    private let suppressedKey = "lifeboard.dayOpen.automaticStart.suppressedDays.v1"
    private let receiptsKey = "lifeboard.dayOpen.automaticStart.receiptIDs.v1"
    /// Bounded so neither list grows without limit; only today is ever asked about.
    private let retainedEntries = 14

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func suppress(_ day: PlanningDay) {
        append(Self.stamp(for: day), to: suppressedKey)
    }

    public func isSuppressed(_ day: PlanningDay) -> Bool {
        entries(suppressedKey).contains(Self.stamp(for: day))
    }

    public func markAutomatic(receiptID: UUID) {
        append(receiptID.uuidString, to: receiptsKey)
    }

    public func isAutomatic(receiptID: UUID) -> Bool {
        entries(receiptsKey).contains(receiptID.uuidString)
    }

    private static func stamp(for day: PlanningDay) -> String {
        String(format: "%04d%02d%02d", day.year, day.month, day.day)
    }

    private func entries(_ key: String) -> [String] {
        defaults.stringArray(forKey: key) ?? []
    }

    private func append(_ entry: String, to key: String) {
        let kept = entries(key).filter { $0 != entry } + [entry]
        defaults.set(Array(kept.suffix(retainedEntries)), forKey: key)
    }
}

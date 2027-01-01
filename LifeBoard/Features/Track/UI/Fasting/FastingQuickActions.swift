import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// The last fast's target and reminders, started again in one tap.
struct FastingRepeat: Equatable {
    let target: TimeInterval
    let reminderOffsets: [TimeInterval]

    /// From the newest fast that had a target. One cancelled still had one.
    static func last(in sessions: [FastingSessionValue]) -> FastingRepeat? {
        sessions.filter { ($0.targetDuration ?? 0) > 0 }
            .max { $0.startedAt < $1.startedAt }
            .flatMap { session in
                session.targetDuration.map { .init(target: $0, reminderOffsets: session.reminderOffsets) }
            }
    }

    var title: String { String(localized: "Start \(LifeBoardDuration.text(seconds: target))") }
}

/// A fast that just ended: what it was before, for Undo, and what was saved,
/// for its length. The length is a record, so it does not keep counting.
struct FastingEndReceipt: Equatable, Identifiable {
    let before: FastingSessionValue
    let ended: FastingSessionValue

    var id: UUID { ended.id }

    var presentation: ActionReceiptPresentation {
        ActionReceiptPresentation(
            id: id,
            message: String(localized: "Fast ended"),
            detail: LifeBoardDuration.text(seconds: ended.elapsed(at: ended.endedAt ?? ended.startedAt))
        )
    }
}

/// "Start 16 hr" and a way to choose another target; "Start fast" the first time.
struct FastingStartButtons: View {
    let sessions: [FastingSessionValue]
    let onRepeat: (FastingRepeat) -> Void
    let onChoose: () -> Void

    var body: some View {
        if let last = FastingRepeat.last(in: sessions) {
            AdaptiveStack(spacing: 12) {
                Button(last.title) { onRepeat(last) }
                    .buttonStyle(.lifeBoardPrimary)
                    .accessibilityIdentifier("fasting.repeat")
                Button("Other target", action: onChoose)
                    .buttonStyle(.plain)
                    .lifeboardFont(.buttonSmall)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    .minimumHitTarget()
                    .accessibilityIdentifier("fasting.start")
            }
        } else {
            Button("Start fast", action: onChoose)
                .buttonStyle(.lifeBoardPrimary)
                .accessibilityIdentifier("fasting.start")
        }
    }
}

/// "Started 9:00 PM", which opens the exact-time editor while the fast runs.
struct FastingStartTimeButton: View {
    let session: FastingSessionValue
    let onEdit: () -> Void

    var body: some View {
        let time = TrackTodayRows.timeText(session.startedAt, now: Date(), calendar: .current)
        Button(action: onEdit) {
            Label("Started \(time)", systemImage: "pencil")
                .lifeboardFont(.buttonSmall)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
        }
        .buttonStyle(.plain)
        .minimumHitTarget()
        .accessibilityHint("Edits the start time")
        .accessibilityIdentifier("fasting.editStart")
    }
}

extension FastingTimerStore {
    /// Ends the running fast and keeps both sides for the receipt.
    func finishWithReceipt(at endDate: Date? = nil) async throws -> FastingEndReceipt {
        guard let before = try await activeSession() else { throw FastingTimerStoreError.noActiveSession }
        return FastingEndReceipt(before: before, ended: try await finish(at: endDate, expected: before))
    }

    func start(_ repeated: FastingRepeat) async throws {
        _ = try await start(targetDuration: repeated.target, reminderOffsets: repeated.reminderOffsets)
    }

    /// Moves the start of a running fast; its target and reminders move with it.
    @discardableResult
    func moveStart(of session: FastingSessionValue, to startedAt: Date) async throws -> FastingSessionMutationReceipt {
        try await correctWithReceipt(
            sessionID: session.id,
            startedAt: startedAt,
            endedAt: nil,
            targetDuration: session.targetDuration,
            note: session.note,
            expected: session
        )
    }
}

import LifeBoardDomain
import LifeBoardUI
import Observation
import SwiftUI

/// Home and Morning both offer the same transaction. Serialize the tap across
/// windows and carry only record IDs in the durable Undo token.
@MainActor
@Observable
final class DeadlinePlanAction {
    static let shared = DeadlinePlanAction()

    private(set) var savingID: UUID?
    private(set) var undoingID: UUID?
    var isBusy: Bool { savingID != nil || undoingID != nil }

    static var receipt: DurableReceipt? {
        guard let receipt = DurableReceiptStore.shared.latest(for: .home),
              receipt.decodeToken(UUID.self) != nil else { return nil }
        return receipt
    }

    func plan(
        taskID: UUID, dueDate: Date, with capability: MoveTaskCapability,
        changed: @escaping @MainActor () async -> Void,
        failure: @escaping @MainActor (String) -> Void
    ) {
        guard !isBusy else { return }
        savingID = taskID
        Task { @MainActor in
            defer { savingID = nil }
            do {
                let result = try await capability.useCase.planDeadline(
                    taskID: taskID, dueDate: dueDate, now: HomeReferenceClock.now
                )
                guard let id = result.receiptID, let text = result.receiptText else {
                    Haptic.fail.play()
                    failure(String(localized: "Task changed. Try again."))
                    await changed()
                    return
                }
                Haptic.commit.play()
                DurableReceiptStore.shared.add(.init(
                    id: id, source: .home, message: text, undoToken: DurableReceipt.encodeToken(taskID)
                ))
                await changed()
            } catch {
                Haptic.fail.play()
                failure(String(localized: "Couldn’t plan task. Try again."))
            }
        }
    }

    func undo(
        _ receipt: DurableReceipt, with capability: MoveTaskCapability,
        changed: @escaping @MainActor () async -> Void,
        outcome: @escaping @MainActor (DurableReceiptUndoOutcome) -> Void
    ) {
        guard !isBusy, let taskID = receipt.decodeToken(UUID.self) else { return }
        undoingID = receipt.id
        Task { @MainActor in
            defer { undoingID = nil }
            let store = DurableReceiptStore.shared
            do {
                let current = try await capability.useCase.canUndoDeadline(receiptID: receipt.id, taskID: taskID)
                let result = MoveResult(receiptID: receipt.id, receiptText: receipt.message, taskIDs: [taskID])
                let status = await store.undo(receipt.id, stillCurrent: { current }, perform: { await capability.undo(result) })
                if status == .failed { Haptic.fail.play() }
                outcome(status)
                if status == .undone || status == .changedSince { await changed() }
            } catch {
                // A failed read cannot prove the task is unchanged. Keep Undo.
                Haptic.fail.play()
                outcome(.failed)
            }
        }
    }
}

struct PlanDeadlineButton: View {
    let taskID: UUID
    let dueDate: Date
    let onChanged: @MainActor () async -> Void
    @Environment(\.moveTasks) private var moves
    @State private var error: String?
    private let action = DeadlinePlanAction.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                guard let moves else { return }
                error = nil
                action.plan(taskID: taskID, dueDate: dueDate, with: moves, changed: onChanged) { error = $0 }
            } label: {
                Text("Plan today")
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(action.savingID == taskID ? 0 : 1)
                    .overlay { if action.savingID == taskID { ProgressView() } }
            }
            .buttonStyle(.lifeBoardPrimaryCompact)
            .disabled(moves == nil || action.isBusy)
            .accessibilityIdentifier("deadline.plan.\(taskID.uuidString)")
            if let error {
                Text(error)
                    .lifeboardFont(.support)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .id(taskID)
    }
}

/// Independent of the task row so the last deadline can be undone too.
struct DeadlinePlanReceipt: View {
    let onChanged: @MainActor () async -> Void
    @Environment(\.moveTasks) private var moves
    @State private var feedback: ActionReceiptPresentation?
    private let action = DeadlinePlanAction.shared

    var body: some View {
        if let receipt = DeadlinePlanAction.receipt, let moves {
            ReceiptBar(
                ActionReceiptPresentation(id: receipt.id, message: receipt.message, detail: feedback?.message),
                undo: { undo(receipt, using: moves) },
                onDismiss: {
                    guard action.undoingID != receipt.id else { return }
                    DurableReceiptStore.shared.remove(receipt.id)
                    feedback = nil
                }
            )
            .disabled(action.isBusy)
            .id(receipt.id)
            .onChange(of: receipt.id) { _, _ in feedback = nil }
            .task(id: receipt.id) {
                try? await Task.sleep(for: .seconds(max(0, receipt.expiresAt.timeIntervalSinceNow)))
                guard !Task.isCancelled, action.undoingID != receipt.id else { return }
                DurableReceiptStore.shared.purgeExpired(source: .home)
            }
        } else if let feedback {
            ReceiptBar(feedback, onDismiss: { self.feedback = nil })
        }
    }

    private func undo(_ receipt: DurableReceipt, using moves: MoveTaskCapability) {
        feedback = nil
        action.undo(receipt, with: moves, changed: onChanged) { status in
            switch status {
            case .changedSince:
                feedback = .init(message: String(localized: "Task changed since"))
            case .failed:
                feedback = .init(message: String(localized: "Couldn’t undo. Try again."))
            case .expired, .undone:
                feedback = nil
            }
        }
    }
}

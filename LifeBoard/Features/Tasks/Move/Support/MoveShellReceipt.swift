import Foundation

extension AppRouter {
    /// The shell's receipt for a move made by a screen that is gone, or by no
    /// screen at all. Nothing shows when nothing moved.
    func showMove(_ result: MoveResult, using moves: MoveTaskUseCase) {
        guard result.receiptID != nil, let text = result.receiptText else { return }
        shellReceipt = ShellReceipt(message: text) {
            do {
                try await moves.undo(result)
                return true
            } catch {
                logError(event: "task_move_undo_unsaved", message: "Could not undo a task move", fields: ["error": String(describing: error)])
                return false
            }
        }
    }
}

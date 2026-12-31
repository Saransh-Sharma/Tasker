import SwiftUI

/// What a view needs to move tasks. The shell injects it, because files under
/// Features/ may not reach for the composition root.
struct MoveTaskCapability: Sendable {
    let useCase: MoveTaskUseCase
    /// Today's free windows, for "Later today". Empty hides that row.
    let freeWindows: @Sendable (_ now: Date) async -> [FreeWindow]

    /// For receipts: whether the undo was saved.
    func undo(_ result: MoveResult) async -> Bool {
        do {
            try await useCase.undo(result)
            return true
        } catch {
            logError(event: "task_move_undo_unsaved", message: "Could not undo a task move", fields: ["error": String(describing: error)])
            return false
        }
    }
}

extension EnvironmentValues {
    @Entry var moveTasks: MoveTaskCapability? = nil
}

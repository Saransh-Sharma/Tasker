import Foundation
import Observation

/// The task open beside the day. It outlives the pane: a window made too narrow
/// hides the editor, and one made wide again shows the same task.
@MainActor
@Observable
final class PlanPaneSelection {
    private(set) var taskID: UUID?
    /// Changes when the task may have been saved outside the editor, which
    /// reads it once and would write its older copy back over the change.
    private(set) var edition = 0
    @ObservationIgnored private var returnTaskID: UUID?
    @ObservationIgnored private var closesIfGone = false

    func open(_ id: UUID) {
        guard taskID != id else { return }
        taskID = id
        closesIfGone = false
    }

    /// Don't close a newly selected task when the previous editor finishes saving.
    func closeAfterSaving(_ id: UUID, save: @MainActor () async -> Bool) async -> Bool {
        guard taskID == id else { return false }
        let start = edition
        guard await save(), !Task.isCancelled, taskID == id, edition == start else { return false }
        close()
        return true
    }

    func close() {
        returnTaskID = taskID
        taskID = nil
        closesIfGone = false
    }

    /// The task just closed, once, for the list to put focus back on.
    func takeReturnTaskID() -> UUID? {
        defer { returnTaskID = nil }
        return returnTaskID
    }

    func reloadEditor() { edition += 1 }

    /// Plan itself changed something: a move, a drag, an Undo.
    func planDidChange(openTaskIDs: Set<UUID>) {
        guard let taskID else { return }
        guard openTaskIDs.contains(taskID) else { return close() }
        closesIfGone = true
        reloadEditor()
    }

    /// Closes on a task that Plan's change deleted or finished. One finished in
    /// the editor stays, so it can be reopened there.
    func tasksDidLoad(_ openTaskIDs: Set<UUID>) {
        guard closesIfGone, let taskID else { return }
        closesIfGone = false
        if openTaskIDs.contains(taskID) == false { close() }
    }
}

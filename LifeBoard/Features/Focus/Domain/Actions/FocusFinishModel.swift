import Foundation
import LifeBoardUI
import Observation

/// "30 min on Write spec": the one question a finished session asks.
struct FocusFinishQuestion: Equatable, Sendable {
    let taskID: UUID
    let sessionID: UUID
    let taskTitle: String
    let focusedDuration: TimeInterval

    var title: String {
        String(localized: "\(LifeBoardDuration.text(seconds: focusedDuration)) on \(taskTitle)")
    }

    /// Nil unless the session was finished, on a task that is still open.
    static func make(from receipt: FocusExecutionReceipt?, openTaskTitle: String?) -> FocusFinishQuestion? {
        guard let receipt, receipt.outcome == .completed,
              let taskID = receipt.taskID,
              let openTaskTitle, openTaskTitle.isEmpty == false else { return nil }
        return .init(taskID: taskID, sessionID: receipt.sessionID, taskTitle: openTaskTitle, focusedDuration: receipt.actualFocusedDuration)
    }
}

/// Is it done? Completes the task, or leaves it open, and can take it back.
@MainActor
@Observable
final class FocusFinishModel {
    enum Phase: Equatable {
        case asking
        case saving
        case markedDone
        case keptOpen
    }

    let question: FocusFinishQuestion
    private(set) var phase: Phase = .asking
    private(set) var errorMessage: String?
    private(set) var noteSaved = false
    @ObservationIgnored private let tasks: FocusTaskCapability
    /// Saves the note, or closes the session's reflection when it is nil.
    @ObservationIgnored private let saveNote: @MainActor (String?) async -> Bool

    init(
        question: FocusFinishQuestion,
        tasks: FocusTaskCapability,
        saveNote: @escaping @MainActor (String?) async -> Bool
    ) {
        self.question = question
        self.tasks = tasks
        self.saveNote = saveNote
    }

    var isAnswered: Bool { phase == .markedDone || phase == .keptOpen }

    @discardableResult
    func markDone(note: String = "") async -> Bool {
        await answer(note: note, as: .markedDone)
    }

    @discardableResult
    func keepOpen(note: String = "", showNextStep: Bool = false) async -> Bool {
        await answer(note: note, as: .keptOpen, showNextStep: showNextStep)
    }

    /// Reopens the task "Mark done" completed.
    func undo() async -> Bool {
        guard phase == .markedDone else { return false }
        phase = .saving
        let reopened = await tasks.setCompletion(taskID: question.taskID, to: false)
        phase = reopened ? .keptOpen : .markedDone
        return reopened
    }

    /// The note goes first: once the task is done there is no asking again.
    private func answer(note: String, as answer: Phase, showNextStep: Bool = false) async -> Bool {
        guard phase == .asking else { return false }
        phase = .saving
        errorMessage = nil
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        // Task completion can fail independently after the reflection saved.
        // Keep its answer editable only until that first successful save.
        if !noteSaved {
            guard await saveNote(note.isEmpty ? nil : note) else {
                return fail(String(localized: "Couldn’t save note. Try again."))
            }
            noteSaved = true
        }
        if answer == .markedDone, await tasks.setCompletion(taskID: question.taskID, to: true) == false {
            return fail(String(localized: "Couldn’t complete task. Try again."))
        }
        FocusReturn.remember(taskID: question.taskID,
                             sessionID: showNextStep && answer == .keptOpen && !note.isEmpty ? question.sessionID : nil)
        phase = answer
        return true
    }

    private func fail(_ message: String) -> Bool {
        errorMessage = message
        phase = .asking
        return false
    }
}

/// Only IDs live outside the focus record. An ordinary reflection, even a
/// newer one, never becomes a next step unless the user opts in when keeping the task open.
enum FocusReturn {
    static func key(_ taskID: UUID) -> String { "focus.resume." + taskID.uuidString }

    static func remember(taskID: UUID, sessionID: UUID?) {
        UserDefaults.standard.set(sessionID?.uuidString, forKey: key(taskID))
    }

    static func step(in session: FocusSessionV2, for taskID: UUID, marked: UUID) -> String? {
        guard session.taskID == taskID, session.id == marked, session.state == .ended,
              session.outcome == .completed, session.endedAt != nil,
              let step = session.reflection?.trimmingCharacters(in: .whitespacesAndNewlines),
              !step.isEmpty else { return nil }
        return step
    }
}

import SwiftUI

/// The full task editor, opened on a capture.
///
/// It knows which capture it is editing, so saving files that capture instead
/// of leaving it in the Inbox beside a second copy. Cancelling writes nothing:
/// the capture itself is the draft.
struct InboxCaptureEditorSheet: View {
    let item: InboxItem
    let store: InboxStore
    @StateObject private var viewModel: AddTaskViewModel

    init(item: InboxItem, store: InboxStore, makeTaskEditor: @escaping @MainActor () -> AddTaskViewModel) {
        self.item = item
        self.store = store
        _viewModel = StateObject(wrappedValue: Self.seed(makeTaskEditor(), with: item))
    }

    var body: some View {
        AddTaskSheetView(viewModel: viewModel, onTaskCreated: { taskID in
            let summary = InboxFilingReceipt.message(planned: viewModel.plannedDate, due: viewModel.dueDate)
            let observation = viewModel.savedObservation
            Task { await store.consumeCapture(item, intoTask: taskID, summary: summary, observation: observation) }
        })
    }

    /// Fills the fields the way the composer does, reading relative days from
    /// when the capture was made.
    @MainActor
    private static func seed(_ viewModel: AddTaskViewModel, with item: InboxItem) -> AddTaskViewModel {
        let parsed = TaskCaptureParser.parse(item.title, now: item.capturedAt)
        viewModel.applyCaptureSeed(parsed, rawText: item.title)
        if let notes = item.notes { viewModel.taskDetails = notes }
        // A deadline already gone by would block saving, so that day becomes a
        // plan the person can see and move.
        if let deadline = parsed.deadline, deadline < Calendar.current.startOfDay(for: Date()) {
            viewModel.dueDate = nil
            viewModel.setAnytime(on: parsed.plannedDay ?? deadline)
        }
        return viewModel
    }
}

/// What the Inbox says once a capture is filed: "Filed · Tomorrow".
enum InboxFilingReceipt {
    static func message(
        planned: Date?,
        due: Date?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        if let planned {
            return String(localized: "Filed · \(PlanReceipt.dayName(planned, now: now, calendar: calendar))")
        }
        if let due {
            return String(localized: "Filed · Due \(PlanReceipt.dayName(due, now: now, calendar: calendar))")
        }
        return String(localized: "Filed")
    }
}

extension PlanFeatureDependencies {
    /// A task editor over the repositories Plan already holds.
    @MainActor
    func makeInboxTaskEditor() -> AddTaskViewModel {
        AddTaskViewModel(
            manageProjectsUseCase: ManageProjectsUseCase(projectRepository: projectRepository),
            createTaskDefinitionUseCase: CreateTaskDefinitionUseCase(
                repository: taskDefinitionRepository,
                taskTagLinkRepository: taskTagLinkRepository,
                taskDependencyRepository: taskDependencyRepository
            ),
            manageLifeAreasUseCase: lifeAreaRepository.map { ManageLifeAreasUseCase(repository: $0) },
            manageSectionsUseCase: sectionRepository.map { ManageSectionsUseCase(repository: $0) },
            manageTagsUseCase: ManageTagsUseCase(repository: tagRepository),
            aiSuggestionService: AISuggestionService.shared,
            onReminderSaved: { NotificationCenter.default.post(name: .lifeboardReminderSaved, object: nil) }
        )
    }
}

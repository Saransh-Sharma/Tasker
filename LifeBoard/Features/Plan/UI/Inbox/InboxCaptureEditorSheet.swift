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
            Task { await store.consumeCapture(item, intoTask: taskID, summary: summary) }
        })
    }

    /// Fills the fields the way the composer does, reading relative days from
    /// when the capture was made.
    @MainActor
    private static func seed(_ viewModel: AddTaskViewModel, with item: InboxItem) -> AddTaskViewModel {
        let parsed = TaskCaptureParser.parse(item.title, now: item.capturedAt)
        viewModel.applyCaptureSeed(parsed, rawText: item.title)
        // A deadline already gone by would block saving, so that day stays a
        // plan the person can see and move.
        if let date = parsed.dueDate,
           date >= Calendar.current.startOfDay(for: Date()),
           InboxCaptureDayRule.saysDeadline(item.title) {
            viewModel.setAnytime(on: nil)
            viewModel.dueDate = date
            viewModel.taskName = InboxCaptureDayRule.withoutDeadlineWord(viewModel.taskName)
        }
        return viewModel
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

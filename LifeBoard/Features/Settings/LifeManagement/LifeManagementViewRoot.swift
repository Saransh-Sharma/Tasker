import SwiftUI
import UIKit

struct LifeManagementView: View {
    @Environment(\.habitViewModelFactory) private var habitViewModelFactory


    @StateObject var viewModel: LifeManagementViewModel

    @StateObject var habitComposerViewModel = HabitComposerViewModels.makeNew()

    @State var habitComposerPresented = false

    @State var selectedHabitRow: HabitLibraryRow?

    /// A pause with an end is kept with the days off, so a row alone cannot say it.
    @State var habitPauses: [UUID: HabitPauseState] = [:]

    @Environment(\.habitTimeOff) var habitTimeOff

    @Environment(\.lifeboardLayoutClass) var layoutClass

    @Environment(\.accessibilityReduceMotion) var accessibilityReduceMotion

    init(viewModel: LifeManagementViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    var body: some View {
        screen.onReceive(NotificationCenter.default.publisher(for: .homeHabitMutation)) { _ in
            Task { await loadHabitPauses() }
        }
    }

    private var screen: some View {
        Group {
            if layoutClass.isPad {
                splitBrowser
            } else {
                compactBrowser
            }
        }
        .background { FeatureScenicCanvas(.setupChecklist) }
        .navigationTitle("Life management")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("settings.lifeManagement.view")
        .searchable(text: $viewModel.searchQuery, prompt: "Search")
        .toolbar { toolbarContent }
        .overlay {
            if viewModel.isLoading && hasTreeContent == false {
                ProgressView("Loading…")
                    .font(.lifeboard(.body))
                    .padding(.horizontal, spacing.s16)
                    .padding(.vertical, spacing.s12)
                    .background(
                        Color.lifeboard.surfacePrimary,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
            }
        }
        .safeAreaInset(edge: .bottom) {
            if viewModel.isMutating {
                mutationPill
            }
        }
        .lifeboardSnackbar($viewModel.snackbar)
        .task {
            viewModel.loadIfNeeded()
            await loadHabitPauses()
        }
        .refreshable {
            viewModel.reload()
        }
        .fullScreenCover(item: compactComposerRoute) { route in
            composerDestination(for: route, containerMode: .sheet)
        }
        .sheet(item: regularComposerRoute) { route in
            composerDestination(for: route, containerMode: .inspector)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
                .presentationBackground(Color.lifeboard(.bgElevated))
                .interactiveDismissDisabled(viewModel.isMutating)
        }
        .sheet(item: $viewModel.moveProjectDraft) { draft in
            ProjectMoveSheet(
                draft: draft,
                targets: viewModel.availableAreaTargets(excluding: viewModel.projectRow(for: draft.projectID)?.lifeArea?.id),
                isSaving: viewModel.isMutating,
                onSave: { updatedDraft in
                    viewModel.moveProjectDraft = updatedDraft
                    viewModel.moveProjectFromDraft()
                },
                onCancel: {
                    viewModel.dismissMoveProjectDraft()
                }
            )
        }
        .sheet(item: $viewModel.deleteAreaDraft) { draft in
            DeleteAreaSheet(
                draft: draft,
                targets: viewModel.availableAreaTargets(excluding: draft.areaID),
                isSaving: viewModel.isMutating,
                onSave: { updatedDraft in
                    viewModel.deleteAreaDraft = updatedDraft
                    viewModel.confirmDeleteArea()
                },
                onCancel: {
                    viewModel.dismissDeleteAreaDraft()
                }
            )
        }
        .sheet(item: $viewModel.deleteProjectDraft) { draft in
            DeleteProjectSheet(
                draft: draft,
                targets: viewModel.availableProjectDeleteTargets(excluding: draft.projectID),
                isSaving: viewModel.isMutating,
                onSave: { updatedDraft in
                    viewModel.deleteProjectDraft = updatedDraft
                    viewModel.confirmDeleteProject()
                },
                onCancel: {
                    viewModel.dismissDeleteProjectDraft()
                }
            )
        }
        .confirmationDialog(
            "Delete habit permanently?",
            isPresented: Binding(
                get: { viewModel.deleteHabitDraft != nil },
                set: { if !$0 { viewModel.dismissDeleteHabitDraft() } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete permanently", role: .destructive) {
                viewModel.confirmDeleteHabit()
            }
            Button("Cancel", role: .cancel) {
                viewModel.dismissDeleteHabitDraft()
            }
        } message: {
            Text("This deletes the habit and its history.")
        }
        .sheet(isPresented: $habitComposerPresented) {
            habitComposerSheet
        }
        .sheet(item: $selectedHabitRow) { row in
            HabitDetailScreen(
                viewModel: habitViewModelFactory.makeHabitDetailViewModel(row: row),
                onMutation: {
                    viewModel.reload()
                }
            )
        }
    }
}

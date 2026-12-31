import LifeBoardDomain
import SwiftUI

/// What the shell hands every screen below it, built from stores the scene
/// already holds. Files under Features/ may not reach for the composition root,
/// so each reads its capability from the environment instead.
///
/// One place, so a sheet or a chat ritual gets the same set as the tab it
/// opened from.
@MainActor
struct SceneCapabilities {
    let coordinator: UseCaseCoordinator
    let planning: CoreDataPlanningRepository
    let tasks: any TaskDefinitionRepositoryProtocol
    let moods: any PhaseIIRepository
    let focusCommands: FocusSessionCommands?
    let friction: (any FrictionFindingRepositoryProtocol)?

    fileprivate var weeklyFlow: WeeklyFlowCapability {
        WeeklyFlowCapability(repository: StoredWeeklyFlowRepository(
            coordinator: coordinator, planning: planning, moods: moods, friction: friction
        ))
    }
}

extension View {
    func sceneCapabilities(_ scene: SceneCapabilities) -> some View {
        environment(\.moveTasks, MoveTaskCapability(container: scene.planning.container, planning: scene.planning))
            .environment(\.makeItFit, MakeItFitCapability(planning: scene.planning))
            .environment(\.focusQuickStart, scene.focusCommands.map { FocusQuickStart(commands: $0) })
            .environment(\.habitRunReader, scene.coordinator.recomputeHabitStreaks.runReader)
            .environment(\.finishedTaskReader, TaskCompletionDayReader(tasks: scene.tasks))
            .environment(\.resumeFocusSession, { [planning = scene.planning] id in
                try? await planning.session(id: id)
            })
            .environment(\.focusTasks, FocusTaskCapability(completeTask: scene.coordinator.completeTaskDefinition, tasks: scene.tasks))
            .environment(\.weeklyFlow, scene.weeklyFlow)
            .environment(\.canOfferCalendar, {
                let snapshot = scene.coordinator.calendarIntegrationService.snapshot
                return snapshot.authorizationStatus == .notDetermined && snapshot.selectedCalendarIDs.isEmpty
            })
            .environment(\.briefingSource, BriefingSource(
                coordinator: scene.coordinator, planning: scene.planning, moods: scene.moods, friction: scene.friction
            ))
            .environment(\.search, SearchCapability { SearchLiveSources.service(coordinator: scene.coordinator, container: scene.planning.container, records: scene.moods) })
            .environment(\.habitDaysOffWriter, HabitDaysOffWriter(repository: CoreDataTrackFoundationRepository(container: scene.planning.container)))
            .environment(\.habitTimeOff, HabitTimeOffStore(habits: scene.coordinator.recomputeHabitStreaks.habitRepository, daysOff: HabitDaysOffWriter(repository: CoreDataTrackFoundationRepository(container: scene.planning.container)), pauseHabit: scene.coordinator.pauseHabit, recount: scene.coordinator.recomputeHabitStreaks))
    }
}

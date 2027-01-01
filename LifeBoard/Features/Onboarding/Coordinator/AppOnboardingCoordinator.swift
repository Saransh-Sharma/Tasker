import SwiftUI
import UIKit
import Combine
import CoreHaptics
import AVFoundation
import Network
import MLXLMCommon

@MainActor
final class AppOnboardingCoordinator: NSObject {
    weak var hostAdapter: (UIViewController & AppOnboardingHostAdapter)?


    let presentationDependencyContainer: CompositionRoot

    let guidanceModel: HomeOnboardingGuidanceModel

    let stateStore: AppOnboardingStateStore

    let eligibilityService: OnboardingEligibilityService

    let notificationCenter: NotificationCenter

    let feedbackController = OnboardingFeedbackController()

    var onboardingHost: UIHostingController<AnyView>?

    var hasEvaluatedLaunch = false

    var presentationQueue = OnboardingPresentationQueue()

    var pendingPresentationWasBlocked = false

    let evaAppManager = AppManager()

    /// One commit path for both journeys.
    ///
    /// v5 and v6 ask different questions, but they write the same canonical
    /// records — areas, working hours, Home layout, profile, first capture,
    /// completion — and a second implementation of that sequence would be the
    /// one that eventually loses somebody's first task. The v6 model projects
    /// its draft onto `LifeMapDraft` through `LifeWeaveCommitBridge` rather than
    /// forking this.
    lazy var commitCoordinator: LifeMapCommitCoordinator = {
        LifeMapCommitCoordinator(
            dependencies: .init(
                fetchLifeAreas: { [weak self] in
                    guard let self else { return [] }
                    return try await self.presentationDependencyContainer.coordinator.lifeAreaRepository.fetchAllAsync()
                },
                createLifeArea: { [weak self] template in
                    guard let self else {
                        return LifeArea(name: template.name, color: template.colorHex, icon: template.icon)
                    }
                    return try await self.presentationDependencyContainer.coordinator.manageLifeAreas.createAsync(
                        name: template.name,
                        color: template.colorHex,
                        icon: template.icon
                    )
                },
                updateLifeArea: { [weak self] area in
                    guard let self else { return area }
                    return try await self.presentationDependencyContainer.coordinator.lifeAreaRepository.updateAsync(area)
                },
                fetchTask: { [weak self] id in
                    guard let self else { return nil }
                    return try await self.presentationDependencyContainer.coordinator.taskDefinitionRepository.fetchTaskDefinitionAsync(id: id)
                },
                createTask: { [weak self] request in
                    guard let self else { return request.toTaskDefinition(projectName: request.projectName) }
                    return try await self.presentationDependencyContainer.coordinator.createTaskDefinition.executeAsync(
                        request: request,
                        scheduleIsIndependent: true
                    )
                },
                appendJournalEntry: { id, text in
                    guard let container = await MainActor.run(body: {
                        (UIApplication.shared.delegate as? AppDelegate)?.persistentContainer
                    }) else { throw OnboardingJournalEntry.StoreUnavailable() }
                    try await OnboardingJournalEntry.append(
                        id: id,
                        text: text,
                        to: CoreDataLifeBoardPhaseIIRepository(container: container)
                    )
                },
                saveWorkingHours: { profile in
                    guard let container = await MainActor.run(body: {
                        (UIApplication.shared.delegate as? AppDelegate)?.persistentContainer
                    }) else { return }
                    try await CoreDataPlanningRepository(container: container).saveWorkingHoursProfile(profile)
                },
                fetchHomeLayout: {
                    guard let container = await MainActor.run(body: {
                        (UIApplication.shared.delegate as? AppDelegate)?.persistentContainer
                    }) else { return nil }
                    return try await CoreDataDashboardLayoutRepository(container: container).fetchHome()
                },
                saveHomeLayout: { layout in
                    guard let container = await MainActor.run(body: {
                        (UIApplication.shared.delegate as? AppDelegate)?.persistentContainer
                    }) else { return }
                    try await CoreDataDashboardLayoutRepository(container: container).saveHome(layout)
                }
            ),
            stateStore: stateStore
        )
    }()

    /// The v6 journey. Same commit path, same power-up services, same merge-mode
    /// preseed — only the questions and the map differ.
    lazy var lifeWeaveModel: LifeWeaveOnboardingModel = makeLifeWeaveModel()

    private func makeLifeWeaveModel() -> LifeWeaveOnboardingModel {
        LifeWeaveOnboardingModel(
            stateStore: stateStore,
            commitCoordinator: commitCoordinator,
            feedback: feedbackController,
            existingLifeAreas: { [weak self] in
                guard let self else { return [] }
                return try await self.presentationDependencyContainer.coordinator.lifeAreaRepository.fetchAllAsync()
            },
            powerUps: Self.makePowerUpDependencies(
                calendarService: presentationDependencyContainer.coordinator.calendarIntegrationService,
                appManager: evaAppManager
            ),
            habitWriter: LifeWeaveHabitWriter(
                create: { [presentationDependencyContainer] request in
                    _ = try await presentationDependencyContainer.coordinator.createHabit.executeAsync(request: request)
                },
                delete: { [presentationDependencyContainer] id in
                    try await withCheckedThrowingContinuation { continuation in
                        presentationDependencyContainer.coordinator.deleteHabit.execute(id: id) { result in
                            continuation.resume(with: result)
                        }
                    }
                }
            )
        )
    }

    /// The real services behind the power-up chain.
    ///
    /// Calendar deliberately uses `requestAccessAsync()` rather than
    /// `PermissionPrimingCoordinator.performRequest`: the coordinator's calendar
    /// seam is `() -> Void`, so the grant outcome it reports is no outcome at
    /// all. Health passes `enableWriteBack: false` — onboarding asks about
    /// reading and writing as two separate questions.
    /// Waits for the calendar refresh to settle, with a ceiling.
    ///
    /// Bounded rather than open-ended: a slow or failing EventKit fetch must
    /// leave the user on a step that says "no calendars" and lets them continue,
    /// never on one that hangs.
    @MainActor
    private static func awaitLoadedCalendars(
        from service: CalendarIntegrationService,
        timeout: TimeInterval = 3
    ) async -> [CalendarSourceSnapshot] {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if service.snapshot.availableCalendars.isEmpty == false {
                return service.snapshot.availableCalendars
            }
            if service.snapshot.isLoading == false, service.snapshot.errorMessage != nil { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return service.snapshot.availableCalendars
    }

    @MainActor
    private static func makePowerUpDependencies(
        calendarService: CalendarIntegrationService,
        appManager: AppManager
    ) -> LifeMapPowerUpDependencies {
        LifeMapPowerUpDependencies(
            offlineEvaReady: {
                guard let selected = appManager.currentModelName else { return false }
                return appManager.installedModels.contains(selected)
            },
            requestCalendarAccess: { await calendarService.requestAccessAsync() },
            availableCalendars: {
                // `availableCalendars` is populated asynchronously, inside
                // `refreshContext`'s `fetchCalendars` callback — reading the
                // snapshot straight after `refreshAuthorizationStatus()` returns
                // the pre-grant value, which is empty, and the step then says
                // "No calendars found" on a device that has several.
                calendarService.refreshAuthorizationStatus()
                calendarService.refreshContext(reason: "onboarding_calendar_step")
                return await Self.awaitLoadedCalendars(from: calendarService)
            },
            calendarAuthorizationStatus: {
                calendarService.refreshAuthorizationStatus()
                return calendarService.snapshot.authorizationStatus
            },
            updateSelectedCalendarIDs: { ids in
                calendarService.updateSelectedCalendarIDs(ids)
            },
            upcomingEventCount: {
                calendarService.snapshot.selectedCalendarIDs.isEmpty
                    ? nil : calendarService.snapshot.eventsInRange.count
            },
            notificationStatus: {
                guard let service = CompositionRoot.shared.notificationService else { return nil }
                return await service.fetchAuthorizationStatusAsync()
            },
            requestNotificationAccess: {
                guard let service = CompositionRoot.shared.notificationService else { return false }
                PermissionPromptState.recordRequested(.notifications)
                return await service.requestPermissionAsync()
            },
            // `false` routes to the genuinely read-only request rather than to
            // `connect(enableWriteBack: false)`. The latter skipped the ledger
            // preference but still handed Apple the full writable set, so the
            // system sheet asked for write access the primer had just promised
            // not to want.
            connectHealth: { domains, enableWriteBack in
                let store = HealthCoordinator.shared.connectionStore
                if enableWriteBack {
                    await store.connect(domains: domains, enableWriteBack: true)
                } else {
                    await store.connectReadOnly(domains: domains)
                }
            },
            setHealthWriteEnabled: { enabled, domain in
                await HealthCoordinator.shared.connectionStore.setWriteEnabled(enabled, for: domain)
            }
        )
    }


    init?(
        hostAdapter: UIViewController & AppOnboardingHostAdapter,
        presentationDependencyContainer: CompositionRoot?,
        guidanceModel: HomeOnboardingGuidanceModel,
        stateStore: AppOnboardingStateStore = .shared,
        notificationCenter: NotificationCenter = .default
    ) {
        guard let presentationDependencyContainer else { return nil }
        guard presentationDependencyContainer.isConfiguredForRuntime else { return nil }
        self.hostAdapter = hostAdapter
        self.presentationDependencyContainer = presentationDependencyContainer
        self.guidanceModel = guidanceModel
        self.stateStore = stateStore
        self.notificationCenter = notificationCenter
        self.eligibilityService = OnboardingEligibilityService(
            stateStore: stateStore,
            lifeAreaRepository: presentationDependencyContainer.coordinator.lifeAreaRepository,
            projectRepository: presentationDependencyContainer.coordinator.projectRepository,
            taskRepository: presentationDependencyContainer.coordinator.taskDefinitionRepository
        )
        super.init()
    }
}

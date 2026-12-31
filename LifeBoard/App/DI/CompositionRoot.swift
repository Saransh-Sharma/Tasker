//
//  CompositionRoot.swift
//  LifeBoard
//
//  Enhanced dependency injection container for Clean Architecture
//

import Foundation
import CoreData
import UIKit
@preconcurrency import Combine

enum AppStoreScreenshotTestConfiguration {
    private static let fixedNowEnvironmentKey = "LIFEBOARD_SCREENSHOT_FIXED_NOW"

    static var referenceDate: Date {
        guard let value = ProcessInfo.processInfo.environment[fixedNowEnvironmentKey],
              let date = ISO8601DateFormatter().date(from: value) else {
            return Date()
        }
        return date
    }
}

private final class UserDefaultsWriteProxy: @unchecked Sendable {
    private let defaults: UserDefaults

    init(_ defaults: UserDefaults) {
        self.defaults = defaults
    }

    func set(_ value: Bool, forKey key: String) {
        defaults.set(value, forKey: key)
    }
}

/// Enhanced dependency container supporting Clean Architecture
public final class CompositionRoot: @unchecked Sendable {
    private enum HabitRuntimeBootstrapRepair {
        /// v2 also restores deleted habit days and recounts every streak with
        /// the shared rule.
        static let repairKey = "lifeboard.habit.runtime.bootstrap_repair.v2"
    }

    // MARK: - Singleton

    public static let shared = CompositionRoot()

    @MainActor private final class MaintenanceReference {
        weak var service: FoundationDomainMaintenance?
        init(_ service: FoundationDomainMaintenance) { self.service = service }
    }

    // Scenes own the service. The lookup preserves sharing without retaining a
    // retired persistence container after its final owner is released.
    @MainActor private var domainMaintenanceByContainer: [ObjectIdentifier: MaintenanceReference] = [:]

    @MainActor func domainMaintenance(container: NSPersistentContainer,
        planning: CoreDataPlanningRepository, track: CoreDataTrackFoundationRepository,
        phaseII: any PhaseIIRepository, focusCommands: FocusSessionCommands?) -> FoundationDomainMaintenance {
        let key = ObjectIdentifier(container.persistentStoreCoordinator)
        domainMaintenanceByContainer = domainMaintenanceByContainer.filter { $0.value.service != nil }
        if let service = domainMaintenanceByContainer[key]?.service { return service }
        let service = FoundationDomainMaintenance(container: container, planning: planning,
            track: track, phaseII: phaseII, focusCommands: focusCommands)
        domainMaintenanceByContainer[key] = MaintenanceReference(service)
        return service
    }

    // MARK: - Core Dependencies

    public private(set) var persistenceConfigured = false
    private var repositoryBundle: LifeBoardRepositoryBundle?

    // MARK: - Repositories (State Management Layer)

    public private(set) var projectRepository: ProjectRepositoryProtocol!
    public private(set) var taskDefinitionRepository: TaskDefinitionRepositoryProtocol?
    public private(set) var taskReadModelRepository: TaskReadModelRepositoryProtocol?
    public private(set) var taskTagLinkRepository: TaskTagLinkRepositoryProtocol?
    public private(set) var taskDependencyRepository: TaskDependencyRepositoryProtocol?
    public private(set) var lifeAreaRepository: LifeAreaRepositoryProtocol?
    public private(set) var sectionRepository: SectionRepositoryProtocol?
    public private(set) var tagRepository: TagRepositoryProtocol?
    public private(set) var habitRepository: HabitRepositoryProtocol?
    public private(set) var habitRuntimeReadRepository: HabitRuntimeReadRepositoryProtocol?
    public private(set) var scheduleRepository: ScheduleRepositoryProtocol?
    public private(set) var occurrenceRepository: OccurrenceRepositoryProtocol?
    public private(set) var reminderRepository: ReminderRepositoryProtocol?
    public private(set) var weeklyPlanRepository: WeeklyPlanRepositoryProtocol?
    public private(set) var weeklyOutcomeRepository: WeeklyOutcomeRepositoryProtocol?
    public private(set) var weeklyReviewRepository: WeeklyReviewRepositoryProtocol?
    public private(set) var weeklyReviewMutationRepository: WeeklyReviewMutationRepositoryProtocol?
    public private(set) var weeklyReviewDraftStore: WeeklyReviewDraftStoreProtocol?
    public private(set) var reflectionNoteRepository: ReflectionNoteRepositoryProtocol?
    public private(set) var frictionFindingRepository: FrictionFindingRepositoryProtocol?
    public private(set) var gamificationRepository: GamificationRepositoryProtocol?
    public private(set) var assistantActionRepository: AssistantActionRepositoryProtocol?
    public private(set) var externalSyncRepository: ExternalSyncRepositoryProtocol?
    public private(set) var tombstoneRepository: TombstoneRepositoryProtocol?

    // MARK: - Use Cases
    
    public private(set) var useCaseCoordinator: UseCaseCoordinator!
    public private(set) var v3RuntimeReady: Bool = false
    public private(set) var v3RuntimeFailureReason: String?

    // MARK: - Services
    
    private(set) var cacheService: CacheServiceProtocol!

    // The view-model caches. Stored, so they cannot live in the
    // `CompositionRoot+ViewModels` extension that uses them.
    var _homeViewModel: HomeViewModel?
    var _addTaskViewModel: AddTaskViewModel?
    var _addHabitViewModel: AddHabitViewModel?
    var _projectManagementViewModel: ProjectManagementViewModel?
    var _lifeManagementViewModel: LifeManagementViewModel?
    var _projectSelectionViewModel: ProjectSelectionViewModel?
    var _habitLibraryViewModel: HabitLibraryViewModel?
    private(set) var schedulingEngine: SchedulingEngineProtocol?
    private(set) var notificationService: NotificationServiceProtocol?
    private(set) var remindersProvider: AppleRemindersRepositoryProtocol?
    private(set) var calendarEventsProvider: CalendarEventsRepositoryProtocol?
    
    // MARK: - Initialization
    
    /// Initializes a new instance.
    private init() {}
    
    // MARK: - Configuration
    
    /// Configure App composition from the Persistence-owned repository graph.
    @MainActor
    func configure(
        with repositories: LifeBoardRepositoryBundle,
        habitPolicies: RecomputeHabitStreaksUseCase.PolicyReader? = nil
    ) {
        logDebug("🔧 CompositionRoot: Starting configuration...")

        self.repositoryBundle = repositories
        self.persistenceConfigured = false
        self.v3RuntimeReady = false
        self.v3RuntimeFailureReason = nil
        
        self.cacheService = repositories.cache
        self.projectRepository = repositories.project
        self.taskDefinitionRepository = repositories.taskDefinition
        self.taskReadModelRepository = repositories.taskReadModel
        self.taskTagLinkRepository = repositories.taskTagLink
        self.taskDependencyRepository = repositories.taskDependency
        self.lifeAreaRepository = repositories.lifeArea
        self.sectionRepository = repositories.section
        self.tagRepository = repositories.tag
        self.habitRepository = repositories.habit
        self.habitRuntimeReadRepository = repositories.habitRuntimeRead
        self.scheduleRepository = repositories.schedule
        self.occurrenceRepository = repositories.occurrence
        self.reminderRepository = repositories.reminder
        self.weeklyPlanRepository = repositories.weeklyPlan
        self.weeklyOutcomeRepository = repositories.weeklyOutcome
        self.weeklyReviewRepository = repositories.weeklyReview
        self.weeklyReviewMutationRepository = repositories.weeklyReviewMutation
        self.weeklyReviewDraftStore = repositories.weeklyReviewDraftStore
        self.reflectionNoteRepository = repositories.reflectionNote
        self.frictionFindingRepository = repositories.frictionFinding
        self.gamificationRepository = repositories.gamification
        self.assistantActionRepository = repositories.assistantAction
        self.externalSyncRepository = repositories.externalSync
        self.tombstoneRepository = repositories.tombstone
        self.schedulingEngine = repositories.schedulingEngine

        LegacyDailyReflectionImporter(repository: repositories.reflectionNote).migrate { result in
            switch result {
            case .success(let report):
                guard report.alreadyCompleted == false else { return }
                logInfo(
                    event: "legacy_daily_reflection_migration_completed",
                    message: "Imported legacy Daily Reflection text into canonical reflection notes",
                    fields: ["imported_count": String(report.importedTextCount)]
                )
            case .failure(let error):
                logWarning(
                    event: "legacy_daily_reflection_migration_failed",
                    message: "Legacy Daily Reflection text remains available for a later retry",
                    fields: ["error": error.localizedDescription]
                )
            }
        }
        self.notificationService = LocalNotificationService()
        self.remindersProvider = EventKitAppleRemindersRepository()
        if let calendarMode = calendarUITestMode() {
            UserDefaultsCalendarAccessAttemptStore.shared.reset()
            if calendarMode == .deniedAfterAttempt {
                UserDefaultsCalendarAccessAttemptStore.shared.recordFullAccessAttempt(
                    CalendarAccessAttemptRecord(
                        source: "ui_test_seed",
                        statusBefore: .denied,
                        statusAfter: .denied,
                        outcome: .denied,
                        appVersion: UserDefaultsCalendarAccessAttemptStore.defaultAppVersion()
                    )
                )
            }
            self.calendarEventsProvider = UITestCalendarEventsRepository(mode: calendarMode)
            applyCalendarUITestWorkspaceDefaults(mode: calendarMode)
        } else {
            self.calendarEventsProvider = EventKitCalendarEventsRepository()
        }

        guard let taskDefinitionRepository,
              let taskReadModelRepository,
              let taskTagLinkRepository,
              let taskDependencyRepository,
              let lifeAreaRepository,
              let sectionRepository,
              let tagRepository,
              let habitRepository,
              let habitRuntimeReadRepository = self.habitRuntimeReadRepository,
              let scheduleRepository,
              let schedulingEngine,
              let occurrenceRepository,
              let tombstoneRepository,
              let reminderRepository,
              let weeklyPlanRepository,
              let weeklyOutcomeRepository,
              let weeklyReviewRepository,
              let weeklyReviewMutationRepository,
              let weeklyReviewDraftStore,
              let reflectionNoteRepository,
              let gamificationRepository,
              let assistantActionRepository,
              let externalSyncRepository else {
            v3RuntimeReady = false
            v3RuntimeFailureReason = "Missing required V3 repository dependencies during container configuration"
            logError(
                event: "v3_runtime_not_ready",
                message: "Enhanced dependency container failed to construct required dependencies"
            )
            return
        }

        let v2Dependencies = UseCaseCoordinator.V2Dependencies(
            projectRepository: projectRepository,
            lifeAreaRepository: lifeAreaRepository,
            sectionRepository: sectionRepository,
            tagRepository: tagRepository,
            taskDefinitionRepository: taskDefinitionRepository,
            taskTagLinkRepository: taskTagLinkRepository,
            taskDependencyRepository: taskDependencyRepository,
            habitRepository: habitRepository,
            habitRuntimeReadRepository: habitRuntimeReadRepository,
            scheduleRepository: scheduleRepository,
            scheduleEngine: schedulingEngine,
            occurrenceRepository: occurrenceRepository,
            tombstoneRepository: tombstoneRepository,
            reminderRepository: reminderRepository,
            weeklyPlanRepository: weeklyPlanRepository,
            weeklyOutcomeRepository: weeklyOutcomeRepository,
            weeklyReviewRepository: weeklyReviewRepository,
            weeklyReviewMutationRepository: weeklyReviewMutationRepository,
            weeklyReviewDraftStore: weeklyReviewDraftStore,
            reflectionNoteRepository: reflectionNoteRepository,
            frictionFindingRepository: frictionFindingRepository,
            gamificationRepository: gamificationRepository,
            assistantActionRepository: assistantActionRepository,
            externalSyncRepository: externalSyncRepository,
            remindersProvider: remindersProvider,
            calendarEventsProvider: calendarEventsProvider,
            habitPolicies: habitPolicies
        )

        // Initialize UseCaseCoordinator
        self.useCaseCoordinator = UseCaseCoordinator(
            taskReadModelRepository: taskReadModelRepository,
            projectRepository: projectRepository,
            cacheService: cacheService,
            notificationService: notificationService,
            v2Dependencies: v2Dependencies
        )

        performHabitRuntimeBootstrapRepairIfNeeded()

        evaluateV3RuntimeReadiness()
        persistenceConfigured = v3RuntimeReady

        logDebug("✅ CompositionRoot: Configuration completed")
    }

    private func calendarUITestMode() -> UITestCalendarMode? {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-LIFEBOARD_TEST_CALENDAR_STUB") else {
            return nil
        }
        guard let modeArgument = arguments.first(where: { $0.hasPrefix("-LIFEBOARD_TEST_CALENDAR_MODE:") }) else {
            return .active
        }
        let rawMode = String(modeArgument.split(separator: ":", maxSplits: 1).last ?? "")
        return UITestCalendarMode(rawValue: rawMode) ?? .active
    }

    private func applyCalendarUITestWorkspaceDefaults(mode: UITestCalendarMode) {
        WorkspacePreferencesStore.shared.update { preferences in
            preferences.includeDeclinedCalendarEvents = false
            preferences.includeCanceledCalendarEvents = false
            preferences.includeAllDayInAgenda = true
            preferences.includeAllDayInBusyStrip = false
            preferences.showCalendarEventsInTimeline = mode == .active

            switch mode {
            case .permission, .writeOnly, .denied, .deniedAfterAttempt, .noCalendars:
                preferences.selectedCalendarIDs = []
            case .active, .allDayOnly, .empty, .error:
                preferences.selectedCalendarIDs = ["work"]
            }
        }
    }

    private func performHabitRuntimeBootstrapRepairIfNeeded() {
        let defaults = UserDefaults.standard
        let defaultsWriter = UserDefaultsWriteProxy(defaults)
        guard defaults.bool(forKey: HabitRuntimeBootstrapRepair.repairKey) == false else {
            return
        }

        useCaseCoordinator.maintainHabitRuntime.execute(anchorDate: Date()) { [weak self] maintainResult in
            switch maintainResult {
            case .failure(let error):
                logWarning(
                    event: "habit_runtime_bootstrap_maintain_failed",
                    message: "Failed one-time habit runtime maintenance during startup",
                    fields: ["error": error.localizedDescription]
                )
            case .success:
                guard let self, let coordinator = self.useCaseCoordinator, let habitRepository, let scheduleRepository,
                      let occurrenceRepository, let gamificationRepository else { return }
                let restoreHistory = RestoreHabitHistoryUseCase(
                    habitRepository: habitRepository,
                    scheduleRepository: scheduleRepository,
                    occurrenceRepository: occurrenceRepository,
                    checkInLog: gamificationRepository
                )
                Task {
                    do {
                        try await restoreHistory.execute()
                        let _: [HabitDefinitionRecord] = try await withCheckedThrowingContinuation { continuation in
                            coordinator.recomputeHabitStreaks.execute(referenceDate: Date()) { continuation.resume(with: $0) }
                        }
                        defaultsWriter.set(true, forKey: HabitRuntimeBootstrapRepair.repairKey)
                        // Screens already open are showing the old numbers.
                        TaskNotificationDispatcher.postOnMain(name: .homeHabitMutation, object: nil)
                    } catch {
                        // Not marked done, so the next launch tries again.
                        logWarning(
                            event: "habit_runtime_bootstrap_recompute_failed",
                            message: "Failed one-time habit history repair during startup",
                            fields: ["error": error.localizedDescription]
                        )
                    }
                }
            }
        }
    }

    /// Executes assertV3RuntimeReady.
    public func assertV3RuntimeReady() throws {
        guard v3RuntimeReady else {
            throw NSError(
                domain: "CompositionRoot",
                code: 503,
                userInfo: [
                    NSLocalizedDescriptionKey: v3RuntimeFailureReason
                    ?? "V3 runtime dependencies are not fully configured"
                ]
            )
        }
    }

    /// Executes evaluateV3RuntimeReadiness.
    private func evaluateV3RuntimeReadiness() {
        var missing: [String] = []
        if taskDefinitionRepository == nil { missing.append("taskDefinitionRepository") }
        if externalSyncRepository == nil { missing.append("externalSyncRepository") }
        if assistantActionRepository == nil { missing.append("assistantActionRepository") }
        if habitRuntimeReadRepository == nil { missing.append("habitRuntimeReadRepository") }

        if missing.isEmpty {
            v3RuntimeReady = true
            v3RuntimeFailureReason = nil
            return
        }

        v3RuntimeReady = false
        v3RuntimeFailureReason = "Missing required V3 runtime dependencies: \(missing.joined(separator: ", "))"
        logError(
            event: "v3_runtime_not_ready",
            message: "Enhanced dependency container failed V3 runtime readiness checks",
            fields: [
                "missing": missing.joined(separator: ",")
            ]
        )
    }
    
    // MARK: - Dependency Injection
    
    /// Inject dependencies into a view controller
    @MainActor
    
    // MARK: - Factory Methods
    
    /// Create a project repository with caching
    func makeCachedProjectRepository() -> ProjectRepositoryProtocol {
        repositoryBundle?.makeCachedProjectRepository() ?? projectRepository
    }
}

extension AppBootstrapCoordinator {
    func composeGraph(
        container: NSPersistentCloudKitContainer,
        syncModeProvider: @escaping @Sendable () -> PersistentSyncMode
    ) throws -> AppGraph {
        let persistence = LifeBoardPersistenceStack(container: container)
        let repositories = persistence.makeRepositoryBundle(syncModeProvider: syncModeProvider)
        let compatibilityRoot = CompositionRoot.shared
        let track = CoreDataTrackFoundationRepository(container: container)
        compatibilityRoot.configure(
            with: repositories,
            habitPolicies: { try await track.fetchHabitResiliencePolicies() }
        )
        try compatibilityRoot.assertV3RuntimeReady()
        // Eva, Rescue, Home replan and reschedule move tasks through one use case.
        compatibilityRoot.useCaseCoordinator.routeMoves(container: container)

        guard let notificationService = compatibilityRoot.notificationService else {
            throw BootstrapFailure.dependencyGraph()
        }

        return AppGraph(
            persistence: persistence,
            repositories: repositories,
            useCases: AppUseCases(coordinator: compatibilityRoot.useCaseCoordinator),
            featureFactories: FeatureRouteFactories(
                makeHomeViewModel: { compatibilityRoot.makeHomeViewModel() }
            ),
            platformServices: AppPlatformServices(
                notifications: notificationService,
                reminders: compatibilityRoot.remindersProvider,
                calendarEvents: compatibilityRoot.calendarEventsProvider
            )
        )
    }
}

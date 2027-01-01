import CoreData
import Foundation
import HealthKit
import Observation

@MainActor
public final class HealthCoordinator {
    public static let shared = HealthCoordinator()

    public let gateway: HealthKitGateway
    public let observers: HealthObserverCoordinator
    public let coordinator: HealthSyncCoordinator
    public let connectionStore: HealthConnectionStore
    public let metricsReader: any HealthMetricsReading

    /// Owns the "should we offer to connect right now?" decision and the single
    /// in-flight priming prompt, so any health feature can invite a not-yet-
    /// connected user without stacking sheets. See `HealthJustInTimeCoordinator`.
    public let jitCoordinator: HealthJustInTimeCoordinator

    private let state = State()
    private var outboxObserver: NSObjectProtocol?
    private var pendingOutboxMetrics = Set<HealthMetric>()
    private var outboxFlushTask: Task<Void, Never>?

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var engine: HealthSyncService?
        var ledger: (any HealthSyncLedgerStore)?
    }

    private init() {
        let gateway = HealthKitGateway()
        self.gateway = gateway
        let coordinator = HealthSyncCoordinator(
            gateway: gateway,
            engineProvider: { [state] in state.lock.withLock { state.engine } },
            ledgerProvider: { [state] in state.lock.withLock { state.ledger } }
        )
        self.coordinator = coordinator
        observers = HealthObserverCoordinator(gateway: gateway)
        let store = HealthConnectionStore(
            gateway: gateway,
            engineProvider: { [state] in state.lock.withLock { state.engine } },
            ledgerProvider: { [state] in state.lock.withLock { state.ledger } },
            coordinator: coordinator
        )
        connectionStore = store
        metricsReader = LiveHealthMetricsReader(
            coordinator: coordinator,
            connectionStore: store
        )
        jitCoordinator = HealthJustInTimeCoordinator(connectionStore: store)
    }

    /// Called before persistent-store bootstrap so observer wakes are buffered.
    public func prepareForLaunch() {
        guard V2FeatureFlags.healthIntegrationsV1Enabled else { return }
        observers.installObservers()
        Task { await coordinator.prepareForLaunch() }
    }

    /// Attaches the local ledger only after both persistent stores are ready.
    public func attach(container: NSPersistentContainer) {
        guard V2FeatureFlags.healthIntegrationsV1Enabled else { return }
        Task {
            let migration = HealthPrivacyMigrationCoordinator(container: container)
            guard (try? await migration.migrate()) == .validated else {
                connectionStore.markMigrationUnavailable()
                return
            }
            _ = try? await migration.purgeLegacyCloudRowsIfEligible()
            let ledger = CoreDataHealthSyncLedger(container: container)
            let projections = CoreDataHealthProjectionRepository(container: container)
            let engine = HealthSyncService(
                gateway: gateway,
                ledger: ledger,
                projections: projections,
                surfaceRefresh: {
                    await SystemSurfaceRefresher.requestRefresh()
                }
            )
            state.lock.withLock {
                state.ledger = ledger
                state.engine = engine
            }
            observers.attach(coordinator: coordinator)
            observeOutboxCommits(in: container)
            await connectionStore.runtimeDidAttach()
        }
    }

    public func applicationDidBecomeActive() {
        guard V2FeatureFlags.healthIntegrationsV1Enabled else { return }
        Task { await connectionStore.syncIfNeededOnForeground() }
    }

    private func observeOutboxCommits(in container: NSPersistentContainer) {
        guard outboxObserver == nil else { return }
        outboxObserver = NotificationCenter.default.addObserver(
            forName: .NSManagedObjectContextDidSave,
            object: nil,
            queue: nil
        ) { [weak self, weak container] notification in
            guard let self, let container,
                  let context = notification.object as? NSManagedObjectContext,
                  context.persistentStoreCoordinator === container.persistentStoreCoordinator,
                  context.transactionAuthor != "HealthKitSyncLedger",
                  context.transactionAuthor != "HealthKitImport" else {
                return
            }
            let inserted = notification.userInfo?[NSInsertedObjectsKey] as? Set<NSManagedObject> ?? []
            let updated = notification.userInfo?[NSUpdatedObjectsKey] as? Set<NSManagedObject> ?? []
            let metrics = inserted.union(updated).compactMap { object -> HealthMetric? in
                guard object.entity.name == "HealthSyncOperation",
                      let raw = object.value(forKey: "metricRaw") as? String else { return nil }
                return HealthMetric(rawValue: raw)
            }
            guard metrics.isEmpty == false else { return }
            Task { @MainActor in self.scheduleOutboxFlush(metrics: Set(metrics)) }
        }
    }

    private func scheduleOutboxFlush(metrics: Set<HealthMetric>) {
        pendingOutboxMetrics.formUnion(metrics)
        outboxFlushTask?.cancel()
        outboxFlushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard Task.isCancelled == false, let self else { return }
            let metrics = pendingOutboxMetrics
            pendingOutboxMetrics.removeAll()
            _ = await coordinator.sync(.outbox(metrics))
        }
    }
}

/// Production implementation of the read-only summary boundary. It deliberately
/// delegates refresh scheduling to `HealthConnectionStore`, preserving the
/// coordinator's foreground throttle and observer coalescing.
public final class LiveHealthMetricsReader: HealthMetricsReading, @unchecked Sendable {
    private let coordinator: HealthSyncCoordinator
    private let connectionStore: HealthConnectionStore
    private let invalidationHub: HealthSyncInvalidationService

    public init(
        coordinator: HealthSyncCoordinator,
        connectionStore: HealthConnectionStore,
        invalidationHub: HealthSyncInvalidationService = .shared
    ) {
        self.coordinator = coordinator
        self.connectionStore = connectionStore
        self.invalidationHub = invalidationHub
    }

    public func currentSnapshot(now: Date = Date()) async -> HealthMetricsSnapshot {
        async let aggregates = coordinator.cachedCurrentAggregates(now: now)
        async let lastSync = coordinator.lastSuccessfulSync()
        let (resolvedAggregates, resolvedLastSync) = await (aggregates, lastSync)
        return await MainActor.run {
            let locked = connectionStore.clearIfProtected()
                || connectionStore.statuses.values.contains { $0.signal == .protectedDataLocked }
            return HealthMetricsSnapshot(
                aggregates: locked ? [:] : resolvedAggregates.filter { $0.value.hasReading },
                statuses: connectionStore.statuses,
                lastSuccessfulSync: resolvedLastSync
            )
        }
    }

    public func cachedHistory(
        domain: HealthInsightDomain,
        range: HealthHistoryRange,
        now: Date = Date()
    ) async -> [HealthMetric: [HealthAggregateValue]] {
        let values = await coordinator.cachedHistory(domain: domain, range: range, now: now)
        let locked = await MainActor.run {
            connectionStore.clearIfProtected() || connectionStore.statuses[domain.healthDomain]?.signal == .protectedDataLocked
        }
        return locked ? [:] : values.mapValues { $0.filter(\.hasReading) }
    }

    public func requestAutomaticRefresh() async {
        await connectionStore.syncIfNeededOnForeground()
    }

    public func updates() async -> AsyncStream<HealthSyncEvent> {
        await invalidationHub.updates()
    }
}

// MARK: - Just-in-time connect

/// Cross-launch memory of whether we've already asked for Health access.
///
/// The policy this once owned alone now lives in `PermissionPromptState`
/// and is shared by every permission LifeBoard asks for; this type remains as the
/// Health-shaped face of it so existing call sites and tests read naturally. The
/// three original `feature.life_os.health.jit.*` keys are migrated into the
/// namespaced store on first access, so a user who already connected — or already
/// declined twice — is never asked again.
public enum HealthAuthorizationPromptState {
    public static var snoozeInterval: TimeInterval { PermissionPromptState.snoozeInterval }
    public static var maxAutoOffers: Int { PermissionPromptState.maxAutoOffers }

    /// True once any connect path (onboarding, Settings, hub, or a JIT prompt) has
    /// invoked `requestAuthorization` — success or denial. HealthKit hides
    /// read-denial, so this flag is our only durable "we already asked" signal.
    public static var hasRequested: Bool {
        PermissionPromptState.hasRequested(.appleHealth)
    }

    public static var snoozedUntil: Date? {
        PermissionPromptState.snoozedUntil(.appleHealth)
    }

    public static var declineCount: Int {
        PermissionPromptState.declineCount(.appleHealth)
    }

    public static func shouldOffer(now: Date = Date()) -> Bool {
        PermissionPromptState.shouldOffer(.appleHealth, now: now)
    }

    public static func recordRequested() {
        PermissionPromptState.recordRequested(.appleHealth)
    }

    public static func recordDecline(now: Date = Date()) {
        PermissionPromptState.recordDecline(.appleHealth, now: now)
    }

    /// Test hook — clears the persisted gate.
    public static func reset() {
        PermissionPromptState.reset(.appleHealth)
        UserDefaults.standard.removeObject(forKey: "health.authorization.unfinished")
    }
}

/// Offers a contextual "Connect Apple Health" invitation when a not-yet-connected
/// user touches a health feature. It never blocks the underlying action — callers
/// save locally first and only then offer to connect.
///
/// The prompt itself is owned by `PermissionPrimingCoordinator`, which
/// holds a single pending invitation across all permission kinds; logging water
/// and creating a reminder in the same breath must not stack two sheets.
@MainActor
public final class HealthJustInTimeCoordinator {
    private let connectionStore: HealthConnectionStore

    init(connectionStore: HealthConnectionStore) {
        self.connectionStore = connectionStore
    }

    /// Offer to connect for the feature the user just used, if — and only if —
    /// Health is available, the feature is enabled, we have never asked, the user
    /// hasn't snoozed us, they haven't already declined twice, and nothing is
    /// already showing. Safe to call on every health interaction.
    public func offerConnectIfNeeded(leadDomain: HealthDomain, trigger: String) {
        PermissionPrimingCoordinator.shared.offerIfNeeded(
            kind: .appleHealth,
            trigger: trigger,
            leadHealthDomain: leadDomain
        )
    }

    /// Reward-first variant: waits for the feature's own confirmation animation
    /// to settle (~450 ms) before offering, so logging always feels instant and
    /// the invitation is a gentle follow-on rather than an interruption.
    public func offerConnectAfterReward(leadDomain: HealthDomain, trigger: String) async {
        await PermissionPrimingCoordinator.shared.offerAfterReward(
            kind: .appleHealth,
            trigger: trigger,
            leadHealthDomain: leadDomain
        )
    }

    /// Runs the real connect flow, which shows the system sheet and marks us as
    /// having asked.
    public func connect(domains: Set<HealthDomain>) async {
        await connectionStore.connectReadOnly()
    }

    public func decline() {
        PermissionPrimingCoordinator.shared.decline()
    }
}

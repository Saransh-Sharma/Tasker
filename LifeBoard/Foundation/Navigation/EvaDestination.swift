import SwiftUI
import SwiftData
import UIKit
import VisionKit

struct EvaDestination: View {
    @Environment(\.evaComposerBottomClearance) private var composerBottomClearance

    @StateObject private var appManager: AppManager
    @StateObject private var activationCoordinator: EvaActivationCoordinator
    @State private var evidenceStore: TrackFoundationStore
    @State private var evidenceContext = EvaAuthorizedEvidenceContext.loading
    @State private var sharingPolicy: EvaEvidenceSharingPolicy
    private let planningRepository: CoreDataPlanningRepository?
    private let evidenceDefaults: UserDefaults
    let router: AppRouter
    let onComposerFocusChange: ((Bool) -> Void)?

    init(
        repository: CoreDataTrackFoundationRepository,
        phaseIIRepository: any PhaseIIRepository,
        planningRepository: CoreDataPlanningRepository?,
        habitProjectionService: (any TrackHabitProjectionService)?,
        goalSampleProvider: (any GoalSampleRepository)?,
        router: AppRouter,
        onComposerFocusChange: ((Bool) -> Void)? = nil
    ) {
        let manager = AppManager()
        let defaults = UserDefaults(suiteName: AppGroupConstants.suiteName) ?? .standard
        _appManager = StateObject(wrappedValue: manager)
        _activationCoordinator = StateObject(wrappedValue: EvaActivationCoordinator(appManager: manager))
        _evidenceStore = State(initialValue: TrackFoundationStore(
            repository: repository,
            phaseIIRepository: phaseIIRepository,
            goalSampleProvider: goalSampleProvider,
            habitProjectionService: habitProjectionService
        ))
        _sharingPolicy = State(initialValue: EvaEvidenceSharingPolicyPersistence.load(from: defaults))
        self.planningRepository = planningRepository
        self.evidenceDefaults = defaults
        self.router = router
        self.onComposerFocusChange = onComposerFocusChange
    }

    var body: some View {
        LLMStoreContainerHost(
            onLoadingAppear: {
                EvaNavigationPerformanceTrace.markInteractive()
            }
        ) { container in
            AnyView(
                EvaActivationRootView(
                    coordinator: activationCoordinator,
                    onDismiss: { router.closeEva() },
                    onComposerFocusChange: onComposerFocusChange,
                    onOpenTaskDetail: { router.pushFromEva(.taskDetail($0.id)) },
                    onOpenHabitDetail: { router.pushFromEva(.habitDetail($0)) },
                    onOpenRecordFromCard: {
                        router.evaSheetRequest = nil
                        RecordRouteResolver.open($0, with: router)
                    },
                    onOpenNavigationTargetFromCard: {
                        router.evaSheetRequest = nil
                        EvaNavigationTargetResolver.open($0, with: router)
                    }
                )
                .environmentObject(appManager)
                .environment(LLMRuntimeCoordinator.shared.evaluator)
                .environment(\.evaAuthorizedEvidenceContext, evidenceContext)
                .environment(\.evaEvidenceOpenAction, EvaEvidenceOpenAction(open: openEvidence))
                .environment(\.evaProposalDayNavigation, EvaProposalDayNavigation(router: router))
                .modelContainer(container)
            )
        }
        .navigationTitle(AssistantIdentitySnapshot.current.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("foundation.eva")
        .task { await loadAuthorizedEvidence() }
        .task {
            _ = await EvaCloudAccessCoordinator.shared.ensureActivated(source: .evaEntry)
        }
        .task {
            // The derived journal pipeline broadcasts after commits and
            // deletions; refresh Eva's authorized evidence live instead of
            // waiting for a manual pull.
            let updates = await JournalProjectionInvalidationService.shared.updates()
            for await event in updates {
                guard case .projectionsInvalidated = event else { continue }
                await loadAuthorizedEvidence()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if composerBottomClearance > 0 {
                Color.clear
                    .frame(height: composerBottomClearance + Theme.Spacing.xs)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        // The switches live in the header's menu (`EvaChatMenuItems`).
        .onReceive(NotificationCenter.default.publisher(for: .evaEvidenceSharingDidChange)) { _ in
            sharingPolicy = EvaEvidenceSharingPolicyPersistence.load(from: evidenceDefaults)
        }
        .onChange(of: sharingPolicy) { _, policy in
            do {
                try EvaEvidenceSharingPolicyPersistence.save(policy, to: evidenceDefaults)
                Task { await loadAuthorizedEvidence() }
            } catch {
                evidenceContext = EvaAuthorizedEvidenceContext(
                    availability: .failed,
                    failureMessage: String(localized: "Couldn’t save sharing settings.")
                )
            }
        }
    }

    private func loadAuthorizedEvidence() async {
        await evidenceStore.load()
        var rawEvents = evidenceStore.snapshot.normalizedEvents
        var planningFailure: String?

        if let planningRepository {
            do {
                async let records = planningRepository.fetchMutationReceipts(since: nil)
                async let sessions = planningRepository.sessions(since: nil)
                async let commands = planningRepository.commandReceipts(since: nil)
                let (resolvedRecords, resolvedSessions, resolvedCommands) = try await (records, sessions, commands)
                let sessionsWithDurableCommands = Set(resolvedCommands.map(\.sessionID))
                // Appended one source at a time. As a single three-way `+` of
                // mapped arrays this ran the type checker out of budget.
                let planningEvents = resolvedRecords.compactMap(InsightsLifeEventMappers.planningEvent)
                let focusEvents = resolvedSessions.flatMap { session in
                    InsightsLifeEventMappers.focusEvents(
                        session,
                        includesLegacyStateFallback: sessionsWithDurableCommands.contains(session.id) == false
                    )
                }
                let commandEvents = resolvedCommands.map(InsightsLifeEventMappers.focusCommandEvent)
                rawEvents += planningEvents
                rawEvents += focusEvents
                rawEvents += commandEvents
            } catch {
                planningFailure = error.localizedDescription
            }
        }

        var effectiveSharingPolicy = sharingPolicy
        effectiveSharingPolicy.permitsJournal = JournalPrivacyPolicyPersistence
            .load(from: evidenceDefaults)
            .sharesWithEva
        let projected = SnapshotLifeEventProjectionRepository(events: rawEvents)
            .authorizedEvents(for: .eva, sharingPolicy: effectiveSharingPolicy)
        let projectedIDs = Set(projected.map(\.id))
        let withheld = rawEvents
            .filter { projectedIDs.contains($0.id) == false }
            .map(\.domain)

        let failures = [evidenceStore.errorMessage, planningFailure].compactMap { $0 }
        if projected.isEmpty, let failure = failures.first {
            evidenceContext = EvaAuthorizedEvidenceContext(
                availability: .failed,
                withheldDomains: withheld,
                failureMessage: failure
            )
        } else {
            evidenceContext = EvaAuthorizedEvidenceContext(
                availability: .ready,
                events: projected,
                withheldDomains: withheld,
                failureMessage: failures.first
            )
        }
    }

    private func openEvidence(_ evidence: EvidenceReference) {
        router.evaSheetRequest = nil
        guard let reference = RecordRouteResolver.reference(for: evidence) else {
            router.select(.track)
            return
        }
        RecordRouteResolver.open(reference, with: router)
    }
}

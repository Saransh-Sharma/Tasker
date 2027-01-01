import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// Every stable accessibility identifier published by the EVA power-up.
///
/// The reveal's `onboarding.lifeWeave.eva.*` identifiers went away with the
/// screen that owned them; these are their replacements, under the power-up
/// namespace so a test can tell the two eras apart.
enum EvaPowerUpAccessibilityID {
    static let disclosure = "onboarding.lifeweave.powerup.eva.disclosure"
    static let baseContext = "onboarding.lifeweave.powerup.eva.baseContext"
    static let optionalContext = "onboarding.lifeweave.powerup.eva.optionalContext"
    static let reviewGrants = "onboarding.lifeweave.powerup.eva.reviewGrants"
    static let processing = "onboarding.lifeweave.powerup.eva.processing"
    static let offline = "onboarding.lifeweave.powerup.eva.offline"
    static let offlineCard = "onboarding.lifeweave.powerup.eva.offlineCard"
    static let cloud = "onboarding.lifeweave.powerup.eva.cloud"
    static let activating = "onboarding.lifeweave.powerup.eva.activating"
    static let ready = "onboarding.lifeweave.powerup.eva.ready"
    static let protectWithApple = "onboarding.lifeweave.powerup.eva.protectWithApple"
    static let failure = "onboarding.lifeweave.powerup.eva.failure"
    static let error = "onboarding.lifeweave.powerup.eva.error"
    static let grantSheet = "onboarding.lifeweave.powerup.eva.grantSheet"
    static let grantSheetDone = "onboarding.lifeweave.powerup.eva.grantSheet.done"

    static func stage(_ id: String) -> String { "onboarding.lifeweave.powerup.eva.stage.\(id)" }
    static func grant(_ id: String) -> String { "onboarding.lifeweave.powerup.eva.grant.\(id)" }
}

/// Power Up 3 of 3 — compact disclosure, grant review, activation stages.
///
/// Owned by E5. Drives every state from `EvaCloudAccessCoordinator`; retry goes
/// through the coordinator so single-use cloud routes are never replayed.
///
/// The four protected-context toggles are deliberately *not* on this frame. On
/// the old reveal they were, and the screen became four large switches with a
/// disclosure, a spinner, and an error line stacked around them — nobody read
/// any of it. Here the frame carries one summary row and the toggles live one
/// tap away, which is also where the granular decision actually belongs.
struct EvaPowerUpView: View {
    @ObservedObject var model: LifeWeaveOnboardingModel
    @StateObject private var evaAccess = EvaCloudAccessCoordinator.shared

    /// Mirrors the stored preference, the way Setup Center does. The preference
    /// lives in defaults rather than in a published property, so the view keeps
    /// its own copy and updates it in the same action that writes it.
    @State private var prefersOffline = EvaProviderRouter.Preference.resolvedStoredPreference() == .offline
    @State private var showsDataUse = false
    @State private var showsGrantReview = false
    @State private var showsProcessingDetail = false

    /// VoiceOver hears one line per real stage change, never one per frame.
    @State private var announcedStageIndex: Int?
    @State private var showsActivationDetails = false

    /// Linking Apple is optional, so its failure is reported here instead of
    /// being allowed to replace a working EVA with an error screen.
    @State private var appleLinkMessage: String?
    @State private var readyTrigger = 0
    /// EVA violet is identity, never success, so readiness is marked with the
    /// ordinary first-light bloom rather than an assistant-coloured wash.
    @State private var hasMarkedReady = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            header
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task {
            // Hydration is a refresh, not an activation — it spends nothing and
            // is single-flight inside the coordinator. Skipped when the user has
            // already chosen offline, so a dead network cannot paint a cloud
            // failure over a screen that is not asking for the cloud.
            guard prefersOffline == false else { return }
            _ = await evaAccess.ensureActivated(source: .onboarding)
        }
        .onChange(of: currentStageIndex) { _, newIndex in announceStage(newIndex) }
        // Fires on the real readiness boundary — a resolved activation — not on
        // the activation request being sent.
        .onChange(of: evaAccess.state == .ready) { _, isReady in
            guard isReady, hasMarkedReady == false else { return }
            hasMarkedReady = true
            readyTrigger &+= 1
        }
        .lifeboardFirstLight(trigger: readyTrigger, tint: Color.lifeboard(.accentPrimary))
        .sheet(isPresented: $showsDataUse) {
            EvaDataUseSheet { showsDataUse = false }
        }
        .sheet(isPresented: $showsGrantReview) {
            EvaPowerUpGrantSheet(model: model, isLocked: isGrantSelectionLocked)
        }
        .sheet(isPresented: $model.showsEvaConsent) {
            EvaCloudConsentSheet(
                access: evaAccess,
                source: .onboarding,
                identifierPrefix: "onboarding.lifeweave.powerup.eva.consent"
            ) { ready in
                model.evaConsentFinished(ready: ready)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Image(systemName: "sparkles")
                .lifeboardFont(.title2)
                .foregroundStyle(Color.lifeboard(.accentPrimary))
                .frame(width: 56, height: 56)
                .lifeBoardClaySurface(.well, cornerRadius: Radius.card)
                .symbolEffect(.bounce, options: .nonRepeating)
                .accessibilityHidden(true)
            Text(String(localized: "Meet Eva"))
                .lifeboardFont(.screenTitle)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .fixedSize(horizontal: false, vertical: true)
            Text(String(localized: "Ask what to do first, or plan your week."))
                .lifeboardFont(.body)
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var content: some View {
        if prefersOffline {
            offlineCard
        } else {
            switch evaAccess.state {
            case .hydrating, .needsActivation:
                // One trust line with the full disclosure a tap away — the
                // same notice, in the same words, as the Ready screen.
                Button { showsDataUse = true } label: {
                    (Text(LifeWeaveCopy.Ready.evaNotice + " ")
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                     + Text(LifeWeaveCopy.Ready.evaNoticeLink)
                        .foregroundStyle(Color.lifeboard(.accentPrimary))
                        .underline())
                        .lifeboardFont(.support)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("onboarding.eva.sheet.dataUse")
            case .activating:
                activationCard
            case .ready:
                readyCard
            case .temporarilyUnavailable(let message):
                failureCard(
                    title: String(localized: "Couldn't connect Eva"),
                    detail: resolvedDetail(message, fallback: String(localized: "Nothing was lost.")),
                    recovery: String(localized: "Try again to pick up where it stopped.")
                )
            case .quotaExhausted(let nextAvailableAt):
                failureCard(
                    title: String(localized: "You've used today's Eva answers"),
                    detail: quotaDetail(nextAvailableAt),
                    recovery: String(localized: "Wait for more, or use Eva offline now.")
                )
            case .appleReauthenticationRequired:
                failureCard(
                    title: String(localized: "Sign in with Apple again"),
                    detail: resolvedDetail(nil, fallback: String(localized: "Your Eva session expired.")),
                    recovery: String(localized: "Your settings come back as they were.")
                )
            }
        }
    }

    // MARK: - Offline chosen

    private var offlineCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(String(localized: "Eva runs on \(DeviceNoun.this)"))
                .lifeboardFont(.bodyStrong)
                .foregroundStyle(Color.lifeboard(.textPrimary))
            Text(String(localized: "Nothing leaves \(DeviceNoun.this). Download a model to start."))
                .lifeboardFont(.support)
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .fixedSize(horizontal: false, vertical: true)
            Button(String(localized: "Use cloud instead")) { selectCloud() }
                .buttonStyle(.lifeBoardChip)
                .accessibilityIdentifier(EvaPowerUpAccessibilityID.cloud)
        }
        .padding(Theme.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeBoardClaySurface(.raised, cornerRadius: 20)
        .accessibilityIdentifier(EvaPowerUpAccessibilityID.offlineCard)
    }

    // MARK: - Activation

    /// A checklist of the real chain, not a spinner.
    ///
    /// Naming the current step is the difference between "this is slow" and
    /// "this is broken", and it costs nothing: the stage is already published.
    private var activationCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            ProgressView(String(localized: "Connecting Eva…"))
            DisclosureGroup(String(localized: "Details"), isExpanded: $showsActivationDetails) {
            ForEach(activationStages) { stage in
                EvaPowerUpStageRow(
                    title: stage.title,
                    status: status(for: stage),
                    identifier: EvaPowerUpAccessibilityID.stage(stage.identifierSuffix)
                )
            }
            }
            Text(String(localized: "This keeps going in the background."))
                .lifeboardFont(.caption1)
                .foregroundStyle(Color.lifeboard(.textTertiary))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeBoardClaySurface(.raised, cornerRadius: 20)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(EvaPowerUpAccessibilityID.activating)
    }

    private var activationStages: [EvaPowerUpStage] { [.session, .device, .securing] }

    private var currentStageIndex: Int? {
        switch evaAccess.account.activationStage {
        case .idle: nil
        case .creatingGuest: EvaPowerUpStage.session.rawValue
        case .verifyingDevice: EvaPowerUpStage.device.rawValue
        case .finalizing: EvaPowerUpStage.securing.rawValue
        }
    }

    /// Position in the real chain decides the mark.
    ///
    /// Deliberately not "every stage this view happened to observe": SwiftUI can
    /// coalesce two updates, and a stage that genuinely ran would then sit at
    /// pending forever — which reads as a stall rather than as progress.
    private func status(for stage: EvaPowerUpStage) -> EvaPowerUpStageStatus {
        guard let current = currentStageIndex else { return .pending }
        if current > stage.rawValue { return .done }
        return current == stage.rawValue ? .active : .pending
    }

    private func announceStage(_ index: Int?) {
        guard let index, index != announcedStageIndex else { return }
        announcedStageIndex = index
        guard let caption = evaAccess.account.activationStage.progressCaption else { return }
        AccessibilityNotification.Announcement(caption).post()
    }

    // MARK: - Ready

    private var readyCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(String(localized: "Eva is ready"))
                .lifeboardFont(.bodyStrong)
                .foregroundStyle(Color.lifeboard(.textPrimary))
            Text(readyDetail)
                .lifeboardFont(.support)
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .fixedSize(horizontal: false, vertical: true)
            if isAppleRecoveryOffered {
                appleRecovery
            }
            if let appleLinkMessage {
                Text(appleLinkMessage)
                    .lifeboardFont(.caption1)
                    .foregroundStyle(Color.lifeboard(.statusWarning))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(EvaPowerUpAccessibilityID.error)
            }
        }
        .padding(Theme.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeBoardClaySurface(.raised, cornerRadius: 20)
        .accessibilityIdentifier(EvaPowerUpAccessibilityID.ready)
    }

    private var readyDetail: String {
        let selected = evaAccess.account.consent?.grants.count ?? evaAccess.selectedGrants.count
        guard selected > 0 else {
            return String(localized: "It uses your life areas, tasks, and plans.")
        }
        return String(localized: "It uses your life areas, tasks, plans, and what you allowed.")
    }

    /// Only for a guest session — an Apple-backed one already has recovery.
    private var isAppleRecoveryOffered: Bool {
        evaAccess.account.identityKind != .apple
    }

    private var appleRecovery: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Button(String(localized: "Back up with Apple")) { linkApple() }
                .buttonStyle(.lifeBoardChip)
                .disabled(evaAccess.isWorking)
                .accessibilityIdentifier(EvaPowerUpAccessibilityID.protectWithApple)
            Text(String(localized: "Optional. Keeps Eva if you reinstall or get a new \(DeviceNoun.current)."))
                .lifeboardFont(.caption1)
                .foregroundStyle(Color.lifeboard(.textTertiary))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Failure

    /// Every failure says the same three things: what happened, that the
    /// LifeBoard is untouched, and what the one button will do about it.
    private func failureCard(title: String, detail: String, recovery: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(title)
                .lifeboardFont(.bodyStrong)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .lifeboardFont(.support)
                .foregroundStyle(Color.lifeboard(.statusWarning))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(EvaPowerUpAccessibilityID.error)
            Text(recovery)
                .lifeboardFont(.caption1)
                .foregroundStyle(Color.lifeboard(.textTertiary))
                .fixedSize(horizontal: false, vertical: true)
            if isOfflineOfferedOnFailure {
                Button(model.offlineEvaActionTitle) { selectOffline() }
                    .buttonStyle(.lifeBoardChip)
                    .accessibilityIdentifier(EvaPowerUpAccessibilityID.offline)
            }
        }
        .padding(Theme.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeBoardClaySurface(.raised, cornerRadius: 20)
        .accessibilityIdentifier(EvaPowerUpAccessibilityID.failure)
    }

    /// Not offered where the dock's own primary already says "Use Offline EVA" —
    /// two buttons with one verb is a choice the user does not have.
    private var isOfflineOfferedOnFailure: Bool {
        switch evaAccess.state {
        case .quotaExhausted: false
        default: true
        }
    }

    private func resolvedDetail(_ message: String?, fallback: String) -> String {
        if let message, message.isEmpty == false { return message }
        if let errorMessage = evaAccess.errorMessage, errorMessage.isEmpty == false { return errorMessage }
        return fallback
    }

    private func quotaDetail(_ nextAvailableAt: Date?) -> String {
        guard let nextAvailableAt else { return String(localized: "More become available tomorrow.") }
        return String(localized: "More at \(nextAvailableAt.formatted(date: .omitted, time: .shortened)).")
    }

    // MARK: - Actions

    /// Grants are confirmed with activation, so they stop being editable the
    /// moment the request is in flight. After success the server holds the
    /// consent revision, and changing it belongs to EVA settings.
    private var isGrantSelectionLocked: Bool {
        evaAccess.isWorking || evaAccess.state == .ready
    }

    private func selectOffline() {
        model.chooseOfflineEva()
        prefersOffline = model.evaPrefersOffline
    }

    private func selectCloud() {
        model.chooseCloudEva()
        prefersOffline = false
        appleLinkMessage = nil
        guard evaAccess.hasConfirmedCloudConsent else {
            model.showsEvaConsent = true
            return
        }
        Task { _ = await evaAccess.ensureActivated(source: .onboarding) }
    }

    /// Recovery must never cost the user a working EVA.
    ///
    /// `reconnectApple()` drives the coordinator through `activating`, and a
    /// failure there leaves a failure state behind — which would replace this
    /// ready screen with an error for an action that was explicitly optional.
    /// Re-hydrating puts the real readiness back, and the reason is reported
    /// inline instead.
    private func linkApple() {
        appleLinkMessage = nil
        Task {
            let succeeded = await evaAccess.reconnectApple()
            guard succeeded == false else { return }
            let reason = evaAccess.errorMessage
            _ = await evaAccess.ensureActivated(source: .onboarding)
            appleLinkMessage = reason ?? String(localized: "Couldn’t link Apple. Eva still works.")
        }
    }
}

// MARK: - Stage checklist

private enum EvaPowerUpStage: Int, Identifiable, CaseIterable {
    // Raw values follow activation order.
    case session = 0
    case device = 2
    case securing = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .session: String(localized: "Starting session")
        case .device: String(localized: "Verifying device")
        case .securing: String(localized: "Securing session")
        }
    }

    var identifierSuffix: String {
        switch self {
        case .session: "session"
        case .device: "device"
        case .securing: "securing"
        }
    }
}

private enum EvaPowerUpStageStatus {
    case pending
    case active
    case done
}

private struct EvaPowerUpStageRow: View {
    let title: String
    let status: EvaPowerUpStageStatus
    let identifier: String

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: symbolName)
                .lifeboardFont(.caption1)
                .foregroundStyle(markColor)
                .accessibilityHidden(true)
            Text(title)
                .lifeboardFont(.support)
                .foregroundStyle(textColor)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(spokenStatus)")
        .accessibilityIdentifier(identifier)
    }

    private var symbolName: String {
        switch status {
        case .pending: "circle"
        case .active: "circle.dotted"
        case .done: "checkmark.circle.fill"
        }
    }

    private var markColor: Color {
        status == .pending ? Color.lifeboard(.textTertiary) : Color.lifeboard(.accentPrimary)
    }

    private var textColor: Color {
        status == .pending ? Color.lifeboard(.textTertiary) : Color.lifeboard(.textPrimary)
    }

    private var spokenStatus: String {
        switch status {
        case .pending: String(localized: "Waiting")
        case .active: String(localized: "In progress")
        case .done: String(localized: "Done")
        }
    }
}

// MARK: - Grant review

/// The granular consent, one tap off the main frame.
///
/// Reads and writes the draft rather than the coordinator's `selectedGrants`:
/// that property defaults to every category when no receipt exists, so a screen
/// bound to it would show four switches the user never set and then send them.
private struct EvaPowerUpGrantSheet: View {
    @ObservedObject var model: LifeWeaveOnboardingModel
    let isLocked: Bool

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(EvaConsentPolicy.Grant.selectable, id: \.rawValue) { grant in
                        Toggle(isOn: binding(for: grant)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(grant.onboardingTitle)
                                    .lifeboardFont(.bodyStrong)
                                    .foregroundStyle(Color.lifeboard(.textPrimary))
                                Text(grant.onboardingBlurb)
                                    .lifeboardFont(.caption1)
                                    .foregroundStyle(Color.lifeboard(.textTertiary))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(Color.lifeboard(.accentPrimary))
                        .disabled(isLocked)
                        .accessibilityIdentifier(EvaPowerUpAccessibilityID.grant(grant.rawValue))
                    }
                } header: {
                    Text("Eva can also use")
                        .lifeboardFont(.eyebrow)
                        .foregroundStyle(Color.lifeboard(.textTertiary))
                } footer: {
                    Text(footerText)
                        .lifeboardFont(.caption1)
                        .foregroundStyle(Color.lifeboard(.textTertiary))
                }
            }
            .navigationTitle("Sharing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier(EvaPowerUpAccessibilityID.grantSheetDone)
                }
            }
        }
        .accessibilityIdentifier(EvaPowerUpAccessibilityID.grantSheet)
    }

    private var footerText: String {
        isLocked
            ? String(localized: "Change these anytime in Settings.")
            : String(localized: "These start on. Change them anytime in Settings.")
    }

    private func binding(for grant: EvaConsentPolicy.Grant) -> Binding<Bool> {
        Binding(
            get: { model.draft.resolvedEvaGrants.contains(grant) },
            set: { model.toggleEvaGrant(grant, enabled: $0) }
        )
    }
}

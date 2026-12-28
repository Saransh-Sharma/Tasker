import AVFAudio
import CoreSpotlight
import Foundation
import LifeBoardDomain
import LocalAuthentication
import LifeBoardPersistence
import Observation
import PhotosUI
import LifeBoardDomain
import Speech
import SwiftUI
import LifeBoardTranscription
import UIKit
import UniformTypeIdentifiers
import LifeBoardContracts

extension Notification.Name {
    static let openJournalPrivacy = Notification.Name("lifeboard.journal.openPrivacy")
}

/// Whether Journal content is on screen, for the app-switcher privacy shield.
///
/// The shield used to cover the whole app whenever the scene resigned active,
/// whatever was showing — on the Mac that is every click into another app, so
/// a plan left open beside a document went blank. It now covers only when
/// Journal content is actually visible. Screens that show it mark themselves
/// with `marksJournalContentVisible()`.
@MainActor
enum JournalContentVisibility {
    private(set) static var visibleCount = 0

    static var isVisible: Bool { visibleCount > 0 }

    static func begin() { visibleCount += 1 }

    static func end() { visibleCount = max(0, visibleCount - 1) }
}

extension View {
    /// See `JournalContentVisibility`.
    func marksJournalContentVisible() -> some View {
        onAppear { JournalContentVisibility.begin() }
            .onDisappear { JournalContentVisibility.end() }
    }
}

@MainActor
protocol JournalLockAuthenticating {
    func authenticate(reason: String) async throws
}

@MainActor
struct SystemJournalLockAuthenticator: JournalLockAuthenticating {
    func authenticate(reason: String) async throws {
        guard await BiometricAppLock().authenticate(reason: reason) else {
            throw LAError(.authenticationFailed)
        }
    }
}

@MainActor
@Observable
final class JournalPrivacyController {
    private(set) var state: JournalPrivacyGateState
    var policy: JournalPrivacyPolicy {
        didSet {
            do { try JournalPrivacyPolicyPersistence.save(policy, to: defaults) }
            catch { state = .recoveryRequired(String(localized: "Couldn’t save privacy settings.")) }
        }
    }

    private let defaults: UserDefaults
    private let authenticator: any JournalLockAuthenticating

    init(
        defaults: UserDefaults = JournalPrivacyPolicyPersistence.sharedDefaults,
        authenticator: any JournalLockAuthenticating = SystemJournalLockAuthenticator(),
        initiallyUnlocked: Bool = false
    ) {
        self.defaults = defaults
        self.authenticator = authenticator
        let policy = JournalPrivacyPolicyPersistence.load(from: defaults)
        self.policy = policy
        state = policy.requiresAuthentication && initiallyUnlocked == false ? .locked : .unlocked
    }

    func authenticateIfNeeded() async {
        guard policy.requiresAuthentication, state != .unlocked, state != .authenticating else {
            if policy.requiresAuthentication == false { state = .unlocked }
            return
        }
        state = .authenticating
        do {
            try await authenticator.authenticate(reason: String(localized: "Unlock your journal"))
            state = .unlocked
        } catch is CancellationError {
            state = .locked
        } catch {
            let message = (error as? LocalizedError)?.errorDescription
                ?? String(localized: "Couldn’t unlock Journal.")
            state = .recoveryRequired(message)
        }
    }

    func updateAuthenticationRequirement(_ isRequired: Bool) {
        policy.requiresAuthentication = isRequired
        state = isRequired ? .locked : .unlocked
    }

    /// What the switch shows: on only once the person has agreed to entries
    /// leaving the device.
    var letsEvaRead: Bool {
        policy.permitsJournalEvidenceForEva && policy.confirmedCloudForEva == true
    }

    func allowEva() {
        policy.confirmedCloudForEva = true
        policy.permitsJournalEvidenceForEva = true
    }

    func stopEva() { policy.permitsJournalEvidenceForEva = false }

    func lock() {
        if policy.requiresAuthentication { state = .locked }
    }
}

struct JournalPrivacySettingsView: View {
    @Bindable var controller: JournalPrivacyController
    let onCreateBackup: () -> Void
    let onImportBackup: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ComposerScaffold(
            title: String(localized: "Journal privacy"),
            cancelTitle: String(localized: "Done"),
            titleDisplayMode: .inline,
            isPrivacySensitive: true,
            identifier: "journal.privacy"
        ) {
            JournalAccessSection(controller: controller)
            JournalSharingSection(controller: controller)
            JournalRecoverySection(onCreateBackup: onCreateBackup, onImportBackup: onImportBackup)
        } commit: {
            EmptyView()
        }
    }
}

private struct JournalAccessSection: View {
    @Bindable var controller: JournalPrivacyController

    var body: some View {
        ComposerSection(
            String(localized: "Access"),
            footer: String(localized: "Uses Face ID, Touch ID, or your passcode.")
        ) {
            Toggle("Lock Journal", isOn: Binding(
                get: { controller.policy.requiresAuthentication },
                set: { controller.updateAuthenticationRequirement($0) }
            ))
            .toggleStyle(.lifeBoardClay)
            .accessibilityIdentifier("journal.privacy.lock")
            Toggle("Hide in app switcher", isOn: $controller.policy.shieldsAppSwitcher)
                .toggleStyle(.lifeBoardClay)
        }
    }
}

private struct JournalSharingSection: View {
    @Bindable var controller: JournalPrivacyController
    @State private var isAskingForEva = false

    var body: some View {
        ComposerSection(
            String(localized: "Sharing"),
            footer: controller.policy.requiresAuthentication
                ? String(localized: "Eva can’t read a locked journal. Excluded entries stay private.")
                : String(localized: "Eva is off by default. Excluded entries stay private.")
        ) {
            Toggle("Redact sensitive entries", isOn: $controller.policy.excludesSensitiveEntriesFromExport)
                .toggleStyle(.lifeBoardClay)
            Toggle("Let Eva read your journal", isOn: Binding(
                get: { controller.letsEvaRead && controller.policy.requiresAuthentication == false },
                set: { isOn in
                    if isOn == false { controller.stopEva() }
                    else if controller.policy.confirmedCloudForEva == true { controller.allowEva() }
                    else { isAskingForEva = true }
                }
            ))
            .toggleStyle(.lifeBoardClay)
            .disabled(controller.policy.requiresAuthentication)
            .accessibilityIdentifier("journal.privacy.eva")
            .confirmationDialog(
                "Let Eva read your journal?",
                isPresented: $isAskingForEva,
                titleVisibility: .visible
            ) {
                Button("Allow") {
                    controller.allowEva()
                    Task { await Self.shareJournalWithCloud() }
                }
                Button("Not now", role: .cancel) {}
            } message: {
                Text("When you ask about your days, matching entries go through LifeBoard’s server to OpenAI. Excluded entries never do.")
            }
            // The Home journal card was hard-coded to a degraded state with no
            // way to grant consent anywhere in the app. This is that switch.
            Toggle("Show Journal on Home", isOn: Binding(
                get: { JournalHomeConsentStore.isGranted },
                set: { JournalHomeConsentStore.isGranted = $0 }
            ))
            .toggleStyle(.lifeBoardClay)
            .accessibilityIdentifier("journal.privacy.homeConsent")
        }
    }
}

private extension JournalSharingSection {
    /// "Allow" here also turns on Journal in Eva’s own sharing choices, so one
    /// yes is enough. If Eva is not connected yet, its first sheet asks.
    static func shareJournalWithCloud() async {
        let access = EvaCloudAccessCoordinator.shared
        guard access.hasConfirmedCloudConsent, access.selectedGrants.contains(.journal) == false else { return }
        _ = await access.confirmCloudConsent(grants: access.selectedGrants.union([.journal]), source: .setupCenter)
    }
}

private struct JournalRecoverySection: View {
    let onCreateBackup: () -> Void
    let onImportBackup: () -> Void

    var body: some View {
        ComposerSection(String(localized: "Encrypted backup")) {
            Button("Create backup", systemImage: "lock.doc", action: onCreateBackup)
                .buttonStyle(.lifeBoardPrimary)
            Button("Import backup", systemImage: "square.and.arrow.down", action: onImportBackup)
                .buttonStyle(.lifeBoardClay(.well, cornerRadius: Radius.pill))
        }
    }
}

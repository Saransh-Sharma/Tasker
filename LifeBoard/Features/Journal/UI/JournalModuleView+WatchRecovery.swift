import LifeBoardContracts
import SwiftUI

extension JournalModuleView {
    func watchRecoveryTitle(_ reason: WatchCaptureRecoveryReason) -> String {
        switch reason {
        case .awaitingAudio: String(localized: "Waiting for recording")
        case .protectedDataUnavailable: String(localized: "Waiting for unlock")
        case .persistenceUnavailable: String(localized: "Couldn’t save entry")
        case .unsupportedSchema: String(localized: "Update needed")
        case .malformedPayload: String(localized: "Couldn’t read entry")
        }
    }

    func watchRecoveryMessage(_ reason: WatchCaptureRecoveryReason) -> String {
        switch reason {
        case .awaitingAudio: String(localized: "Keep both devices nearby, then try again.")
        case .protectedDataUnavailable: String(localized: "Unlock your iPhone, then try again.")
        case .persistenceUnavailable: String(localized: "Nothing was lost. Try again.")
        case .unsupportedSchema: String(localized: "Update LifeBoard on iPhone and Apple Watch.")
        case .malformedPayload: String(localized: "The transfer was incomplete.")
        }
    }

    func watchRecoverySymbol(_ reason: WatchCaptureRecoveryReason) -> String {
        switch reason {
        case .awaitingAudio: "waveform.badge.exclamationmark"
        case .protectedDataUnavailable: "lock.fill"
        case .persistenceUnavailable: "arrow.clockwise.circle"
        case .unsupportedSchema: "applewatch.and.arrow.forward"
        case .malformedPayload: "exclamationmark.triangle"
        }
    }
}

extension JournalModuleView {
    func openPrivacy() {
        Task { if await privacy.canOpenSettings() { showsPrivacy = true } }
    }

    var journalPrivacyGate: some View {
        ZStack {
            Color(SemanticColorTokens.foundationCanvas).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock.shield.fill")
                    .lifeboardFont(.heroDisplay)
                    .foregroundStyle(Color(SemanticColorTokens.foundationApricotInk))
                Text("Journal locked")
                    .font(.title2.weight(.semibold))
                Group {
                    switch privacy.state {
                    case .authenticating:
                        ProgressView("Unlocking…")
                    case .recoveryRequired(let message):
                        Text(message)
                    case .locked:
                        EmptyView()
                    case .unlocked:
                        EmptyView()
                    }
                }
                .font(.subheadline)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                .multilineTextAlignment(.center)
                if privacy.state != .authenticating {
                    Button("Unlock", systemImage: "faceid") {
                        Task {
                            await privacy.authenticateIfNeeded()
                            if privacy.state == .unlocked {
                                router?.journalDidUnlock()
                                await store.load()
                            }
                        }
                    }
                    .buttonStyle(.lifeBoardPrimaryCompact)
                    .controlSize(.large)
                }
                if case .recoveryRequired = privacy.state, privacy.canAuthenticate == false {
                    Button("Privacy settings", systemImage: "gearshape") { showsPrivacy = true }
                        .buttonStyle(.lifeBoardChip)
                        .accessibilityHint("Opens Journal privacy")
                }
            }
            .padding(28)
            .frame(maxWidth: 420)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journal.privacy.lock")
    }
}

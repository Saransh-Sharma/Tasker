import SwiftUI

/// Says why an answer about the journal was given without it, with the one
/// button that leads to the setting in the way.
struct EvaJournalGateNotice: View {
    /// Nil for an open journal: there is nothing to say.
    struct Copy: Equatable {
        let message: String
        let action: String

        init?(gate: JournalEvaGate) {
            switch gate {
            case .open:
                return nil
            case .locked:
                message = String(localized: "Your journal is locked for Eva.")
                action = String(localized: "Open Journal privacy")
            case .switchOff:
                message = String(localized: "Eva can’t read your journal.")
                action = String(localized: "Let Eva read")
            case .cloudGrantOff:
                message = String(localized: "Journal is off in Eva’s settings.")
                action = String(localized: "Turn on Journal")
            }
        }
    }

    private struct PrivacySession: Identifiable {
        let id = UUID()
        let controller: JournalPrivacyController
    }

    let gate: JournalEvaGate
    /// Backups are made in the journal itself, so those buttons lead there.
    let onOpenJournal: () -> Void

    @State private var privacySession: PrivacySession?
    @State private var showsEvaSettings = false

    var body: some View {
        if let copy = Copy(gate: gate) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Label(copy.message, systemImage: "book.closed")
                    .font(.lifeboard(.callout))
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                Button(copy.action, action: openSetting)
                    .buttonStyle(.lifeBoardChip)
            }
            .accessibilityElement(children: .contain)
            .sheet(item: $privacySession) { session in
                JournalPrivacySettingsView(
                    controller: session.controller,
                    onCreateBackup: { openJournal() },
                    onImportBackup: { openJournal() }
                )
            }
            .sheet(isPresented: $showsEvaSettings) {
                NavigationStack {
                    EvaCloudSettingsView()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Close") { showsEvaSettings = false }
                                    .keyboardShortcut(.cancelAction)
                            }
                        }
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
        }
    }

    private func openSetting() {
        guard gate != .cloudGrantOff else {
            showsEvaSettings = true
            return
        }
        // These settings can turn the lock off, so they open behind it, as
        // they do in the journal.
        Task { @MainActor in
            let controller = JournalPrivacyController()
            if await controller.canOpenSettings() {
                privacySession = PrivacySession(controller: controller)
            }
        }
    }

    private func openJournal() {
        privacySession = nil
        onOpenJournal()
    }
}

extension MessageView {
    /// Current evidence plus the journal days this answer was given.
    var citableEvidence: EvaAuthorizedEvidenceContext {
        EvaJournalEvidence.merging(renderModel.contextReceipt?.journalDays ?? [], into: authorizedLifeEvidence)
    }

    @ViewBuilder
    var journalGateNotice: some View {
        if let gate = renderModel.contextReceipt?.closedJournalGate {
            EvaJournalGateNotice(gate: gate) {
                onOpenNavigationTargetFromCard?(.journal)
            }
        }
    }
}

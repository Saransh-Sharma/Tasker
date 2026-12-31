import SwiftUI

/// The screen a person opens when they are worried they have lost something.
///
/// Deliberately built from calm open rows rather than diagnostic cards: the
/// first job is to answer "is my work still there?", and a wall of status
/// tiles answers that badly. Technical detail is available, but it lives behind
/// the diagnostics action rather than in front of someone who is anxious.
///
/// Every rebuild offered here regenerates a *derived* surface only. Canonical
/// entries, tasks and notes are never touched, and the copy says so at the
/// point of action rather than in a help article.
struct RecoveryCenterView: View {
    @Environment(\.lifeboardTokens) private var tokens

    let status: RecoveryStatus
    /// Re-reads the status, so a repaired row stops asking.
    let onRebuilt: () async -> Void
    let onExportDiagnostics: () -> Void

    @State private var runner = RecoveryRunner(actions: .live)
    @State private var previewDiagnostics = false

    private var spacing: SemanticSpacingTokens {
        tokens.spacing
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing.cardStackVertical) {
                headline
                storageCheck

                ForEach(status.areas) { area in
                    areaRow(area)
                    if area.id != status.areas.last?.id {
                        Divider().overlay(Color.lifeboard.strokeHairline)
                    }
                }

                if case .done(_, let receipt) = runner.phase {
                    Text(receipt)
                        .font(.footnote)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .accessibilityIdentifier("settings.recoveryCenter.receipt")
                        .padding(.top, 4)
                }

                diagnosticsRow
            }
            .padding(16)
            .lifeBoardClaySurface(.resting)
            .padding(.horizontal, spacing.screenHorizontal)
            .padding(.vertical, spacing.cardStackVertical)
        }
        .navigationTitle("Recovery")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("settings.recoveryCenter")
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(status.headline)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            Text("Checked \(status.generatedAt.formatted(date: .omitted, time: .shortened))")
                .font(.footnote)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.recoveryCenter.headline")
    }

    @ViewBuilder
    private func areaRow(_ area: RecoveryStatus.Area) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                indicator(for: area.health)
                VStack(alignment: .leading, spacing: 2) {
                    Text(area.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    Text(area.detail)
                        .font(.subheadline)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            if let recovery = area.recovery, runner.canRun(recovery) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(failureText(for: recovery) ?? recovery.reassurance)
                        .font(.footnote)
                        .foregroundStyle(failureText(for: recovery) == nil
                            ? Color.lifeboard.textTertiary
                            : Color.lifeboard.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        run(recovery)
                    } label: {
                        if runner.phase == .running(recovery) {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Rebuilding…")
                            }
                        } else if failureText(for: recovery) != nil {
                            Text("Try again")
                        } else {
                            Text(recovery.actionTitle)
                        }
                    }
                    .buttonStyle(.lifeBoardChip)
                    .disabled(runner.isRunning)
                    .accessibilityIdentifier("settings.recoveryCenter.\(area.id).action")
                }
                .padding(.leading, 22)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.recoveryCenter.area.\(area.id)")
    }

    /// Shape carries the state as well as color, so Differentiate Without Color
    /// still distinguishes healthy from degraded.
    private func indicator(for health: RecoveryStatus.Health) -> some View {
        Image(systemName: symbol(for: health))
            .font(.body)
            .foregroundStyle(tint(for: health))
            .accessibilityLabel(accessibilityLabel(for: health))
    }

    private func symbol(for health: RecoveryStatus.Health) -> String {
        switch health {
        case .healthy: return "checkmark.circle.fill"
        case .working: return "arrow.triangle.2.circlepath"
        case .attention: return "exclamationmark.circle"
        case .unavailable: return "pause.circle.fill"
        }
    }

    private func tint(for health: RecoveryStatus.Health) -> Color {
        switch health {
        case .healthy: return Color.lifeboard.statusSuccess
        case .working: return Color(SemanticColorTokens.inkSecondary)
        case .attention: return Color.lifeboard.statusWarning
        case .unavailable: return Color.lifeboard.statusWarning
        }
    }

    private func accessibilityLabel(for health: RecoveryStatus.Health) -> String {
        switch health {
        case .healthy: return String(localized: "Ready")
        case .working: return String(localized: "Updating")
        case .attention: return String(localized: "Check")
        case .unavailable: return String(localized: "Paused")
        }
    }

    private var storageCheck: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task {
                    await runner.checkStorage()
                    await onRebuilt()
                }
            } label: {
                if runner.checkingStorage {
                    ProgressView("Checking storage")
                } else {
                    Label("Check storage", systemImage: "internaldrive")
                }
            }
            .buttonStyle(.lifeBoardChip)
            .disabled(runner.isRunning)
            .accessibilityIdentifier("settings.recoveryCenter.checkStorage")
            if let result = runner.storageResult {
                Text(result).font(.footnote)
            }
        }
    }

    private var diagnosticsRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().overlay(Color.lifeboard.strokeHairline)
            DisclosureGroup("Preview diagnostics", isExpanded: $previewDiagnostics) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("App version, build, storage mode, reason and time of copy.")
                        .font(.footnote)
                    Button("Copy diagnostics", action: onExportDiagnostics)
                        .buttonStyle(.lifeBoardChip)
                        .accessibilityIdentifier("settings.recoveryCenter.diagnostics")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }

    private func failureText(for recovery: RecoveryStatus.Recovery) -> String? {
        guard case .failed(recovery, let message) = runner.phase else { return nil }
        return message
    }

    private func run(_ recovery: RecoveryStatus.Recovery) {
        Task {
            let succeeded = await runner.run(recovery)
            switch runner.phase {
            case .done(_, let message), .failed(_, let message):
                (succeeded ? Haptic.commit : Haptic.fail).play()
                AccessibilityNotification.Announcement(message).post()
            case .idle, .running:
                return
            }
            if succeeded { await onRebuilt() }
        }
    }
}

import LifeBoardUI
import SwiftUI
import UIKit

/// "Export everything": one file, handed to the system share sheet.
struct ExportEverythingSheet: View {
    @State private var model = ExportEverythingModel(
        archiver: DataControlSource.app()?.archiver,
        journal: JournalPrivacyController()
    )

    var body: some View {
        ComposerScaffold(
            title: String(localized: "Export everything"),
            cancelTitle: String(localized: "Close"),
            titleDisplayMode: .inline,
            detents: [.medium, .large],
            identifier: "settings.export.sheet"
        ) {
            ExportChoicesView(model: model)
            ExportActionView(model: model)
        } commit: {
            receipt
        }
        .sheet(item: $model.archive, onDismiss: { model.shareClosed() }) { archive in
            ArchiveShareSheet(url: archive.url) { model.shareFinished(completed: $0) }
        }
        // Presenting the share sheet does not count as leaving.
        .onDisappear { if model.archive == nil { model.close() } }
    }

    @ViewBuilder
    private var receipt: some View {
        if case .done(let message) = model.phase {
            ReceiptBar(
                ActionReceiptPresentation(message: message),
                undo: nil,
                destination: nil,
                onDismiss: { model.dismissReceipt() }
            )
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
    }
}

private struct ExportChoicesView: View {
    @Bindable var model: ExportEverythingModel

    var body: some View {
        ComposerSection {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Journal")
                        .lifeboardFont(.body)
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    Text(!model.isJournalUnlocked ? String(localized: "Locked")
                         : model.redactsJournal ? String(localized: "Dates only") : String(localized: "Included"))
                        .lifeboardFont(.support)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("settings.export.journal")
                Spacer(minLength: 0)
                if model.isJournalUnlocked == false {
                    Button("Unlock") { Task { await model.unlockJournal() } }
                        .buttonStyle(.lifeBoardPrimaryCompact)
                        .accessibilityIdentifier("settings.export.unlock")
                }
            }

            Toggle("Include sensitive names", isOn: $model.includesSensitiveNames)
                .toggleStyle(.lifeBoardClay)
                .accessibilityIdentifier("settings.export.sensitiveNames")
        }
        .disabled(model.isRunning)
    }
}

private struct ExportActionView: View {
    let model: ExportEverythingModel

    var body: some View {
        if case .running(let progress) = model.phase {
            VStack(spacing: 12) {
                ProgressView(value: progress)
                    .tint(Color.lifeboard(.accentPrimary))
                    .accessibilityLabel("Export")
                    .accessibilityIdentifier("settings.export.progress")
                Button { model.cancel() } label: {
                    DataControlButtonLabel(title: String(localized: "Cancel"))
                }
                .buttonStyle(.lifeBoardClay(.well, cornerRadius: Radius.pill))
                .accessibilityIdentifier("settings.export.cancel")
            }
        } else {
            if model.phase == .failed {
                Label(DataControlCopy.exportFailure, systemImage: "exclamationmark.circle")
                    .lifeboardFont(.support)
                    .foregroundStyle(Color.lifeboard(.statusWarning))
                    .accessibilityIdentifier("settings.export.failure")
            }
            Button("Export") { model.start() }
                .buttonStyle(.lifeBoardPrimary)
                .accessibilityIdentifier("settings.export.start")
        }
    }
}

/// A full-width label for the clay buttons on these screens.
struct DataControlButtonLabel: View {
    let title: String
    var color = Color(SemanticColorTokens.inkPrimary)

    var body: some View {
        Text(title)
            .lifeboardFont(.button)
            .foregroundStyle(color)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 12)
            .contentShape(Rectangle())
    }
}

private struct ArchiveShareSheet: UIViewControllerRepresentable {
    let url: URL
    let onFinish: @MainActor (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        let onFinish = onFinish
        controller.completionWithItemsHandler = { _, completed, _, _ in onFinish(completed) }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

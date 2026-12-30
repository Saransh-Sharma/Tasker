import LifeBoardUI
import SwiftUI

/// "Delete everything": where the data is, Export first beside Delete, then one
/// confirmation.
struct DeleteEverythingSheet: View {
    private struct Confirming: Identifiable {
        let id = UUID()
        let confirmation: DeletionConfirmation
    }

    @State private var model = DeleteEverythingModel(
        source: DataControlSource.app(),
        isJournalLockOn: { JournalPrivacyController().policy.requiresAuthentication },
        authenticator: SystemJournalLockAuthenticator(),
        restart: { await FirstRunRestart.start(keepsSyncedStore: $0) }
    )
    @State private var isExporting = false
    @State private var confirming: Confirming?

    var body: some View {
        ComposerScaffold(
            title: String(localized: "Delete everything"),
            cancelTitle: String(localized: "Close"),
            titleDisplayMode: .inline,
            identifier: "settings.deleteEverything.sheet",
            isDismissBlocked: model.canClose == false
        ) {
            content
        } commit: {
            EmptyView()
        }
        .task { if model.phase == .loading { await model.load() } }
        .sheet(isPresented: $isExporting) { ExportEverythingSheet() }
        .sheet(item: $confirming) { open in
            DeleteConfirmationView(model: model, confirmation: open.confirmation)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        case .unavailable:
            DeleteUnavailableView { await model.load() }
        case .ready(let found):
            DataPlacesView(found: found)
            choices
        case .deleting(let step):
            DeleteProgressView(step: step)
        case .stopped(let report):
            DeleteReportView(model: model, report: report)
        case .finished:
            DeleteProgressView(step: nil)
        }
    }

    /// The same style and size: neither is the suggested one.
    private var choices: some View {
        AdaptiveStack(spacing: 12) {
            Button { isExporting = true } label: {
                DataControlButtonLabel(title: String(localized: "Export first"))
            }
            .accessibilityIdentifier("settings.deleteEverything.exportFirst")
            Button { confirming = Confirming(confirmation: model.openConfirmation()) } label: {
                DataControlButtonLabel(title: String(localized: "Delete"), color: Color.lifeboard(.statusDanger))
            }
            .accessibilityIdentifier("settings.deleteEverything.delete")
        }
        .buttonStyle(.lifeBoardClay(.raised, cornerRadius: Radius.pill))
    }
}

/// "This iPhone", "iCloud", "Eva cloud account": only the ones that apply.
private struct DataPlacesView: View {
    let found: DataControlSource.Surroundings

    var body: some View {
        ComposerSection(String(localized: "Where it is")) {
            place(
                String(localized: "This \(DeviceNoun.current)"), DataControlCopy.deviceFact(found.inventory),
                icon: "iphone", id: "device"
            )
            if found.cloud != .off {
                place(String(localized: "iCloud"), DataControlCopy.cloudFact(found.cloud), icon: "icloud", id: "iCloud")
                if found.cloud == .unreachable {
                    Text(DataControlCopy.cloudRemedy)
                        .lifeboardFont(.support)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .accessibilityIdentifier("settings.deleteEverything.place.iCloud.remedy")
                }
            }
            if found.hasEvaAccount {
                place(String(localized: "Eva cloud account"), DataControlCopy.evaFact, icon: "sparkles", id: "eva")
            }
        }
    }

    private func place(_ title: String, _ fact: String, icon: String, id: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .lifeboardFont(.body)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                Text(fact)
                    .lifeboardFont(.support)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.deleteEverything.place.\(id)")
    }
}

private struct DeleteProgressView: View {
    let step: WipeStepID?

    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text(step.map(DataControlCopy.title(of:)) ?? String(localized: "Deleting…"))
                .lifeboardFont(.support)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
        }
        .frame(maxWidth: .infinity, minHeight: 160)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.deleteEverything.progress")
    }
}

/// What went, what did not, and the ways on.
private struct DeleteReportView: View {
    let model: DeleteEverythingModel
    let report: WipeReport

    private var steps: [WipeStepID] {
        WipeStepID.allCases.filter { report.removed.contains($0) || report.notRemoved.contains($0) }
    }

    var body: some View {
        ComposerSection(String(localized: "Not everything is deleted")) {
            ForEach(steps, id: \.self) { row($0) }
        }
        Button("Try again") { Task { await model.run() } }
            .buttonStyle(.lifeBoardPrimary)
            .accessibilityIdentifier("settings.deleteEverything.tryAgain")
        if let step = model.skippableStep(in: report) {
            Button { Task { await model.deleteTheRest(without: step) } } label: {
                DataControlButtonLabel(title: String(localized: "Delete the rest"), color: Color.lifeboard(.statusDanger))
            }
            .buttonStyle(.lifeBoardClay(.raised, cornerRadius: Radius.pill))
            .accessibilityIdentifier("settings.deleteEverything.deleteRest")
        } else if report.removed.contains(.records) {
            Button { Task { await model.startAgain() } } label: {
                DataControlButtonLabel(title: String(localized: "Start again"))
            }
            .buttonStyle(.lifeBoardClay(.raised, cornerRadius: Radius.pill))
            .accessibilityIdentifier("settings.deleteEverything.startAgain")
        }
    }

    private func row(_ step: WipeStepID) -> some View {
        let isGone = report.removed.contains(step)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(DataControlCopy.title(of: step))
                .lifeboardFont(.body)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            Spacer(minLength: 0)
            Text(DataControlCopy.outcome(of: step, in: report))
                .lifeboardFont(.support)
                .foregroundStyle(isGone ? Color(SemanticColorTokens.inkSecondary) : Color.lifeboard(.statusWarning))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.deleteEverything.report.\(step.rawValue)")
    }
}

private struct DeleteUnavailableView: View {
    let retry: @MainActor () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Couldn’t read your data.")
                .lifeboardFont(.body)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            Button("Try again") { Task { await retry() } }
                .buttonStyle(.lifeBoardPrimary)
                .accessibilityIdentifier("settings.deleteEverything.reload")
        }
    }
}

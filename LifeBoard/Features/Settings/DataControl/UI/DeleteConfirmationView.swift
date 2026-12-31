import LifeBoardUI
import SwiftUI

/// The one question, with real counts. Delete waits three seconds.
struct DeleteConfirmationView: View {
    let model: DeleteEverythingModel
    let confirmation: DeletionConfirmation

    @Environment(\.dismiss) private var dismiss
    @State private var secondsLeft = Int(DeletionConfirmation.holdsFor)
    @State private var found: DataControlSource.Surroundings?

    private var deleteTitle: String {
        secondsLeft > 0 ? String(localized: "Delete (\(secondsLeft))") : String(localized: "Delete")
    }

    var body: some View {
        PresentationScaffold(mode: .critical) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let found { words(found) }
                    if let notice = model.notice {
                        Text(notice)
                            .lifeboardFont(.support)
                            .foregroundStyle(Color.lifeboard(.statusWarning))
                            .accessibilityIdentifier("settings.deleteEverything.confirm.notice")
                    }
                    buttons
                }
                .padding(24)
            }
        }
        .presentationDetents([.medium, .large])
        // Kept here: the model moves on as soon as Delete is pressed.
        .onAppear { found = model.surroundings }
        .task { await countDown() }
    }

    @ViewBuilder
    private func words(_ found: DataControlSource.Surroundings) -> some View {
        Text(DataControlCopy.question(found.inventory))
            .lifeboardFont(.title3)
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("settings.deleteEverything.confirm.question")
        Text(DataControlCopy.consequence(found.cloud))
            .lifeboardFont(.body)
            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            .accessibilityIdentifier("settings.deleteEverything.confirm.consequence")
    }

    private var buttons: some View {
        AdaptiveStack(spacing: 12) {
            Button { dismiss() } label: { DataControlButtonLabel(title: String(localized: "Cancel")) }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("settings.deleteEverything.confirm.cancel")
            Button(role: .destructive) { delete() } label: {
                DataControlButtonLabel(
                    title: deleteTitle,
                    color: secondsLeft > 0 ? Color.lifeboard(.textTertiary) : Color.lifeboard(.statusDanger)
                )
                .monospacedDigit()
            }
            .disabled(secondsLeft > 0)
            .accessibilityIdentifier("settings.deleteEverything.confirm.delete")
        }
        .buttonStyle(.lifeBoardClay(.raised, cornerRadius: Radius.pill))
    }

    private func countDown() async {
        while Task.isCancelled == false {
            secondsLeft = confirmation.secondsLeft(at: Date())
            guard secondsLeft > 0 else { return }
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    private func delete() {
        Task {
            guard await model.confirm(confirmation) else {
                Haptic.fail.play()
                return
            }
            dismiss()
            await model.run()
        }
    }
}

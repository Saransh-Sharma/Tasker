import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// Asks whether the task is done, right where the session ended.
struct FocusFinishSection: View {
    let model: FocusFinishModel
    /// Runs once the task is saved as done.
    let onMarkedDone: () -> Void

    @State private var note = ""

    private var isSaving: Bool { model.phase == .saving }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(model.question.title)
                .lifeboardFont(.headline)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("focus.finish.title")

            AdaptiveStack(spacing: 12) {
                Button {
                    Task {
                        guard await model.markDone(note: note) else {
                            Haptic.fail.play()
                            return
                        }
                        Haptic.commit.play()
                        onMarkedDone()
                    }
                } label: {
                    Label("Mark done", systemImage: "checkmark")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.lifeBoardPrimaryCompact)
                .accessibilityIdentifier("focus.finish.markDone")

                Button {
                    Task {
                        if await model.keepOpen(note: note) { Haptic.settle.play() } else { Haptic.fail.play() }
                    }
                } label: {
                    Text("Keep it open")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.lifeBoardChip)
                .accessibilityIdentifier("focus.finish.keepOpen")
            }

            TextField("Add a note", text: $note, prompt: Text("Add a note").foregroundColor(Color(SemanticColorTokens.inkSecondary)), axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .lifeBoardClaySurface(.well, cornerRadius: Radius.field)
                .accessibilityIdentifier("focus.finish.note")

            if let message = model.errorMessage {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .accessibilityIdentifier("focus.finish.error")
            }
        }
        .disabled(isSaving)
        .padding(16)
        .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("focus.finish")
    }
}

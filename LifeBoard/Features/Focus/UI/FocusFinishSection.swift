import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// Asks whether the task is done, right where the session ended.
struct FocusFinishSection: View {
    let model: FocusFinishModel
    /// Runs once the task is saved as done.
    let onMarkedDone: () -> Void

    @State private var note = ""
    @State private var showNextStep = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isSaving: Bool { model.phase == .saving }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // The saved session above already shows the task and elapsed time.
            Text("Is this task done?")
                .accessibilityValue(Text(model.question.title))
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
                    oneLine(Label("Mark done", systemImage: "checkmark"))
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.lifeBoardPrimaryCompact)
                .accessibilityIdentifier("focus.finish.markDone")

                Button {
                    Task {
                        if await model.keepOpen(note: note, showNextStep: showNextStep) { Haptic.settle.play() } else { Haptic.fail.play() }
                    }
                } label: {
                    oneLine(Text("Keep it open"))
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
                .disabled(model.noteSaved)
                .accessibilityIdentifier("focus.finish.note")

            if !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Toggle("Show as next step", isOn: $showNextStep)
                    .toggleStyle(.lifeBoardClay)
                    .frame(minHeight: 44)
                    .accessibilityHint("Shows on Home and in Focus if kept open")
            }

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

    /// Holds a label at its own width, so the row stacks before a word wraps.
    /// The largest sizes are stacked already and may need a second line.
    private func oneLine(_ label: some View) -> some View {
        let fits = dynamicTypeSize.isAccessibilitySize == false
        return label
            .lineLimit(fits ? 1 : nil)
            .fixedSize(horizontal: fits, vertical: false)
    }
}

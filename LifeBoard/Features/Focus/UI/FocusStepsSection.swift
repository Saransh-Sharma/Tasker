import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// The task's steps, checkable while the clock runs. Each tick is saved at once.
struct FocusStepsSection: View {
    @Binding var steps: [FocusStep]
    let tasks: FocusTaskCapability

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(steps) { step in
                HStack(spacing: 8) {
                    CompletionControl(isComplete: step.isDone, title: step.title, onCommit: { isDone in
                        await save(step.id, isDone: isDone)
                    })
                    .accessibilityIdentifier("focus.step.\(step.id.uuidString)")
                    Text(step.title)
                        .font(.body)
                        .foregroundStyle(Color(step.isDone ? SemanticColorTokens.inkSecondary : SemanticColorTokens.inkPrimary))
                        .fixedSize(horizontal: false, vertical: true)
                        // The control already speaks the title.
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("focus.steps")
    }

    private func save(_ id: UUID, isDone: Bool) async -> Bool {
        guard await tasks.setCompletion(taskID: id, to: isDone) else { return false }
        if let index = steps.firstIndex(where: { $0.id == id }) { steps[index].isDone = isDone }
        return true
    }
}

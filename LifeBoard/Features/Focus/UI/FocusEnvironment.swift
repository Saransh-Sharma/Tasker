import SwiftUI

extension EnvironmentValues {
    /// Starts focus on a task. Nil where the focus commands are not wired.
    @Entry var focusQuickStart: FocusQuickStart? = nil
    /// What Focus may do to its task. Nil hides the steps and "Mark done".
    @Entry var focusTasks: FocusTaskCapability? = nil
}

extension EnvironmentValues {
    @Entry var resumeFocusSession: @Sendable (UUID) async -> FocusSessionV2? = { _ in nil }
}

struct FocusReturnLine: View {
    let taskID: UUID
    @Environment(\.resumeFocusSession) private var read
    @State private var step: String?
    @AppStorage private var marker: String?

    init(taskID: UUID) {
        self.taskID = taskID
        _marker = AppStorage(FocusReturn.key(taskID))
    }

    var body: some View {
        Group {
            if let step {
                Label(step, systemImage: "arrow.turn.down.right")
                    .lifeboardFont(.support)
                    .lineLimit(2)
                    .accessibilityLabel("Pick up here. \(step)")
                    .accessibilityIdentifier("focus.pickUpHere")
            }
        }
        .task(id: marker) {
            step = nil
            guard let marker, let id = UUID(uuidString: marker),
                  let session = await read(id), !Task.isCancelled else { return }
            step = FocusReturn.step(in: session, for: taskID, marked: id)
        }
    }
}

import Combine
import SwiftUI
import UIKit

/// Plan's hardware keys. Buttons rather than key handlers, so holding ⌘ lists
/// them by name; drawn at no size, because each action has a visible control.
struct PlanKeyboardShortcuts: View {
    /// Plan is the root in front. Roots behind it stay mounted.
    let isActive: Bool
    let moveTargets: [UUID]
    let onNewTask: (() -> Void)?
    let onMoved: @MainActor () -> Void
    @Environment(\.planRequestMove) private var requestMove
    /// Space belongs to the text being typed, in Plan or in the composer.
    @State private var isTyping = false

    var body: some View {
        ZStack {
            if let onNewTask {
                Button("New task", action: onNewTask)
                    .keyboardShortcut(.space, modifiers: [])
                    .disabled(isActive == false || isTyping)
            }
            Button("Move…") { requestMove?.open(moveTargets, onMoved: onMoved) }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(isActive == false || moveTargets.isEmpty || requestMove == nil)
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
        .onReceive(typing(UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification)) { _ in
            isTyping = true
        }
        .onReceive(typing(UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification)) { _ in
            isTyping = false
        }
    }

    private func typing(_ field: Notification.Name, _ view: Notification.Name) -> Publishers.Merge<NotificationCenter.Publisher, NotificationCenter.Publisher> {
        NotificationCenter.default.publisher(for: field)
            .merge(with: NotificationCenter.default.publisher(for: view))
    }
}

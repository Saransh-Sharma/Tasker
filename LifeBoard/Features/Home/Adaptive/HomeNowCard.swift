import LifeBoardContracts
import LifeBoardDomain
import SwiftUI

/// The Now card: one label, a title, one fact and one button. A task also has
/// its circle and opens on a tap, because the task list below leaves it out.
struct HomeNowCard: View {
    let label: String
    let symbol: String
    let title: String
    let fact: String?
    let actionTitle: String
    let palette: DaypartPalette
    /// Set for a task that can be completed and opened from here.
    var taskID: UUID?
    var onComplete: () async -> Bool = { false }
    var onOpenTask: () -> Void = {}
    /// Offered for a dose only.
    var onHide: (() -> Void)?
    var isBusy = false
    var failureMessage: String?
    let onAction: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 0) {
                if let taskID {
                    CompletionControl(isComplete: false, title: title) { _ in await onComplete() }
                        .accessibilityIdentifier("home.taskCheckbox.\(taskID.uuidString)")
                        .padding(.leading, -8)
                        .padding(.trailing, 4)
                    Button(action: onOpenTask) { text }
                        .buttonStyle(.plain)
                        .lifeBoardTransitionSource("route.task.\(taskID.uuidString)")
                        .accessibilityHint("Opens the task")
                        .accessibilityIdentifier("home.task.\(taskID.uuidString)")
                } else {
                    text.accessibilityElement(children: .combine)
                }
                if let onHide {
                    Menu {
                        Button("Hide for today", systemImage: "sun.horizon", action: onHide)
                    } label: {
                        Image(systemName: "ellipsis")
                            .foregroundStyle(palette.color(for: .foregroundSecondary))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Options for \(title)")
                    .accessibilityIdentifier("home.hero.options")
                }
            }

            Button(action: onAction) {
                // The title keeps the capsule's width while progress shows.
                Text(actionTitle)
                    .opacity(isBusy ? 0 : 1)
                    .overlay { if isBusy { ProgressView() } }
            }
            .buttonStyle(.lifeBoardPrimaryCompact)
            .disabled(isBusy)
            .accessibilityLabel(actionTitle)
            .accessibilityValue(isBusy ? String(localized: "Starting") : "")

            if let failureMessage {
                Label(failureMessage, systemImage: "exclamationmark.circle")
                    .lifeboardFont(.meta)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("home.hero.failure")
            }
        }
        .foregroundStyle(palette.color(for: .foreground))
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.hero")
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(label, systemImage: symbol)
                .lifeboardFont(.meta)
                .foregroundStyle(palette.color(for: .foregroundSecondary))
            Text(title)
                .lifeboardFont(.headline)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let fact {
                Text(fact)
                    .lifeboardFont(.support)
                    .monospacedDigit()
                    .foregroundStyle(palette.color(for: .foregroundSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

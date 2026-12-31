import SwiftUI

/// Plan › Week's one way in: "Review week" until the week due is reviewed, then
/// "Plan week".
struct WeeklyDoorCard: View {
    let onReview: () -> Void
    let onPlan: () -> Void

    @Environment(\.weeklyFlow) private var weeklyFlow
    /// Nil until the week is first read. The verb is only drawn once known, so
    /// it never changes under a thumb.
    @State private var door: WeeklyDoor?
    @State private var isReading = true
    @State private var fact: String?
    @State private var reloads = 0

    var body: some View {
        OptionFlow(spacing: 12) {
            Button(door?.title ?? String(localized: "This week"), systemImage: symbol, action: open)
                .disabled(isReading)
                .buttonStyle(.lifeBoardPrimaryCompact)
                .lifeBoardTransitionSource("route.weekly.week")
                .accessibilityIdentifier("plan.week.openWorkspace")
            if let fact {
                Text(fact)
                    .lifeboardFont(.support)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan.week.operatingLayer")
        // Coming back from the review runs `onAppear`, not a fresh view.
        .onAppear {
            isReading = true
            reloads += 1
        }
        .task(id: reloads) { await load() }
    }

    private func open() {
        switch door {
        case .review: onReview()
        case .plan: onPlan()
        case nil: break
        }
    }

    private var symbol: String {
        switch door {
        case .review: "checklist"
        case .plan: "arrow.right.circle.fill"
        case nil: "calendar"
        }
    }

    /// If the week cannot be read the door keeps its last verb, or plans.
    private func load() async {
        var found: (door: WeeklyDoor, fact: String?)?
        if let weeklyFlow { found = try? await weeklyFlow.repository.door(for: weeklyFlow.weeks()) }
        guard _Concurrency.Task.isCancelled == false else { return }
        door = found?.door ?? door ?? .plan
        fact = found?.fact
        isReading = false
    }
}

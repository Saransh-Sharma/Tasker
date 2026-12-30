import SwiftUI

struct FitReasonView: View {
    let draft: FitDraft
    let preview: (FitDraft.Suggestion) -> Void
    @State private var expanded = false

    private func duration(_ seconds: TimeInterval) -> String {
        Duration.seconds((seconds / 60).rounded() * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DisclosureGroup(isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(draft.day.tasks.filter { draft.destination(of: $0.id) == .today }) { task in
                        LabeledContent(task.title, value: FitDraft.estimate(task).map(duration) ?? String(localized: "No estimate"))
                    }
                    ForEach(draft.day.fixed) { event in
                        Label(FitCopy.fixed(event), systemImage: "calendar")
                    }
                }
                .lifeboardFont(.support)
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .padding(.vertical, 8)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("How it adds up").lifeboardFont(.body)
                    let fit = draft.fit
                    if fit.hasWorkingHours, fit.work == 0, fit.missingEstimateCount > 0 {
                        Text("\(duration(fit.timeLeft)) available")
                            .lifeboardFont(.support).monospacedDigit()
                    } else if fit.hasWorkingHours {
                        Text("\(duration(fit.work)) estimated · \(duration(fit.timeLeft)) available")
                            .lifeboardFont(.support).monospacedDigit()
                    } else if fit.work > 0 {
                        Text("\(duration(fit.work)) estimated")
                            .lifeboardFont(.support).monospacedDigit()
                    }
                }
                .frame(minHeight: 44)
            }
            ForEach(draft.suggestions) { proposal in
                Button { preview(proposal) } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(proposal.title).lifeboardFont(.body)
                            let names = draft.day.tasks.filter { proposal.ids.contains($0.id) }.map(\.title)
                            Text("Tomorrow · \(names.joined(separator: ", "))")
                                .lifeboardFont(.support)
                                .foregroundStyle(Color.lifeboard(.textSecondary))
                        }
                        Spacer()
                        Image(systemName: "arrow.right").accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Preview these moves")
            }
        }
        .foregroundStyle(Color.lifeboard(.textPrimary))
        .padding(12)
        .background(Color.lifeboard(.bgElevated), in: RoundedRectangle(cornerRadius: Radius.card))
        .accessibilityIdentifier("plan.fit.explanation")
    }
}

import SwiftUI

/// Which backlog tasks can be dragged onto the week beside them.
enum PlanWeekBacklog {
    /// Waiting, paused, reference and archived work is left to the Backlog
    /// lens: given a day it would still not show on that day.
    private static let placeable: [BacklogGroup] = [.inbox, .thisWeek, .nextWeek, .later, .someday]

    static func sections(
        _ groups: [BacklogGroup: [PlanningTaskSummary]],
        weekDays: [PlanningDay],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [PlanBacklogGrouping.Entry] {
        var offered: [BacklogGroup: [PlanningTaskSummary]] = [:]
        for group in placeable {
            offered[group] = (groups[group] ?? []).filter { task in
                guard let day = PlanDayProjectionInputs.effectivePlanningDay(for: task, calendar: calendar) else { return true }
                return weekDays.contains { $0.isSameDay(as: day) } == false
            }
        }
        return PlanBacklogGrouping.sections(offered, now: now, calendar: calendar)
    }
}

/// The backlog beside the week. Its rows are the ones the week's days already
/// accept, so a drop moves the task as any other drag onto a day does.
struct PlanWeekBacklogPane<Row: View>: View {
    let store: PlanStore
    @FocusState.Binding var focusedTaskID: UUID?
    @ViewBuilder let row: (PlanningTaskSummary) -> Row

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                PlanSectionHeader("Backlog", systemImage: "tray.full")
                if let backlog = store.backlogSnapshot {
                    list(PlanWeekBacklog.sections(backlog.groups, weekDays: store.weekSnapshot?.days.map(\.day) ?? []))
                } else {
                    PlanBacklogSkeleton()
                }
            }
            .padding(16)
        }
        .planPane(String(localized: "Backlog"), identifier: "plan.pane.backlog")
    }

    @ViewBuilder
    private func list(_ sections: [PlanBacklogGrouping.Entry]) -> some View {
        if sections.isEmpty {
            PlanEmptyCard(title: String(localized: "Backlog clear"), detail: nil, symbol: "checkmark.seal")
        }
        ForEach(sections) { section in
            Text(title(section.id))
                .lifeboardFont(.support)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 8)
            ForEach(section.tasks) { task in
                row(task)
                    .focusable()
                    .focused($focusedTaskID, equals: task.id)
            }
        }
    }

    private func title(_ section: PlanBacklogGrouping.Section) -> String {
        guard case .group(let group) = section else { return String(localized: "From earlier") }
        switch group {
        case .inbox: return String(localized: "Inbox")
        case .thisWeek: return String(localized: "This week")
        case .nextWeek: return String(localized: "Next week")
        case .someday: return DecisionDestination.someday.title
        default: return String(localized: "Later")
        }
    }
}

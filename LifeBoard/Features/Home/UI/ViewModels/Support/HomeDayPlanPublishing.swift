import Foundation
import LifeBoardContracts
import LifeBoardDomain

extension TaskListWidgetSnapshotService {
    /// Writes the day plan widget's own snapshot beside the task list's, from
    /// the same plans and the same moment, then hands the task snapshot on.
    /// Home's Now card and the widget read one selector, so they name one task.
    func publishingDayPlan(
        _ snapshot: TaskListWidgetSnapshot, plans: [PlanningTaskSummary], now: Date
    ) -> TaskListWidgetSnapshot {
        DayPlanWidgetSnapshot.publish(
            now: now,
            finishedToday: snapshot.doneTodayCount,
            isClosed: DayLoopClosureLog().closedStamps().contains(DayLoopClosureLog.stamp(for: now)),
            canRead: plans.isEmpty == false || snapshot.openTaskPool.isEmpty
        ) {
            .init(
                ready: NowTaskPool.today(in: plans, now: $0).ready,
                estimates: TodaysOpenTasks.all(in: plans, on: $0).map(\.estimatedDuration)
            )
        }
        return snapshot
    }
}

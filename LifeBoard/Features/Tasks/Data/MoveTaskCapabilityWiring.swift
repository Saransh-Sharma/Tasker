import CoreData
import Foundation

extension MoveTaskCapability {
    init(container: NSPersistentContainer, planning: CoreDataPlanningRepository) {
        self.init(
            useCase: MoveTaskUseCase(
                reader: CoreDataMovableTaskReader(container: container, planning: planning),
                ledger: planning
            ),
            freeWindows: { now in await Self.freeWindows(now: now, planning: planning) }
        )
    }

    /// The same day Plan and Home derive, so all three agree on what is free.
    private static func freeWindows(now: Date, planning: CoreDataPlanningRepository) async -> [FreeWindow] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start),
              let tasks = try? await planning.fetchOpenPlanningTasks(),
              let blocks = try? await planning.fetchTimeBlocks(from: start, to: end),
              let context = try? await planning.fetchCommitments(from: start, to: end) else { return [] }
        let profiles = (try? await planning.fetchWorkingHoursProfiles()) ?? []
        return PlanDayProjectionInputs(
            tasks: tasks,
            allBlocks: blocks,
            workingProfile: profiles.first(where: \.isDefault) ?? profiles.first ?? PlanStore.defaultWorkingProfile(),
            calendarContext: context,
            calendarState: .fresh(fetchedAt: context.fetchedAt),
            calendar: calendar,
            now: now
        )
        .snapshot(for: PlanningDay(date: now, timeZone: calendar.timeZone, calendar: calendar))
        .freeWindows
    }
}

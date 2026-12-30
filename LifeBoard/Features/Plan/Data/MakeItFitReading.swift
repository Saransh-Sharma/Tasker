import CoreData
import Foundation
import LifeBoardDomain

extension MakeItFitCapability {
    init(planning: CoreDataPlanningRepository) {
        let plan = FitPlanUseCase(moves: planning.moveTasks, ledger: planning)
        let tasks = CoreDataTaskDefinitionRepository(container: planning.container)
        self.init(
            plan: plan,
            load: { now in try await Self.today(now: now, planning: planning, plan: plan) },
            loadCapacity: { day, now in try await Self.capacity(on: day, now: now, planning: planning) },
            setEstimate: { taskID, duration in try await Self.save(duration, for: taskID, in: tasks) },
            titles: { taskIDs in
                let open = try await planning.fetchOpenPlanningTasks().filter { taskIDs.contains($0.id) }
                return Dictionary(open.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
            }
        )
    }

    /// The day Home and Plan derive, so all three count the same tasks.
    private static func today(
        now: Date,
        planning: CoreDataPlanningRepository,
        plan: FitPlanUseCase
    ) async throws -> FitDay {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(24 * 60 * 60)
        // Two days in one read: tomorrow's first event is shown beside a task
        // that goes there.
        let end = calendar.date(byAdding: .day, value: 2, to: start) ?? tomorrow
        let inputs = try await projection(from: start, to: end, now: now, calendar: calendar, planning: planning)
        let open = inputs.tasks
        let snapshot = inputs.snapshot(for: PlanningDay(date: now, timeZone: calendar.timeZone, calendar: calendar))
        let next = inputs.snapshot(for: PlanningDay(date: tomorrow, timeZone: calendar.timeZone, calendar: calendar))

        let tasks = HomeDayFacts.openTasks(in: open, plan: snapshot, now: now, calendar: calendar)
        let counts = Dictionary(
            try await plan.moves.tasks(ids: tasks.map(\.id)).map { ($0.id, $0.state.moveCount) },
            uniquingKeysWith: { first, _ in first }
        )
        let asking = Set(counts.filter { ThirdMove.asks(moveCount: $0.value) }.keys)
        return FitDay(
            now: now,
            tasks: tasks,
            blocks: snapshot.blocks,
            fixed: snapshot.commitments.filter { $0.endAt > now }.sorted { $0.startAt < $1.startAt },
            workingHours: snapshot.workingIntervals,
            moveCounts: counts,
            movedSince: try await plan.movedSince(asking, now: now),
            firstTomorrow: next.commitments.min { $0.startAt < $1.startAt }
        )
    }

    /// No moves, receipts or suggestions are read while a draft is being typed.
    private static func capacity(on day: Date, now: Date, planning: CoreDataPlanningRepository) async throws -> FitCapacity? {
        let calendar = Calendar.current
        guard let end = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
        let inputs = try await projection(from: day, to: end, now: now, calendar: calendar, planning: planning)
        let snapshot = inputs.snapshot(for: PlanningDay(date: day, timeZone: calendar.timeZone, calendar: calendar))
        let tasks = HomeDayFacts.openTasks(in: inputs.tasks, plan: snapshot, now: day, calendar: calendar)
        return FitCapacity(FitDay(
            now: day, tasks: tasks, blocks: snapshot.blocks, fixed: snapshot.commitments,
            workingHours: snapshot.workingIntervals
        ), calendar: calendar)
    }

    private static func projection(
        from start: Date, to end: Date, now: Date, calendar: Calendar, planning: CoreDataPlanningRepository
    ) async throws -> PlanDayProjectionInputs {
        let open = try await planning.fetchOpenPlanningTasks()
        let blocks = try await planning.fetchTimeBlocks(from: start, to: end)
        let context = try await planning.fetchCommitments(from: start, to: end)
        let profiles = try await planning.fetchWorkingHoursProfiles()
        return PlanDayProjectionInputs(
            tasks: open,
            allBlocks: blocks,
            workingProfile: profiles.first(where: \.isDefault) ?? profiles.first ?? PlanStore.defaultWorkingProfile(),
            calendarContext: context,
            calendarState: .fresh(fetchedAt: context.fetchedAt),
            calendar: calendar,
            now: now
        )
    }

    private static func save(
        _ duration: TimeInterval, for taskID: UUID, in tasks: CoreDataTaskDefinitionRepository
    ) async throws {
        let stored: TaskDefinition? = try await withCheckedThrowingContinuation { continuation in
            tasks.fetchTaskDefinition(id: taskID) { continuation.resume(with: $0) }
        }
        guard var task = stored else { throw PlanningPersistenceError.taskNotFound(taskID) }
        task.estimatedDuration = duration
        task.updatedAt = Date()
        let changed = task
        let _: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
            tasks.update(changed) { continuation.resume(with: $0) }
        }
        let payload = HomeTaskMutationPayload(reason: .updated, source: "makeItFit", taskID: taskID)
        TaskNotificationDispatcher.postOnMain(name: .homeTaskMutation, userInfo: payload.userInfo)
    }
}

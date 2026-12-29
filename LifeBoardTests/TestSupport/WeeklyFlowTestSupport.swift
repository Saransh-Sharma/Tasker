import CoreData
import LifeBoardDomain
import XCTest
@testable import LifeBoard

/// The real task, plan, outcome, review and planning stores, in memory: the
/// week's promises are about what ends up stored and what one Undo puts back.
final class WeeklyFlowTestStore: @unchecked Sendable {
    let tasks: CoreDataTaskDefinitionRepository
    let planning: CoreDataPlanningRepository
    let moves: MoveTaskUseCase
    let plans: CoreDataWeeklyPlanRepository
    let reviews: CoreDataWeeklyReviewRepository
    let outcomes: CoreDataWeeklyOutcomeRepository
    let notes: CoreDataReflectionNoteRepository
    let friction: CoreDataFrictionFindingRepository
    let repository: StoredWeeklyFlowRepository
    let calendar = Calendar.current

    init(defaults: UserDefaults) throws {
        let container = NSPersistentContainer(name: "WeeklyFlowTestStore", managedObjectModel: try PersistenceTestModel.model())
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var failure: Error?
        container.loadPersistentStores { failure = $1 }
        if let failure { throw failure }
        // As the app does, so a read after a save sees the save.
        container.viewContext.automaticallyMergesChangesFromParent = true
        tasks = CoreDataTaskDefinitionRepository(container: container)
        planning = CoreDataPlanningRepository(container: container)
        moves = MoveTaskUseCase(container: container, planning: planning)
        plans = CoreDataWeeklyPlanRepository(container: container)
        reviews = CoreDataWeeklyReviewRepository(container: container)
        outcomes = CoreDataWeeklyOutcomeRepository(container: container)
        notes = CoreDataReflectionNoteRepository(container: container)
        friction = CoreDataFrictionFindingRepository(container: container)
        repository = StoredWeeklyFlowRepository(
            plans: plans,
            outcomes: outcomes,
            reviews: reviews,
            completeReview: CompleteWeeklyReviewUseCase(
                reviewMutationRepository: CoreDataWeeklyReviewMutationRepository(container: container)
            ),
            drafts: UserDefaultsWeeklyReviewDraftStore(defaults: defaults),
            tasks: tasks,
            planning: planning,
            moves: moves,
            notes: notes,
            friction: friction,
            sources: StoredWeeklyFlowRepository.Sources()
        )
    }

    /// The week in progress is reviewed and the next one planned, whatever day
    /// the tests run on.
    var weeks: WeeklyFlowWeeks {
        let current = XPCalculationService.startOfWeek(
            for: Date(), startingOn: WorkspacePreferencesStore.shared.load().weekStartsOn
        )
        return .planning(from: calendar.date(byAdding: .day, value: 7, to: current)!, calendar: calendar)
    }

    func makeTask(_ title: String, due: Date? = nil) async throws -> UUID {
        var request = CreateTaskDefinitionRequest(title: title, projectID: ProjectConstants.inboxProjectID)
        request.plannedDate = weeks.reviewed.start
        request.dueDate = due
        let task: TaskDefinition = try await withCheckedThrowingContinuation { continuation in
            tasks.create(request: request) { continuation.resume(with: $0) }
        }
        return task.id
    }

    func plan(startingAt start: Date) async throws -> WeeklyPlan? {
        try await withCheckedThrowingContinuation { continuation in
            plans.fetchPlan(forWeekStarting: start) { continuation.resume(with: $0) }
        }
    }

    func savePlan(startingAt start: Date) async throws -> WeeklyPlan {
        let plan = WeeklyPlan(weekStartDate: start, weekEndDate: start.addingTimeInterval(6 * 86_400))
        return try await withCheckedThrowingContinuation { continuation in
            plans.savePlan(plan) { continuation.resume(with: $0) }
        }
    }

    func review(of plan: WeeklyPlan) async throws -> WeeklyReview? {
        try await withCheckedThrowingContinuation { continuation in
            reviews.fetchReview(weeklyPlanID: plan.id) { continuation.resume(with: $0) }
        }
    }

    func saveReview(_ review: WeeklyReview) async throws {
        let _: WeeklyReview = try await withCheckedThrowingContinuation { continuation in
            reviews.saveReview(review) { continuation.resume(with: $0) }
        }
    }

    func appliedReceipts() async throws -> [PlanningReceiptRecord] {
        try await planning.fetchMutationReceipts(since: nil).filter { $0.state == .applied }
    }
}

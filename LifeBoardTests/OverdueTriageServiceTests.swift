import XCTest
import SwiftUI
@testable import LifeBoard

final class OverdueTriageServiceTests: XCTestCase {
    private let service = OverdueTriageService()

    func testBuildSuggestionReturnsNilForFewerThanThreeOpenOverdueTasks() {
        let tasks = [
            overdueTask(title: "One", priority: .none),
            overdueTask(title: "Two", priority: .low)
        ]

        XCTAssertNil(service.buildSuggestion(from: tasks, now: Date()))
    }

    func testBuildSuggestionAppliesPriorityBuckets() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let calendar = Calendar.current
        let expectedTomorrow = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        let expectedNextWeek = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 7, to: now) ?? now)

        let noneTask = overdueTask(title: "p0", priority: .none)
        let lowTask = overdueTask(title: "p1", priority: .low)
        let highTask = overdueTask(title: "p2", priority: .high)
        let maxTask = overdueTask(title: "p3", priority: .max)

        let suggestion = service.buildSuggestion(from: [noneTask, lowTask, highTask, maxTask], now: now)

        guard let envelope = suggestion?.envelope else {
            return XCTFail("Expected overdue triage suggestion")
        }
        XCTAssertEqual(envelope.schemaVersion, 2)
        XCTAssertEqual(envelope.commands.count, 3)

        // Rule: a move keeps a deadline still ahead, so moving a task to another
        // day is `deferTask`. This was `updateTask`, which wrote the deadline.
        var dayByTask: [UUID: Date] = [:]
        for command in envelope.commands {
            guard case let .deferTask(taskID, targetDate, _) = command else {
                return XCTFail("Expected deferTask commands only")
            }
            dayByTask[taskID] = targetDate
        }

        XCTAssertEqual(dayByTask[noneTask.id], expectedNextWeek)
        XCTAssertEqual(dayByTask[lowTask.id], expectedNextWeek)
        XCTAssertEqual(dayByTask[highTask.id], expectedTomorrow)
        XCTAssertNil(dayByTask[maxTask.id])

        let summary = suggestion?.summaryLines.joined(separator: " | ") ?? ""
        XCTAssertTrue(summary.contains("next week"))
        XCTAssertTrue(summary.contains("tomorrow"))
        XCTAssertTrue(summary.contains("tasks today") || summary.contains("task today"))
    }

    private func overdueTask(title: String, priority: TaskPriority) -> TaskDefinition {
        TaskDefinition(
            id: UUID(),
            title: title,
            priority: priority,
            dueDate: Calendar.current.date(byAdding: .day, value: -1, to: Date()),
            isComplete: false
        )
    }
}

@MainActor
final class OverdueRescueDeckTests: XCTestCase {
    private final class UpdateRequestCapture: @unchecked Sendable {
        var request: UpdateTaskDefinitionRequest?
    }

    private final class DeleteRequestCapture: @unchecked Sendable {
        var taskID: UUID?
    }

    private final class PlanningMetadataCapture: @unchecked Sendable {
        var writes: [[PlanningTaskMetadata]] = []
        var error: Error?
    }

    func testLaunchCoordinatorOwnsNormalAndDayRescueRunsIndependently() {
        let referenceDate = fixedDate()
        let overdue = rescueTask(
            title: "Overdue run",
            priority: .high,
            dueDate: Calendar.current.date(byAdding: .day, value: -16, to: referenceDate)!
        )
        let today = rescueTask(
            title: "Today run",
            priority: .low,
            dueDate: referenceDate
        )
        let coordinator = OverdueRescueLaunchCoordinator()
        let home = OverdueRescueLaunchContext.home(referenceDate: referenceDate)

        coordinator.begin(home)
        XCTAssertEqual(coordinator.launcherState, .loading)
        XCTAssertEqual(coordinator.presentation, home)
        coordinator.present(plan: nil, tasksByID: [overdue.id: overdue], context: home)
        XCTAssertTrue(coordinator.isPresented)
        XCTAssertEqual(Set(coordinator.presentedTasksByID.keys), [overdue.id])

        let dayRescue = OverdueRescueLaunchContext.universalInputDayRescue(referenceDate: referenceDate)
        coordinator.begin(dayRescue, dayRescueTasksByID: [today.id: today])
        coordinator.present(plan: nil, tasksByID: [today.id: today], context: dayRescue)
        XCTAssertEqual(Set(coordinator.presentedTasksByID.keys), [today.id])
        XCTAssertTrue(coordinator.normalTasksByID.isEmpty)
    }

    func testLaunchCoordinatorFailureAndDismissClearPresentationWithoutInventingARun() {
        let coordinator = OverdueRescueLaunchCoordinator()
        let context = OverdueRescueLaunchContext.home(referenceDate: fixedDate())
        coordinator.begin(context)
        coordinator.fail("Repository unavailable")

        XCTAssertEqual(coordinator.launcherState, .failed("Repository unavailable"))
        XCTAssertEqual(coordinator.presentation, context, "Failure remains retryable in place.")
        XCTAssertNil(coordinator.lastBatchRunID)

        coordinator.dismiss()
        XCTAssertEqual(coordinator.launcherState, .idle)
        XCTAssertNil(coordinator.presentation)
        XCTAssertNil(coordinator.referenceDate)
        XCTAssertTrue(coordinator.presentedTasksByID.isEmpty)
    }

    func testLaunchCoordinatorKeepsAppliedRunIdentityUntilExplicitReplacement() {
        let coordinator = OverdueRescueLaunchCoordinator()
        let first = UUID()
        let second = UUID()
        coordinator.lastBatchRunID = first
        XCTAssertEqual(coordinator.lastBatchRunID, first)
        coordinator.lastBatchRunID = second
        XCTAssertEqual(coordinator.lastBatchRunID, second)
    }

    func testDeckIncludesStaleOverdueAndCapsSprint() {
        let now = fixedDate()
        let tasks = (0..<18).map { index in
            rescueTask(
                title: "Task \(index)",
                priority: index == 0 ? .max : .low,
                dueDate: Calendar.current.date(byAdding: .day, value: -16, to: now)!
            )
        }
        let viewModel = makeViewModel(tasks: tasks)

        XCTAssertEqual(viewModel.allCount, 18)
        XCTAssertEqual(viewModel.cards.count, OverdueRescueViewModel.sprintLimit)
        XCTAssertEqual(viewModel.state, .active)
    }

    func testDeckExcludesSubtasksBecauseTimelineDoesNotRenderThem() {
        var subtask = rescueTask(
            title: "Hidden child",
            priority: .high,
            dueDate: Calendar.current.date(byAdding: .day, value: -16, to: fixedDate())!
        )
        subtask.parentTaskID = UUID()

        let viewModel = makeViewModel(tasks: [subtask])

        XCTAssertEqual(viewModel.allCount, 0)
        XCTAssertTrue(viewModel.cards.isEmpty)
        XCTAssertEqual(viewModel.state, .completed)
    }

    func testDeckUsesDeterministicPriorityFirstOrdering() {
        let now = fixedDate()
        let low = rescueTask(
            title: "Low quick",
            priority: .low,
            dueDate: Calendar.current.date(byAdding: .day, value: -16, to: now)!,
            estimatedDuration: 10 * 60
        )
        let high = rescueTask(
            title: "High priority",
            priority: .high,
            dueDate: Calendar.current.date(byAdding: .day, value: -16, to: now)!,
            estimatedDuration: 90 * 60
        )
        let viewModel = makeViewModel(tasks: [low, high])

        XCTAssertEqual(viewModel.cards.first?.id, high.id)
    }

    func testMoveLaterSkipsWeekendForHighUrgencyTasks() {
        let calendar = Calendar.current
        let friday = calendar.date(from: DateComponents(year: 2026, month: 5, day: 29))!
        let task = rescueTask(
            title: "High risk",
            priority: .max,
            dueDate: calendar.date(byAdding: .day, value: -1, to: friday)!,
            estimatedDuration: 2 * 60 * 60
        )

        let moveDate = OverdueRescueCardModel.resolvedMoveDate(for: task, recommendation: nil, now: friday)
        XCTAssertEqual(calendar.component(.weekday, from: moveDate), 2)
        XCTAssertEqual(OverdueRescueCardModel.moveButtonTitle(for: moveDate, now: friday), "Move to Monday")
    }

    func testDeleteConfirmationHardRules() {
        let projectTask = rescueTask(title: "Project", priority: .low, projectID: UUID(), details: nil)
        let notesTask = rescueTask(title: "Notes", priority: .low, details: "Important")
        let simpleTask = rescueTask(title: "Simple", priority: .low, details: nil, updatedAt: Calendar.current.date(byAdding: .day, value: -3, to: Date())!)

        XCTAssertTrue(OverdueRescueCardModel.requiresDeleteConfirmation(projectTask))
        XCTAssertTrue(OverdueRescueCardModel.requiresDeleteConfirmation(notesTask))
        XCTAssertFalse(OverdueRescueCardModel.requiresDeleteConfirmation(simpleTask))
    }

    func testStateMachineRejectsInvalidTransitions() {
        XCTAssertTrue(OverdueRescueViewModel.canTransition(from: .notStarted, to: .loading))
        XCTAssertTrue(OverdueRescueViewModel.canTransition(from: .loading, to: .active))
        XCTAssertTrue(OverdueRescueViewModel.canTransition(from: .active, to: .editing))
        XCTAssertTrue(OverdueRescueViewModel.canTransition(from: .active, to: .paused))
        XCTAssertTrue(OverdueRescueViewModel.canTransition(from: .active, to: .applyingBulk))
        XCTAssertTrue(OverdueRescueViewModel.canTransition(from: .editing, to: .completed))
        XCTAssertTrue(OverdueRescueViewModel.canTransition(from: .confirmingDelete, to: .completed))
        XCTAssertTrue(OverdueRescueViewModel.canTransition(from: .paused, to: .completed))
        XCTAssertFalse(OverdueRescueViewModel.canTransition(from: .active, to: .loading))
        XCTAssertFalse(OverdueRescueViewModel.canTransition(from: .paused, to: .editing))
        XCTAssertFalse(OverdueRescueViewModel.canTransition(from: .confirmingDelete, to: .applyingBulk))
    }

    func testPlanLaunchContextUsesSelectedDayCopyAndDistinctSessionScope() {
        let calendar = Calendar.current
        let referenceDate = fixedDate()
        let today = calendar.startOfDay(for: referenceDate)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let later = calendar.date(byAdding: .day, value: 3, to: today)!

        let todayContext = OverdueRescueLaunchContext.plan(
            selectedDay: PlanningDay(date: today),
            planningMetadataByTaskID: [:],
            referenceDate: referenceDate
        )
        let tomorrowContext = OverdueRescueLaunchContext.plan(
            selectedDay: PlanningDay(date: tomorrow),
            planningMetadataByTaskID: [:],
            referenceDate: referenceDate
        )
        let laterContext = OverdueRescueLaunchContext.plan(
            selectedDay: PlanningDay(date: later),
            planningMetadataByTaskID: [:],
            referenceDate: referenceDate
        )

        XCTAssertEqual(todayContext.keepActionTitle(), "Keep today")
        XCTAssertEqual(tomorrowContext.keepActionTitle(), "Keep tomorrow")
        XCTAssertTrue(laterContext.keepActionTitle().hasPrefix("Keep on "))
        XCTAssertNotEqual(todayContext.sessionScope().storageKey, tomorrowContext.sessionScope().storageKey)
        XCTAssertNotEqual(tomorrowContext.sessionScope().storageKey, laterContext.sessionScope().storageKey)
        XCTAssertEqual(
            OverdueRescueLaunchContext.home(referenceDate: referenceDate).sessionScope().purpose,
            nil
        )

        var tokyoCalendar = Calendar(identifier: .gregorian)
        tokyoCalendar.timeZone = try! XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let tokyoDay = PlanningDay(
            year: 2026,
            month: 6,
            day: 2,
            timeZoneIdentifier: tokyoCalendar.timeZone.identifier
        )
        let tokyoContext = OverdueRescueLaunchContext.plan(
            selectedDay: tokyoDay,
            planningMetadataByTaskID: [:],
            referenceDate: referenceDate
        )
        XCTAssertEqual(
            tokyoContext.targetDate(calendar: tokyoCalendar),
            tokyoDay.startDate(calendar: tokyoCalendar)
        )
        XCTAssertEqual(tokyoContext.decisionCalendar().timeZone.identifier, "Asia/Tokyo")
    }

    func testPlanKeepWritesSelectedPlanningDayAndUndoRestoresBothStores() async {
        let calendar = Calendar.current
        let referenceDate = fixedDate()
        let selectedDate = calendar.date(byAdding: .day, value: 2, to: referenceDate)!
        let selectedDay = PlanningDay(date: selectedDate)
        let task = rescueTask(
            title: "Plan-aware keep",
            priority: .high,
            dueDate: calendar.date(byAdding: .day, value: -16, to: referenceDate)!
        )
        let originalMetadata = PlanningTaskMetadata(
            taskID: task.id,
            planningDay: nil,
            commitmentLevel: .mustDo,
            availability: .actionable,
            planningContext: .work,
            unscheduledDisposition: .inbox,
            availabilityExplanation: "Ready after review",
            pinOrder: 7,
            updatedAt: referenceDate
        )
        let planningCapture = PlanningMetadataCapture()
        let updateCapture = UpdateRequestCapture()
        let scope = uniqueScope(referenceDate: selectedDate)
        let store = UserDefaultsOverdueRescueSessionStore()
        defer { store.clearSync(scope: scope) }

        let viewModel = OverdueRescueViewModel(
            plan: nil,
            tasksByID: [task.id: task],
            projectsByID: [:],
            referenceDate: referenceDate,
            launchContext: .plan(
                selectedDay: selectedDay,
                planningMetadataByTaskID: [task.id: originalMetadata],
                referenceDate: referenceDate
            ),
            sessionScope: scope,
            sessionStore: store,
            onUpdate: { request, completion in
                updateCapture.request = request
                var updated = task
                updated.dueDate = request.clearDueDate ? nil : (request.dueDate ?? updated.dueDate)
                updated.scheduledStartAt = request.clearScheduledStartAt ? nil : (request.scheduledStartAt ?? updated.scheduledStartAt)
                updated.scheduledEndAt = request.clearScheduledEndAt ? nil : (request.scheduledEndAt ?? updated.scheduledEndAt)
                updated.isAllDay = request.isAllDay ?? updated.isAllDay
                completion(.success(updated))
            },
            onDelete: { _, completion in completion(.success(())) },
            onRestore: { task, completion in completion(.success(task)) },
            onApplyBulk: { _, completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onUndoBulk: { completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onSavePlanningMetadata: { metadata, completion in
                planningCapture.writes.append(metadata)
                completion(.success(()))
            },
            onTrack: { _, _ in }
        )

        viewModel.keepToday(source: .tap)
        await waitForCondition { viewModel.state == .completed }

        XCTAssertEqual(PlanningDay(date: updateCapture.request?.dueDate ?? .distantPast), selectedDay)
        let plannedMetadata = try? XCTUnwrap(planningCapture.writes.first?.first)
        XCTAssertEqual(plannedMetadata?.planningDay, selectedDay)
        XCTAssertEqual(plannedMetadata?.commitmentLevel, .mustDo)
        XCTAssertEqual(plannedMetadata?.planningContext, .work)
        XCTAssertEqual(plannedMetadata?.availabilityExplanation, "Ready after review")
        XCTAssertEqual(plannedMetadata?.pinOrder, 7)
        XCTAssertEqual(viewModel.undoRecords.last?.previousPlanningMetadata, originalMetadata)

        viewModel.undoLast()
        await waitForCondition { viewModel.state == .active }

        XCTAssertEqual(planningCapture.writes.last?.first, originalMetadata)
        XCTAssertEqual(updateCapture.request?.dueDate, task.dueDate)
        XCTAssertEqual(viewModel.cards.first?.id, task.id)
        XCTAssertTrue(viewModel.undoRecords.isEmpty)
    }

    func testPlanKeepRollsTaskBackWhenPlanningMetadataWriteFails() async {
        let calendar = Calendar.current
        let referenceDate = fixedDate()
        let selectedDay = PlanningDay(date: calendar.date(byAdding: .day, value: 1, to: referenceDate)!)
        let task = rescueTask(
            title: "Rollback keep",
            priority: .high,
            dueDate: calendar.date(byAdding: .day, value: -16, to: referenceDate)!
        )
        let updateRequests = LockedTestState<[UpdateTaskDefinitionRequest]>([])
        let scope = uniqueScope(referenceDate: selectedDay.startDate() ?? referenceDate)
        let store = UserDefaultsOverdueRescueSessionStore()
        defer { store.clearSync(scope: scope) }

        let viewModel = OverdueRescueViewModel(
            plan: nil,
            tasksByID: [task.id: task],
            projectsByID: [:],
            referenceDate: referenceDate,
            launchContext: .plan(
                selectedDay: selectedDay,
                planningMetadataByTaskID: [task.id: PlanningTaskMetadata(taskID: task.id)],
                referenceDate: referenceDate
            ),
            sessionScope: scope,
            sessionStore: store,
            onUpdate: { request, completion in
                updateRequests.withValue { $0.append(request) }
                var updated = task
                updated.dueDate = request.clearDueDate ? nil : (request.dueDate ?? updated.dueDate)
                completion(.success(updated))
            },
            onDelete: { _, completion in completion(.success(())) },
            onRestore: { task, completion in completion(.success(task)) },
            onApplyBulk: { _, completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onUndoBulk: { completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onSavePlanningMetadata: { _, completion in
                completion(.failure(NSError(domain: "planning", code: 55, userInfo: [
                    NSLocalizedDescriptionKey: "Planning metadata unavailable"
                ])))
            },
            onTrack: { _, _ in }
        )

        viewModel.keepToday(source: .tap)
        await waitForCondition { viewModel.state == .error }

        XCTAssertEqual(updateRequests.read().count, 2)
        XCTAssertEqual(updateRequests.read().last?.dueDate, task.dueDate)
        XCTAssertEqual(viewModel.cards.first?.id, task.id)
        XCTAssertEqual(viewModel.summary.kept, 0)
        XCTAssertTrue(viewModel.undoRecords.isEmpty)
        XCTAssertEqual(viewModel.errorMessage, "Planning metadata unavailable")
    }

    func testPlanMoveLaterUsesSelectedDayAnchorWithoutWritingPlannedWork() async {
        let calendar = Calendar.current
        let referenceDate = fixedDate()
        let selectedDate = calendar.date(byAdding: .day, value: 4, to: referenceDate)!
        let selectedDay = PlanningDay(date: selectedDate)
        let task = rescueTask(
            title: "Move relative to planned day",
            priority: .high,
            dueDate: calendar.date(byAdding: .day, value: -16, to: referenceDate)!
        )
        let updateCapture = UpdateRequestCapture()
        let planningCapture = PlanningMetadataCapture()
        let scope = uniqueScope(referenceDate: selectedDate)
        let store = UserDefaultsOverdueRescueSessionStore()
        defer { store.clearSync(scope: scope) }

        let viewModel = OverdueRescueViewModel(
            plan: nil,
            tasksByID: [task.id: task],
            projectsByID: [:],
            referenceDate: referenceDate,
            launchContext: .plan(
                selectedDay: selectedDay,
                planningMetadataByTaskID: [task.id: PlanningTaskMetadata(taskID: task.id)],
                referenceDate: referenceDate
            ),
            sessionScope: scope,
            sessionStore: store,
            onUpdate: { request, completion in
                updateCapture.request = request
                var updated = task
                updated.dueDate = request.clearDueDate ? nil : (request.dueDate ?? updated.dueDate)
                completion(.success(updated))
            },
            onDelete: { _, completion in completion(.success(())) },
            onRestore: { task, completion in completion(.success(task)) },
            onApplyBulk: { _, completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onUndoBulk: { completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onSavePlanningMetadata: { metadata, completion in
                planningCapture.writes.append(metadata)
                completion(.success(()))
            },
            onTrack: { _, _ in }
        )

        viewModel.moveLater(source: .tap)
        await waitForCondition { viewModel.state == .completed }

        let expectedMoveDate = OverdueRescueMoveLaterResolver.resolveMoveDate(
            for: task,
            recommendation: nil,
            now: selectedDay.startDate() ?? selectedDate
        )
        XCTAssertEqual(
            calendar.startOfDay(for: updateCapture.request?.dueDate ?? .distantPast),
            calendar.startOfDay(for: expectedMoveDate)
        )
        XCTAssertTrue(planningCapture.writes.isEmpty)
        XCTAssertEqual(viewModel.summary.moved, 1)
    }

    func testPlanUndoRemainsRetryableAfterPlanningRestoreFailure() async {
        let calendar = Calendar.current
        let referenceDate = fixedDate()
        let selectedDay = PlanningDay(date: calendar.date(byAdding: .day, value: 2, to: referenceDate)!)
        let task = rescueTask(
            title: "Retry planning undo",
            priority: .high,
            dueDate: calendar.date(byAdding: .day, value: -16, to: referenceDate)!
        )
        let originalMetadata = PlanningTaskMetadata(taskID: task.id, planningContext: .work)
        let planningAttempt = LockedTestState<Int>(0)
        let scope = uniqueScope(referenceDate: selectedDay.startDate() ?? referenceDate)
        let store = UserDefaultsOverdueRescueSessionStore()
        defer { store.clearSync(scope: scope) }

        let viewModel = OverdueRescueViewModel(
            plan: nil,
            tasksByID: [task.id: task],
            projectsByID: [:],
            referenceDate: referenceDate,
            launchContext: .plan(
                selectedDay: selectedDay,
                planningMetadataByTaskID: [task.id: originalMetadata],
                referenceDate: referenceDate
            ),
            sessionScope: scope,
            sessionStore: store,
            onUpdate: { request, completion in
                var updated = task
                updated.dueDate = request.clearDueDate ? nil : (request.dueDate ?? updated.dueDate)
                completion(.success(updated))
            },
            onDelete: { _, completion in completion(.success(())) },
            onRestore: { task, completion in completion(.success(task)) },
            onApplyBulk: { _, completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onUndoBulk: { completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onSavePlanningMetadata: { _, completion in
                let attempt = planningAttempt.withValue {
                    $0 += 1
                    return $0
                }
                if attempt == 2 {
                    completion(.failure(NSError(domain: "planning", code: 56, userInfo: [
                        NSLocalizedDescriptionKey: "Planning undo unavailable"
                    ])))
                } else {
                    completion(.success(()))
                }
            },
            onTrack: { _, _ in }
        )

        viewModel.keepToday(source: .tap)
        await waitForCondition { viewModel.state == .completed }
        XCTAssertEqual(viewModel.undoRecords.count, 1)

        viewModel.undoLast()
        await waitForCondition { viewModel.errorMessage == "Planning undo unavailable" }
        XCTAssertEqual(viewModel.undoRecords.count, 1)
        XCTAssertEqual(viewModel.state, .completed)

        viewModel.undoLast()
        await waitForCondition { viewModel.state == .active }
        XCTAssertTrue(viewModel.undoRecords.isEmpty)
        XCTAssertEqual(viewModel.cards.first?.id, task.id)
        XCTAssertEqual(planningAttempt.read(), 3)
    }

    func testConfirmedDeleteOfFinalCardCompletesDeck() async {
        let referenceDate = fixedDate()
        let scope = OverdueRescueSessionScope(
            accountScopeID: "test-confirmed-delete-final-card-\(UUID().uuidString)",
            workspaceID: nil,
            rescueDay: referenceDate
        )
        let store = UserDefaultsOverdueRescueSessionStore()
        store.clearSync(scope: scope)
        defer { store.clearSync(scope: scope) }

        let task = rescueTask(
            title: "Delete final",
            priority: .low,
            dueDate: Calendar.current.date(byAdding: .day, value: -16, to: referenceDate)!,
            details: "Important context"
        )
        let capture = DeleteRequestCapture()
        let viewModel = OverdueRescueViewModel(
            plan: nil,
            tasksByID: [task.id: task],
            projectsByID: [:],
            referenceDate: referenceDate,
            sessionScope: scope,
            sessionStore: store,
            onUpdate: { _, completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onDelete: { taskID, completion in
                capture.taskID = taskID
                completion(.success(()))
            },
            onRestore: { task, completion in completion(.success(task)) },
            onApplyBulk: { _, completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onUndoBulk: { completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onTrack: { _, _ in }
        )

        XCTAssertEqual(viewModel.state, .active)
        XCTAssertEqual(viewModel.cards.first?.id, task.id)

        viewModel.requestDelete()
        XCTAssertEqual(viewModel.state, .confirmingDelete)

        viewModel.confirmDelete()
        await waitForCondition { viewModel.state == .completed }

        XCTAssertEqual(capture.taskID, task.id)
        XCTAssertEqual(viewModel.state, .completed)
        XCTAssertTrue(viewModel.cards.isEmpty)
        XCTAssertEqual(viewModel.summary.deleted, 1)
        XCTAssertEqual(viewModel.undoRecords.count, 1)
        XCTAssertEqual(viewModel.undoRecords.first?.taskSnapshot.id, task.id)
        XCTAssertEqual(viewModel.undoRecords.first?.action, .delete)
    }

    func testRevealContentKeepsSafeViewportMarginsOnIPhoneWidth() {
        let metrics = OverdueRescueDeckLayoutMetrics.make(
            size: CGSize(width: 393, height: 852),
            bottomInset: 34,
            dynamicTypeSize: .large
        )
        let keepFrame = metrics.revealContentFrame(for: .keep)
        let moveFrame = metrics.revealContentFrame(for: .move)

        XCTAssertGreaterThanOrEqual(keepFrame.minX, 20)
        XCTAssertLessThanOrEqual(moveFrame.maxX, metrics.containerSize.width - 20)
        XCTAssertGreaterThanOrEqual(keepFrame.width, 96)
        XCTAssertEqual(keepFrame.width, moveFrame.width)
    }

    func testRevealContentKeepsSafeViewportMarginsOnNarrowIPhoneWidth() {
        let metrics = OverdueRescueDeckLayoutMetrics.make(
            size: CGSize(width: 320, height: 700),
            bottomInset: 0,
            dynamicTypeSize: .large
        )
        let keepFrame = metrics.revealContentFrame(for: .keep)
        let moveFrame = metrics.revealContentFrame(for: .move)

        XCTAssertGreaterThanOrEqual(keepFrame.minX, 20)
        XCTAssertLessThanOrEqual(moveFrame.maxX, metrics.containerSize.width - 20)
    }

    func testTallIPhoneStillUsesCompactRescueComposition() {
        let metrics = OverdueRescueDeckLayoutMetrics.make(
            size: CGSize(width: 430, height: 932),
            bottomInset: 0,
            dynamicTypeSize: .large
        )

        XCTAssertTrue(metrics.isCompactHeight)
        XCTAssertEqual(metrics.actionButtonHeight, 62)
        XCTAssertEqual(metrics.bottomClearance, 24)
    }

    func testEmbeddedRescueRetainsMeasuredChromeClearance() {
        let metrics = OverdueRescueDeckLayoutMetrics.make(
            size: CGSize(width: 393, height: 852),
            bottomInset: 132,
            dynamicTypeSize: .large
        )

        XCTAssertEqual(metrics.bottomClearance, 150)
    }

    func testDragResolverRightDragBelowThresholdRevealsKeepWithoutCommit() {
        let result = OverdueRescueDragResolver.resolve(
            translation: CGSize(width: 54, height: 8),
            cardWidth: 360
        )

        XCTAssertEqual(result.reveal, .keep)
        XCTAssertGreaterThan(result.progress, 0)
        XCTAssertNil(result.commitAction)
    }

    func testDragResolverRightDragAboveThresholdCommitsKeep() {
        let result = OverdueRescueDragResolver.resolve(
            translation: CGSize(width: 112, height: 10),
            cardWidth: 360
        )

        XCTAssertEqual(result.reveal, .keep)
        XCTAssertEqual(result.commitAction, .keepToday)
    }

    func testDragResolverClampsVisibleOffsetBeyondLimit() {
        let cardWidth: CGFloat = 360
        let limit = OverdueRescueDragResolver.maxDragOffset(cardWidth: cardWidth)

        let rightResult = OverdueRescueDragResolver.resolve(
            translation: CGSize(width: 900, height: 8),
            cardWidth: cardWidth
        )
        XCTAssertEqual(rightResult.commitAction, .keepToday)
        XCTAssertLessThanOrEqual(rightResult.visibleOffset.width, limit + 0.001)

        let leftResult = OverdueRescueDragResolver.resolve(
            translation: CGSize(width: -900, height: 8),
            cardWidth: cardWidth
        )
        XCTAssertEqual(leftResult.commitAction, .moveLater)
        XCTAssertGreaterThanOrEqual(leftResult.visibleOffset.width, -limit - 0.001)
    }

    func testDragResolverLeftDragBelowThresholdRevealsMoveWithoutCommit() {
        let result = OverdueRescueDragResolver.resolve(
            translation: CGSize(width: -62, height: 12),
            cardWidth: 360
        )

        XCTAssertEqual(result.reveal, .move)
        XCTAssertGreaterThan(result.progress, 0)
        XCTAssertNil(result.commitAction)
    }

    func testDragResolverLeftDragAboveThresholdCommitsMove() {
        let result = OverdueRescueDragResolver.resolve(
            translation: CGSize(width: -116, height: 9),
            cardWidth: 360
        )

        XCTAssertEqual(result.reveal, .move)
        XCTAssertEqual(result.commitAction, .moveLater)
    }

    func testDragResolverUsesPredictedVelocityAfterClearIntent() {
        let result = OverdueRescueDragResolver.commitAction(
            for: CGSize(width: 42, height: 5),
            predictedEndTranslation: CGSize(width: 132, height: 8),
            cardWidth: 360
        )

        XCTAssertEqual(result, .keepToday)
    }

    func testDragResolverRejectsFastFlickWithoutMinimumIntent() {
        let result = OverdueRescueDragResolver.commitAction(
            for: CGSize(width: 12, height: 2),
            predictedEndTranslation: CGSize(width: -180, height: 4),
            cardWidth: 360
        )

        XCTAssertNil(result)
    }

    func testDragResolverVerticalDragDoesNotCommit() {
        let result = OverdueRescueDragResolver.resolve(
            translation: CGSize(width: 34, height: 160),
            cardWidth: 360
        )

        XCTAssertEqual(result.reveal, .none)
        XCTAssertEqual(result.visibleOffset, .zero)
        XCTAssertNil(result.commitAction)
    }

    func testDragResolverReduceMotionRemovesTilt() {
        let result = OverdueRescueDragResolver.resolve(
            translation: CGSize(width: 86, height: 4),
            cardWidth: 360,
            reduceMotion: true
        )

        XCTAssertEqual(result.reveal, .keep)
        XCTAssertEqual(result.tiltDegrees, 0)
    }

    func testUndoAfterKeepRestoresCardAndSummary() async {
        let calendar = Calendar.current
        let referenceDate = fixedDate()
        let today = calendar.startOfDay(for: referenceDate)
        let overdueDay = calendar.date(byAdding: .day, value: -16, to: today)!
        let originalStart = calendar.date(bySettingHour: 9, minute: 30, second: 0, of: overdueDay)!
        let originalEnd = originalStart.addingTimeInterval(45 * 60)
        var task = rescueTask(
            title: "Undo me",
            priority: .high,
            dueDate: originalStart,
            estimatedDuration: 45 * 60
        )
        task.scheduledStartAt = originalStart
        task.scheduledEndAt = originalEnd
        task.isAllDay = false
        let originalTask = task
        let capture = UpdateRequestCapture()
        let viewModel = OverdueRescueViewModel(
            plan: nil,
            tasksByID: [originalTask.id: originalTask],
            projectsByID: [:],
            referenceDate: referenceDate,
            nowProvider: { referenceDate },
            onUpdate: { request, completion in
                capture.request = request
                var updatedTask = originalTask
                if request.clearDueDate {
                    updatedTask.dueDate = nil
                } else if let dueDate = request.dueDate {
                    updatedTask.dueDate = dueDate
                }
                if request.clearScheduledStartAt {
                    updatedTask.scheduledStartAt = nil
                } else if let scheduledStartAt = request.scheduledStartAt {
                    updatedTask.scheduledStartAt = scheduledStartAt
                }
                if request.clearScheduledEndAt {
                    updatedTask.scheduledEndAt = nil
                } else if let scheduledEndAt = request.scheduledEndAt {
                    updatedTask.scheduledEndAt = scheduledEndAt
                }
                if let isAllDay = request.isAllDay {
                    updatedTask.isAllDay = isAllDay
                }
                completion(.success(updatedTask))
            },
            onDelete: { _, completion in completion(.success(())) },
            onRestore: { task, completion in completion(.success(task)) },
            onApplyBulk: { _, completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onUndoBulk: { completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onTrack: { _, _ in }
        )

        viewModel.keepToday(source: .tap)
        await waitForCondition { viewModel.state == .completed }

        XCTAssertEqual(viewModel.state, .completed)
        XCTAssertEqual(viewModel.summary.kept, 1)
        XCTAssertEqual(viewModel.cards.count, 0)

        viewModel.undoLast()
        await waitForCondition { viewModel.state == .active }

        XCTAssertEqual(viewModel.state, .active)
        XCTAssertEqual(viewModel.summary.kept, 0)
        XCTAssertEqual(viewModel.cards.first?.id, originalTask.id)
        XCTAssertEqual(capture.request?.scheduledStartAt, originalStart)
        XCTAssertEqual(capture.request?.scheduledEndAt, originalEnd)
        XCTAssertFalse(capture.request?.clearScheduledStartAt ?? true)
        XCTAssertFalse(capture.request?.clearScheduledEndAt ?? true)
        XCTAssertEqual(capture.request?.isAllDay, false)
    }

    func testKeepTodayPreservesTimedScheduleOnTargetDay() async {
        let calendar = Calendar.current
        let referenceDate = fixedDate()
        let today = calendar.startOfDay(for: referenceDate)
        let overdueDay = calendar.date(byAdding: .day, value: -16, to: today)!
        let originalStart = calendar.date(bySettingHour: 9, minute: 30, second: 0, of: overdueDay)!
        let originalEnd = originalStart.addingTimeInterval(45 * 60)
        let expectedStart = calendar.date(bySettingHour: 9, minute: 30, second: 0, of: today)!
        let expectedEnd = expectedStart.addingTimeInterval(45 * 60)
        var task = rescueTask(
            title: "Keep timed",
            priority: .high,
            dueDate: originalStart,
            estimatedDuration: 45 * 60
        )
        task.scheduledStartAt = originalStart
        task.scheduledEndAt = originalEnd
        task.isAllDay = false
        let originalTask = task

        let capture = UpdateRequestCapture()
        let viewModel = OverdueRescueViewModel(
            plan: nil,
            tasksByID: [originalTask.id: originalTask],
            projectsByID: [:],
            referenceDate: referenceDate,
            nowProvider: { referenceDate },
            onUpdate: { request, completion in
                capture.request = request
                var updatedTask = originalTask
                updatedTask.dueDate = request.dueDate
                updatedTask.scheduledStartAt = request.scheduledStartAt
                updatedTask.scheduledEndAt = request.scheduledEndAt
                updatedTask.isAllDay = request.isAllDay ?? updatedTask.isAllDay
                completion(.success(updatedTask))
            },
            onDelete: { _, completion in completion(.success(())) },
            onRestore: { task, completion in completion(.success(task)) },
            onApplyBulk: { _, completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onUndoBulk: { completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onTrack: { _, _ in }
        )

        viewModel.keepToday(source: .tap)
        await waitForCondition { capture.request != nil }

        XCTAssertEqual(capture.request?.dueDate, expectedStart)
        XCTAssertEqual(capture.request?.scheduledStartAt, expectedStart)
        XCTAssertEqual(capture.request?.scheduledEndAt, expectedEnd)
        XCTAssertEqual(capture.request?.isAllDay, false)
        XCTAssertFalse(capture.request?.clearScheduledStartAt ?? true)
        XCTAssertFalse(capture.request?.clearScheduledEndAt ?? true)
    }

    func testRescueShifterMovesDateOnlyTaskWithStaleScheduleToAllDay() {
        let calendar = Calendar.current
        let referenceDate = fixedDate()
        let today = calendar.startOfDay(for: referenceDate)
        let overdueDay = calendar.date(byAdding: .day, value: -3, to: today)!
        let staleStart = calendar.date(bySettingHour: 9, minute: 30, second: 0, of: overdueDay)!
        var task = rescueTask(
            title: "All-day stale schedule",
            priority: .high,
            dueDate: overdueDay,
            estimatedDuration: 45 * 60
        )
        task.scheduledStartAt = staleStart
        task.scheduledEndAt = staleStart.addingTimeInterval(45 * 60)
        task.isAllDay = false

        let schedule = TaskRescueScheduleShifter.shift(task: task, to: today, calendar: calendar)

        XCTAssertEqual(schedule.dueDate, today)
        XCTAssertNil(schedule.scheduledStartAt)
        XCTAssertNil(schedule.scheduledEndAt)
        XCTAssertEqual(schedule.isAllDay, true)
        XCTAssertEqual(schedule.clearScheduledStartAt, true)
        XCTAssertEqual(schedule.clearScheduledEndAt, true)
    }

    func testRescueShifterMovesExistingAllDayTaskToTargetDay() {
        let calendar = Calendar.current
        let referenceDate = fixedDate()
        let today = calendar.startOfDay(for: referenceDate)
        let overdueDay = calendar.date(byAdding: .day, value: -3, to: today)!
        let staleStart = calendar.date(bySettingHour: 11, minute: 0, second: 0, of: overdueDay)!
        var task = rescueTask(
            title: "Existing all-day",
            priority: .low,
            dueDate: overdueDay
        )
        task.scheduledStartAt = staleStart
        task.scheduledEndAt = staleStart.addingTimeInterval(30 * 60)
        task.isAllDay = true

        let schedule = TaskRescueScheduleShifter.shift(task: task, to: today, calendar: calendar)

        XCTAssertEqual(schedule.dueDate, today)
        XCTAssertNil(schedule.scheduledStartAt)
        XCTAssertNil(schedule.scheduledEndAt)
        XCTAssertEqual(schedule.isAllDay, true)
        XCTAssertEqual(schedule.clearScheduledStartAt, true)
        XCTAssertEqual(schedule.clearScheduledEndAt, true)
    }

    func testSafeFixesUseCurrentDayAtApplyTimeAndCarryExpectedUpdatedAt() {
        let calendar = Calendar.current
        let referenceDate = calendar.date(from: DateComponents(year: 2026, month: 5, day: 30, hour: 23))!
        let applyDate = calendar.date(from: DateComponents(year: 2026, month: 5, day: 31, hour: 1))!
        let overdueDate = calendar.date(byAdding: .day, value: -16, to: referenceDate)!
        let updatedAt = calendar.date(byAdding: .hour, value: -4, to: referenceDate)!
        let task = rescueTask(
            title: "Safe do today",
            priority: .high,
            dueDate: overdueDate,
            updatedAt: updatedAt
        )
        let recommendation = EvaRescueRecommendation(
            taskID: task.id,
            action: .doToday,
            toDate: nil,
            reasons: [],
            confidence: 0.9
        )
        let plan = EvaRescuePlan(
            debtScore: 1,
            debtLevel: .medium,
            doToday: [recommendation],
            move: [],
            split: [],
            dropCandidate: [],
            doTodayCap: 1
        )
        let capturedMutations = LockedTestState<[EvaBatchMutationInstruction]>([])
        let viewModel = OverdueRescueViewModel(
            plan: plan,
            tasksByID: [task.id: task],
            projectsByID: [:],
            referenceDate: referenceDate,
            nowProvider: { applyDate },
            onUpdate: { _, completion in completion(.success(task)) },
            onDelete: { _, completion in completion(.success(())) },
            onRestore: { task, completion in completion(.success(task)) },
            onApplyBulk: { mutations, completion in
                capturedMutations.write(mutations)
                completion(.success(AssistantActionRunDefinition(
                    id: UUID(),
                    threadID: "eva_rescue_test",
                    proposalData: nil,
                    status: .applied,
                    appliedAt: applyDate,
                    createdAt: applyDate
                )))
            },
            onUndoBulk: { completion in completion(.failure(NSError(domain: "test", code: 1))) },
            onTrack: { _, _ in }
        )

        viewModel.applySafeFixes()

        let mutation = capturedMutations.read().first
        XCTAssertEqual(mutation?.taskID, task.id)
        XCTAssertEqual(mutation?.expectedUpdatedAt, updatedAt)
        XCTAssertEqual(mutation?.dueDate, calendar.startOfDay(for: applyDate))
    }

    /// Polls `condition` until it is satisfied or the timeout elapses, draining the
    /// main queue between checks so view-model completion callbacks can run. Replaces
    /// brittle single `Task.yield()` synchronizations that race the callback.
    @MainActor
    private func waitForCondition(
        _ condition: () -> Bool,
        timeout: TimeInterval = 2,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= deadline {
                XCTFail("Timed out waiting for condition", file: file, line: line)
                return
            }
            try? await _Concurrency.Task<Never, Never>.sleep(nanoseconds: 1_000_000)
        }
    }

    private func makeViewModel(tasks: [TaskDefinition]) -> OverdueRescueViewModel {
        let tasksByID = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
        return OverdueRescueViewModel(
            plan: nil,
            tasksByID: tasksByID,
            projectsByID: [:],
            referenceDate: fixedDate(),
            onUpdate: { _, completion in completion(.success(tasks[0])) },
            onDelete: { _, completion in completion(.success(())) },
            onRestore: { task, completion in completion(.success(task)) },
            onApplyBulk: { _, completion in
                completion(.failure(NSError(domain: "test", code: 1)))
            },
            onUndoBulk: { completion in
                completion(.failure(NSError(domain: "test", code: 1)))
            },
            onTrack: { _, _ in }
        )
    }

    private func uniqueScope(referenceDate: Date) -> OverdueRescueSessionScope {
        OverdueRescueSessionScope(
            accountScopeID: "overdue-rescue-test-\(UUID().uuidString)",
            workspaceID: nil,
            rescueDay: referenceDate
        )
    }

    private func rescueTask(
        title: String,
        priority: TaskPriority,
        projectID: UUID = ProjectConstants.inboxProjectID,
        dueDate: Date = Calendar.current.date(byAdding: .day, value: -1, to: Date())!,
        estimatedDuration: TimeInterval? = nil,
        details: String? = nil,
        updatedAt: Date = Calendar.current.date(byAdding: .day, value: -3, to: Date())!
    ) -> TaskDefinition {
        TaskDefinition(
            id: UUID(),
            projectID: projectID,
            projectName: projectID == ProjectConstants.inboxProjectID ? ProjectConstants.inboxProjectName : "Project",
            title: title,
            details: details,
            priority: priority,
            dueDate: dueDate,
            isComplete: false,
            estimatedDuration: estimatedDuration,
            updatedAt: updatedAt
        )
    }

    private func fixedDate() -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 5, day: 31))!
    }
}

@MainActor
final class TaskBreakdownServiceContractTests: XCTestCase {
    override func tearDown() {
        super.tearDown()
        UserDefaults.standard.removeObject(forKey: "installedModels")
        UserDefaults.standard.removeObject(forKey: "currentModelName")
    }

    func testImmediateHeuristicEnforcesThreeToSixSteps() {
        let service = TaskBreakdownService(llm: LLMEvaluator())
        let result = service.immediateHeuristicSteps(
            taskTitle: "Write launch note",
            taskDetails: "Draft intro.",
            projectName: "Work"
        )

        XCTAssertGreaterThanOrEqual(result.steps.count, 3)
        XCTAssertLessThanOrEqual(result.steps.count, 6)
    }

    func testRefineFallsBackToThreeToSixWhenNoModelInstalled() async {
        let service = TaskBreakdownService(
            llm: LLMEvaluator(),
            resolveRoute: { .heuristicOnly }
        )
        let result = await service.refine(
            taskTitle: "Plan quarterly review",
            taskDetails: nil,
            projectName: "Ops"
        )

        XCTAssertGreaterThanOrEqual(result.steps.count, 3)
        XCTAssertLessThanOrEqual(result.steps.count, 6)
        XCTAssertNil(result.modelName)
    }
}

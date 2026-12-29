//
//  HomeViewModel.swift
//  LifeBoard
//
//  ViewModel for Home screen - manages task display, focus filters, and interactions
//

import Foundation
import Combine
#if canImport(UIKit)
import UIKit
#endif
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Rescue takes everything `FromEarlier` names, however recent.
///
/// `launchOverdueRescue` applies that rule, with each task's plan beside it, so
/// what reaches the deck is already chosen. The stored task alone cannot say a
/// planned day has passed; this only drops what stopped being open since.
enum OverdueRescueEligibilityPolicy {
    static func isStaleOverdueTask(
        _ task: TaskDefinition,
        referenceDate: Date,
        calendar: Calendar = .current
    ) -> Bool {
        task.isComplete == false && task.parentTaskID == nil
    }
}

extension HomeViewModel {
    /// Every task from earlier: those past their deadline, and those whose
    /// planned day has passed, which only the plan knows.
    func loadTasksFromEarlier(now: Date) async throws -> [TaskDefinition] {
        let plans = await FromEarlier.openPlans() ?? []
        let late: [TaskDefinition] = try await withCheckedThrowingContinuation { continuation in
            useCaseCoordinator.getTasks.getOverdueTasks { continuation.resume(with: $0) }
        }
        var tasks = Dictionary(late.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let repository = useCaseCoordinator.taskDefinitionRepository
        for plan in FromEarlier.tasks(in: plans, now: now) where tasks[plan.id] == nil {
            let task: TaskDefinition? = try await withCheckedThrowingContinuation { continuation in
                repository.fetchTaskDefinition(id: plan.id) { continuation.resume(with: $0) }
            }
            if let task { tasks[plan.id] = task }
        }
        let planByID = Dictionary(plans.map { ($0.id, $0.metadata) }, uniquingKeysWith: { first, _ in first })
        return tasks.values.filter { FromEarlier.includes($0, plan: planByID[$0.id], now: now) }
    }

    func isRescueEligibleTask(_ task: TaskDefinition, on referenceDate: Date) -> Bool {
        // Synchronous callers have no plan to hand; the stored dates decide.
        FromEarlier.includes(task, plan: nil, now: referenceDate)
    }

    func isOverdueRescueDeckEligibleTask(_ task: TaskDefinition, on referenceDate: Date) -> Bool {
        isRescueEligibleTask(task, on: referenceDate)
    }

    func compareRescueRows(_ lhs: HomeTodayRow, _ rhs: HomeTodayRow) -> Bool {
        let lhsDue = lhs.dueDate ?? .distantFuture
        let rhsDue = rhs.dueDate ?? .distantFuture
        if lhsDue != rhsDue {
            return lhsDue < rhsDue
        }

        let lhsPriority = rescuePriority(for: lhs)
        let rhsPriority = rescuePriority(for: rhs)
        if lhsPriority != rhsPriority {
            return lhsPriority > rhsPriority
        }

        return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
    }

    func rescuePriority(for row: HomeTodayRow) -> Int {
        switch row {
        case .task(let task):
            return task.priority.scorePoints
        case .habit:
            return 0
        }
    }

    nonisolated static func trackingHomeRows(
        from rows: [HabitLibraryRow],
        historyByHabitID: [UUID: [HabitDayMark]] = [:],
        on date: Date
    ) -> [HomeHabitRow] {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: date)
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? date

        return rows.compactMap { row in
            guard !row.isArchived, !row.isPaused, row.trackingMode == .lapseOnly else {
                return nil
            }

            let marks = historyByHabitID[row.habitID] ?? row.last14Days
            let todayMark = marks.first(where: { mark in
                let markDate = calendar.startOfDay(for: mark.date)
                return markDate >= startOfDay && markDate < endOfDay
            })
            let state: HomeHabitRowState
            switch todayMark?.state {
            case .failure:
                state = .lapsedToday
            default:
                state = .tracking
            }

            let compactCells = HabitBoardPresentationBuilder.buildCells(
                marks: marks,
                cadence: row.cadence,
                referenceDate: date,
                dayCount: 7,
                currentStreak: row.currentStreak,
                scheduleAnchor: row.scheduleAnchor,
                calendar: calendar
            )
            let expandedCells = HabitBoardPresentationBuilder.buildCells(
                marks: marks,
                cadence: row.cadence,
                referenceDate: date,
                dayCount: 30,
                currentStreak: row.currentStreak,
                scheduleAnchor: row.scheduleAnchor,
                calendar: calendar
            )

            return HomeHabitRow(
                habitID: row.habitID,
                title: row.title,
                kind: row.kind,
                trackingMode: row.trackingMode,
                lifeAreaID: row.lifeAreaID,
                lifeAreaName: row.lifeAreaName,
                projectID: row.projectID,
                projectName: row.projectName,
                iconSymbolName: row.icon?.symbolName ?? "circle.dashed",
                accentHex: row.colorHex,
                cadence: row.cadence,
                cadenceLabel: HabitBoardPresentationBuilder.cadenceLabel(for: row.cadence, calendar: calendar),
                dueAt: row.nextDueAt,
                state: state,
                currentStreak: row.currentStreak,
                bestStreak: row.bestStreak,
                last14Days: marks,
                boardCellsCompact: compactCells,
                boardCellsExpanded: expandedCells,
                riskState: todayMark?.state == .failure ? .broken : .stable,
                helperText: HabitBoardPresentationBuilder.cadenceLabel(for: row.cadence, calendar: calendar),
                scheduleAnchor: row.scheduleAnchor
            )
        }
    }

}

import LifeBoardDomain
import Foundation
import CoreData

public final class CoreDataTaskDependencyRepository: TaskDependencyRepositoryProtocol, @unchecked Sendable {
    private let viewContext: NSManagedObjectContext
    private let backgroundContext: NSManagedObjectContext

    /// Initializes a new instance.
    public init(container: NSPersistentContainer) {
        self.viewContext = container.viewContext
        self.backgroundContext = container.newBackgroundContext()
        self.backgroundContext.mergePolicy = NSMergePolicy(merge: .mergeByPropertyObjectTrumpMergePolicyType)
    }

    /// Executes fetchDependencies.
    public func fetchDependencies(taskID: UUID, completion: @escaping @Sendable (Result<[TaskDependencyLinkDefinition], Error>) -> Void) {
        viewContext.perform {
            do {
                _ = try V2CoreDataRepositorySupport.requireID(taskID, field: "taskDependency.taskID")
                let objects = try V2CoreDataRepositorySupport.fetchObjects(
                    in: self.viewContext,
                    entityName: "TaskDependency",
                    predicate: NSPredicate(format: "taskID == %@", taskID as CVarArg),
                    sort: [NSSortDescriptor(key: "createdAt", ascending: true)]
                )
                let mapped = objects.compactMap { object -> TaskDependencyLinkDefinition? in
                    guard
                        let taskID = object.value(forKey: "taskID") as? UUID,
                        let dependsOnTaskID = object.value(forKey: "dependsOnTaskID") as? UUID,
                        let rawKind = object.value(forKey: "kind") as? String,
                        let kind = TaskDependencyKind(rawValue: rawKind)
                    else {
                        return nil
                    }
                    return TaskDependencyLinkDefinition(
                        id: object.value(forKey: "id") as? UUID ?? UUID(),
                        taskID: taskID,
                        dependsOnTaskID: dependsOnTaskID,
                        kind: kind,
                        createdAt: object.value(forKey: "createdAt") as? Date ?? Date()
                    )
                }
                completion(.success(mapped))
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// Executes replaceDependencies.
    public func replaceDependencies(
        taskID: UUID,
        dependencies: [TaskDependencyLinkDefinition],
        completion: @escaping @Sendable (Result<Void, Error>) -> Void
    ) {
        backgroundContext.perform {
            do {
                _ = try V2CoreDataRepositorySupport.requireID(taskID, field: "taskDependency.taskID")
                let sanitized = dependencies
                    .filter { $0.taskID == taskID && $0.dependsOnTaskID != taskID }
                    .filter { $0.kind == .blocks || $0.kind == .related }
                    .compactMap { dependency -> TaskDependencyLinkDefinition? in
                        do {
                            _ = try V2CoreDataRepositorySupport.requireID(dependency.dependsOnTaskID, field: "taskDependency.dependsOnTaskID")
                            return dependency
                        } catch {
                            return nil
                        }
                    }

                let uniqueDependencies = Dictionary(
                    sanitized.map {
                        (
                            V2CoreDataRepositorySupport.compositeKey([
                                taskID.uuidString,
                                $0.dependsOnTaskID.uuidString,
                                $0.kind.rawValue
                            ]),
                            $0
                        )
                    },
                    uniquingKeysWith: { first, _ in first }
                ).values

                let existing = try V2CoreDataRepositorySupport.fetchObjects(
                    in: self.backgroundContext,
                    entityName: "TaskDependency",
                    predicate: NSPredicate(format: "taskID == %@", taskID as CVarArg)
                )
                for object in existing {
                    self.backgroundContext.delete(object)
                }

                for dependency in uniqueDependencies {
                    let object = NSEntityDescription.insertNewObject(forEntityName: "TaskDependency", into: self.backgroundContext)
                    object.setValue(dependency.id, forKey: "id")
                    object.setValue(taskID, forKey: "taskID")
                    object.setValue(dependency.dependsOnTaskID, forKey: "dependsOnTaskID")
                    object.setValue(dependency.kind.rawValue, forKey: "kind")
                    object.setValue(dependency.createdAt, forKey: "createdAt")
                }

                try self.backgroundContext.save()
                completion(.success(()))
            } catch {
                completion(.failure(error))
            }
        }
    }
}

extension TaskDefinitionMutationApplier {
    /// Call before the new deadline is written; it is compared with the old one.
    static func applyPlannedDay(of request: UpdateTaskDefinitionRequest, to entity: NSManagedObject) {
        if request.clearPlannedDate == true {
            setPlannedDay(nil, on: entity)
        } else if let plannedDate = request.plannedDate {
            setPlannedDay(plannedDate, on: entity)
            // Giving a task a day takes it back out of Someday. The stored
            // names of `UnscheduledDisposition`, which lives above this module.
            let disposition = "unscheduledDispositionRaw"
            if entity.entity.attributesByName[disposition] != nil, entity.value(forKey: disposition) as? String == "someday" {
                setAttribute(disposition, value: "inbox", on: entity)
            }
        } else if newDeadlineSettlesPlan(request, entity) {
            setPlannedDay(nil, on: entity)
        }
    }

    /// A changed deadline ends a plan it contradicts: one for a day already
    /// gone, or for after the deadline. Otherwise the old plan would keep the
    /// task on today, or hide it on the day it is due.
    private static func newDeadlineSettlesPlan(_ request: UpdateTaskDefinitionRequest, _ entity: NSManagedObject) -> Bool {
        guard entity.entity.attributesByName["planningDayYear"] != nil,
              let due = request.dueDate, due != entity.value(forKey: "dueDate") as? Date,
              let year = entity.value(forKey: "planningDayYear") as? Int,
              let month = entity.value(forKey: "planningDayMonth") as? Int,
              let day = entity.value(forKey: "planningDayDay") as? Int else { return false }
        let calendar = Calendar.current
        guard let planned = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return false }
        return planned < calendar.startOfDay(for: Date()) || planned > calendar.startOfDay(for: due)
    }

    static func setPlannedDay(_ date: Date?, on entity: NSManagedObject) {
        let calendar = Calendar.current
        let components = date.map { calendar.dateComponents([.year, .month, .day], from: $0) }
        setAttribute("planningDayYear", value: components?.year, on: entity)
        setAttribute("planningDayMonth", value: components?.month, on: entity)
        setAttribute("planningDayDay", value: components?.day, on: entity)
        setAttribute("planningDayTimeZoneIdentifier", value: date == nil ? nil : calendar.timeZone.identifier, on: entity)
    }
}

extension CoreDataTaskDefinitionRepository: TaskPlannedDayReading {
    /// The planned day of each task that has one, for anchoring a repeat.
    public func plannedDays(
        taskIDs: Set<UUID>,
        completion: @escaping @Sendable (Result<[UUID: Date], Error>) -> Void
    ) {
        backgroundContext.perform {
            let request = NSFetchRequest<NSManagedObject>(entityName: "TaskDefinition")
            request.predicate = NSPredicate(format: "taskID IN %@", Array(taskIDs))
            completion(Result {
                var days: [UUID: Date] = [:]
                for task in try self.backgroundContext.fetch(request) {
                    guard task.entity.attributesByName["planningDayYear"] != nil,
                          let id = task.value(forKey: "taskID") as? UUID,
                          let year = (task.value(forKey: "planningDayYear") as? NSNumber)?.intValue,
                          let month = (task.value(forKey: "planningDayMonth") as? NSNumber)?.intValue,
                          let day = (task.value(forKey: "planningDayDay") as? NSNumber)?.intValue,
                          let date = Calendar.current.date(from: DateComponents(year: year, month: month, day: day))
                    else { continue }
                    days[id] = date
                }
                return days
            })
        }
    }
}

extension UpdateTaskDefinitionRequest {
    /// Every field of `task`, with an explicit clear for each one that is empty.
    /// The repository reads a bare `nil` as "leave it alone", so a cleared
    /// reminder, estimate, repeat or note used to come back on the next load.
    public init(replacing task: TaskDefinition) {
        self.init(
            id: task.id,
            recurrenceSeriesID: task.recurrenceSeriesID,
            habitDefinitionID: task.habitDefinitionID,
            title: task.title,
            details: task.details ?? "",
            projectID: task.projectID,
            iconSymbolName: task.iconSymbolName,
            clearIconSymbolName: task.iconSymbolName == nil,
            lifeAreaID: task.lifeAreaID,
            clearLifeArea: task.lifeAreaID == nil,
            sectionID: task.sectionID,
            clearSection: task.sectionID == nil,
            dueDate: task.dueDate,
            clearDueDate: task.dueDate == nil,
            scheduledStartAt: task.scheduledStartAt,
            clearScheduledStartAt: task.scheduledStartAt == nil,
            scheduledEndAt: task.scheduledEndAt,
            clearScheduledEndAt: task.scheduledEndAt == nil,
            isAllDay: task.isAllDay,
            parentTaskID: task.parentTaskID,
            clearParentTaskLink: task.parentTaskID == nil,
            tagIDs: task.tagIDs,
            dependencies: task.dependencies
        )
        priority = task.priority
        type = task.type
        energy = task.energy
        category = task.category
        context = task.context
        isComplete = task.isComplete
        dateCompleted = task.dateCompleted
        alertReminderTime = task.alertReminderTime
        clearReminderTime = task.alertReminderTime == nil
        estimatedDuration = task.estimatedDuration
        clearEstimatedDuration = task.estimatedDuration == nil
        // `actualDuration` stays out: focus sessions own it, and one may end
        // while this copy of the task is open.
        repeatPattern = task.repeatPattern
        recurrenceAnchor = task.recurrenceAnchor
        clearRepeatPattern = task.repeatPattern == nil
        planningBucket = task.planningBucket
        weeklyOutcomeID = task.weeklyOutcomeID
        clearWeeklyOutcomeLink = task.weeklyOutcomeID == nil
        deferredFromWeekStart = task.deferredFromWeekStart
        clearDeferredFromWeekStart = task.deferredFromWeekStart == nil
        deferredCount = task.deferredCount
        replanCount = task.replanCount
        updatedAt = task.updatedAt
    }
}

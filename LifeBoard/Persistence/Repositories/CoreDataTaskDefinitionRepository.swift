import LifeBoardContracts
import LifeBoardDomain
import Foundation
import CoreData

private enum TaskDefinitionRowRepair {
    static let sentinelDate = Date(timeIntervalSinceReferenceDate: 0)

    static func repairedUUID(for entity: NSManagedObject, field: String, repairs: inout [String]) -> UUID {
        repairs.append(field)
        let entityURI = entity.objectID.uriRepresentation().absoluteString
        return deterministicUUID(seed: "TaskDefinition:\(field):\(entityURI)")
    }

    static func repairedDate(
        _ value: Date?,
        fallbacks: [Date?],
        field: String,
        repairs: inout [String]
    ) -> Date {
        if let value {
            return value
        }
        repairs.append(field)
        return fallbacks.compactMap { $0 }.first ?? sentinelDate
    }

    static func logIfNeeded(repairs: [String], entity: NSManagedObject, path: String) {
        guard repairs.isEmpty == false else { return }
        logWarning(
            event: "task_definition_row_repaired",
            message: "Repaired malformed TaskDefinition row while mapping",
            component: "CoreDataTaskDefinitionRepository",
            fields: [
                "fields": repairs.joined(separator: ","),
                "object_id": entity.objectID.uriRepresentation().absoluteString,
                "path": path
            ]
        )
    }

    private static func deterministicUUID(seed: String) -> UUID {
        var first = UInt64(14_695_981_039_346_656_037)
        var second = UInt64(10_995_116_282_11)

        for byte in seed.utf8 {
            first ^= UInt64(byte)
            first &*= 1_099_511_628_211
            second &+= UInt64(byte)
            second &*= 1_099_511_628_211
        }

        let bytes = withUnsafeBytes(of: first.bigEndian, Array.init)
            + withUnsafeBytes(of: second.bigEndian, Array.init)

        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], (bytes[6] & 0x0F) | 0x50, bytes[7],
            (bytes[8] & 0x3F) | 0x80, bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}

private struct TaskEntitySnapshot {
    private static let keys = [
        "id",
        "taskID",
        "projectID",
        "iconSymbolName",
        "recurrenceSeriesID",
        "habitDefinitionID",
        "lifeAreaID",
        "sectionID",
        "parentTaskID",
        "title",
        "notes",
        "taskType",
        "priority",
        "energy",
        "category",
        "context",
        "dueDate",
        "scheduledStartAt",
        "scheduledEndAt",
        "isAllDay",
        "isComplete",
        "dateAdded",
        "dateCompleted",
        "isEveningTask",
        "alertReminderTime",
        "estimatedDuration",
        "actualDuration",
        "repeatPatternData",
        "planningBucketRaw",
        "weeklyOutcomeID",
        "deferredFromWeekStart",
        "deferredCount",
        "replanCount",
        "createdAt",
        "updatedAt"
    ]

    private static func snapshotValues(from entity: NSManagedObject) -> [String: Any] {
        let availableKeys = Set(entity.entity.attributesByName.keys)
        let readableKeys = Self.keys.filter { availableKeys.contains($0) }
        guard readableKeys.isEmpty == false else { return [:] }
        return entity.dictionaryWithValues(forKeys: readableKeys)
    }

    let taskID: UUID
    let projectID: UUID
    let iconSymbolName: String?
    let recurrenceSeriesID: UUID?
    let habitDefinitionID: UUID?
    let lifeAreaID: UUID?
    let sectionID: UUID?
    let parentTaskID: UUID?
    let title: String
    let notes: String?
    let taskTypeRaw: Int32
    let priorityRaw: Int32
    let energyRaw: String
    let categoryRaw: String
    let contextRaw: String
    let dueDate: Date?
    let scheduledStartAt: Date?
    let scheduledEndAt: Date?
    let isAllDay: Bool
    let isComplete: Bool
    let dateAdded: Date
    let dateCompleted: Date?
    let isEveningTask: Bool
    let alertReminderTime: Date?
    let estimatedDuration: Double?
    let actualDuration: Double?
    let repeatPatternData: Data?
    let planningBucketRaw: String?
    let weeklyOutcomeID: UUID?
    let deferredFromWeekStart: Date?
    let deferredCount: Int
    let replanCount: Int
    let createdAt: Date
    let updatedAt: Date
    let fallbackProjectName: String?

    init(entity: NSManagedObject) {
        let values = Self.snapshotValues(from: entity)
        var repairs: [String] = []
        self.taskID = (values["taskID"] as? UUID)
            ?? (values["id"] as? UUID)
            ?? TaskDefinitionRowRepair.repairedUUID(for: entity, field: "taskID", repairs: &repairs)
        if let projectID = values["projectID"] as? UUID {
            self.projectID = projectID
        } else {
            repairs.append("projectID")
            self.projectID = ProjectConstants.inboxProjectID
        }
        self.iconSymbolName = values["iconSymbolName"] as? String
        self.recurrenceSeriesID = values["recurrenceSeriesID"] as? UUID
        self.habitDefinitionID = values["habitDefinitionID"] as? UUID
        self.lifeAreaID = values["lifeAreaID"] as? UUID
        self.sectionID = values["sectionID"] as? UUID
        self.parentTaskID = values["parentTaskID"] as? UUID
        self.title = (values["title"] as? String) ?? "Untitled Task"
        self.notes = values["notes"] as? String
        self.taskTypeRaw = (values["taskType"] as? Int32) ?? 1
        self.priorityRaw = (values["priority"] as? Int32) ?? 2
        self.energyRaw = (values["energy"] as? String) ?? ""
        self.categoryRaw = (values["category"] as? String) ?? ""
        self.contextRaw = (values["context"] as? String) ?? ""
        self.dueDate = values["dueDate"] as? Date
        self.scheduledStartAt = values["scheduledStartAt"] as? Date
        self.scheduledEndAt = values["scheduledEndAt"] as? Date
        self.isAllDay = (values["isAllDay"] as? Bool) ?? false
        self.isComplete = (values["isComplete"] as? Bool) ?? false
        let dateAdded = values["dateAdded"] as? Date
        let createdAt = values["createdAt"] as? Date
        let updatedAt = values["updatedAt"] as? Date
        self.dateAdded = TaskDefinitionRowRepair.repairedDate(
            dateAdded,
            fallbacks: [createdAt, updatedAt],
            field: "dateAdded",
            repairs: &repairs
        )
        self.dateCompleted = values["dateCompleted"] as? Date
        self.isEveningTask = (values["isEveningTask"] as? Bool) ?? false
        self.alertReminderTime = values["alertReminderTime"] as? Date
        self.estimatedDuration = (values["estimatedDuration"] as? Double).flatMap { $0 > 0 ? $0 : nil }
        self.actualDuration = (values["actualDuration"] as? Double).flatMap { $0 > 0 ? $0 : nil }
        self.repeatPatternData = values["repeatPatternData"] as? Data
        self.planningBucketRaw = values["planningBucketRaw"] as? String
        self.weeklyOutcomeID = values["weeklyOutcomeID"] as? UUID
        self.deferredFromWeekStart = values["deferredFromWeekStart"] as? Date
        self.deferredCount = max(0, (values["deferredCount"] as? Int32).map(Int.init) ?? 0)
        self.replanCount = max(0, (values["replanCount"] as? Int32).map(Int.init) ?? 0)
        self.createdAt = TaskDefinitionRowRepair.repairedDate(
            createdAt,
            fallbacks: [dateAdded, updatedAt],
            field: "createdAt",
            repairs: &repairs
        )
        self.updatedAt = TaskDefinitionRowRepair.repairedDate(
            updatedAt,
            fallbacks: [createdAt, dateAdded],
            field: "updatedAt",
            repairs: &repairs
        )

        if entity.entity.relationshipsByName["projectRef"] != nil,
           let projectRef = entity.value(forKey: "projectRef") as? NSManagedObject {
            let projectValues = projectRef.dictionaryWithValues(forKeys: ["name"])
            self.fallbackProjectName = projectValues["name"] as? String
        } else {
            self.fallbackProjectName = nil
        }
        TaskDefinitionRowRepair.logIfNeeded(repairs: repairs, entity: entity, path: "snapshot")
    }
}

private struct TaskTagLinkSnapshot {
    private static let keys = ["taskID", "tagID"]

    let taskID: UUID?
    let tagID: UUID?

    init(object: NSManagedObject) {
        let values = object.dictionaryWithValues(forKeys: Self.keys)
        self.taskID = values["taskID"] as? UUID
        self.tagID = values["tagID"] as? UUID
    }
}

private struct TaskDependencySnapshot {
    private static let keys = ["id", "taskID", "dependsOnTaskID", "kind", "createdAt"]

    let id: UUID
    let taskID: UUID?
    let dependsOnTaskID: UUID?
    let rawKind: String?
    let createdAt: Date

    init(object: NSManagedObject) {
        let values = object.dictionaryWithValues(forKeys: Self.keys)
        self.id = (values["id"] as? UUID) ?? UUID()
        self.taskID = values["taskID"] as? UUID
        self.dependsOnTaskID = values["dependsOnTaskID"] as? UUID
        self.rawKind = values["kind"] as? String
        self.createdAt = (values["createdAt"] as? Date) ?? Date()
    }
}

private struct ProjectNameSnapshot {
    private static let keys = ["id", "name"]

    let id: UUID?
    let name: String?

    init(object: NSManagedObject) {
        let values = object.dictionaryWithValues(forKeys: Self.keys)
        self.id = values["id"] as? UUID
        self.name = values["name"] as? String
    }
}

enum TaskDefinitionMutationApplier {
    static func applyCreateRequest(_ request: CreateTaskDefinitionRequest, to entity: NSManagedObject) {
        setAttribute("id", value: request.id, on: entity)
        setAttribute("taskID", value: request.id, on: entity)
        setAttribute("projectID", value: request.projectID, on: entity)
        setAttribute("iconSymbolName", value: request.iconSymbolName, on: entity)
        setAttribute("lifeAreaID", value: request.lifeAreaID, on: entity)
        setAttribute("sectionID", value: request.sectionID, on: entity)
        setAttribute("parentTaskID", value: request.parentTaskID, on: entity)
        setAttribute("recurrenceSeriesID", value: request.recurrenceSeriesID, on: entity)
        setAttribute("habitDefinitionID", value: request.habitDefinitionID, on: entity)
        setAttribute("title", value: request.title, on: entity)
        setAttribute("notes", value: request.details, on: entity)
        setAttribute("priority", value: request.priority.rawValue, on: entity)
        setAttribute("taskType", value: request.type.rawValue, on: entity)
        setAttribute("energy", value: request.energy.rawValue, on: entity)
        setAttribute("category", value: request.category.rawValue, on: entity)
        setAttribute("context", value: request.context.rawValue, on: entity)
        // The task and its planned day commit in the same Core Data save.
        setPlannedDay(request.plannedDate, on: entity)
        setAttribute("dueDate", value: request.dueDate, on: entity)
        setAttribute("scheduledStartAt", value: request.scheduledStartAt, on: entity)
        setAttribute("scheduledEndAt", value: request.scheduledEndAt, on: entity)
        setAttribute("isAllDay", value: request.isAllDay, on: entity)
        setAttribute("estimatedDuration", value: request.estimatedDuration, on: entity)
        setAttribute("actualDuration", value: nil, on: entity)
        setAttribute(
            "repeatPatternData",
            value: encodeRepeatPattern(request.repeatPattern, anchor: request.recurrenceAnchor),
            on: entity
        )
        setAttribute("planningBucketRaw", value: request.planningBucket.rawValue, on: entity)
        setAttribute("weeklyOutcomeID", value: request.weeklyOutcomeID, on: entity)
        setAttribute("deferredFromWeekStart", value: request.deferredFromWeekStart, on: entity)
        setAttribute("deferredCount", value: Int32(request.deferredCount), on: entity)
        setAttribute("replanCount", value: Int32(max(0, request.replanCount)), on: entity)
        setAttribute("isComplete", value: false, on: entity)
        setAttribute("dateAdded", value: request.createdAt, on: entity)
        setAttribute("dateCompleted", value: nil, on: entity)
        setAttribute("isEveningTask", value: request.isEveningTask, on: entity)
        setAttribute("alertReminderTime", value: request.alertReminderTime, on: entity)
        setAttribute("createdAt", value: request.createdAt, on: entity)
        setAttribute("updatedAt", value: Date(), on: entity)
        setAttribute("status", value: "pending", on: entity)
        setAttribute("version", value: Int32(1), on: entity)
    }

    static func applyUpdateRequest(_ request: UpdateTaskDefinitionRequest, to entity: NSManagedObject) {
        if let title = request.title {
            setAttribute("title", value: title, on: entity)
        }
        if let details = request.details {
            // An emptied note is stored as no note, so a cleared note reads back as it began.
            setAttribute("notes", value: details.isEmpty ? nil : details, on: entity)
        }
        if let projectID = request.projectID {
            setAttribute("projectID", value: projectID, on: entity)
        }
        if request.clearIconSymbolName {
            setAttribute("iconSymbolName", value: nil, on: entity)
        } else if request.iconSymbolName != nil {
            setAttribute("iconSymbolName", value: request.iconSymbolName, on: entity)
        }
        if request.clearLifeArea {
            setAttribute("lifeAreaID", value: nil, on: entity)
        } else if request.lifeAreaID != nil {
            setAttribute("lifeAreaID", value: request.lifeAreaID, on: entity)
        }
        if request.clearSection {
            setAttribute("sectionID", value: nil, on: entity)
        } else if request.sectionID != nil {
            setAttribute("sectionID", value: request.sectionID, on: entity)
        }
        if request.clearParentTaskLink {
            setAttribute("parentTaskID", value: nil, on: entity)
        } else if let parentTaskID = request.parentTaskID {
            setAttribute("parentTaskID", value: parentTaskID, on: entity)
        }
        if let recurrenceSeriesID = request.recurrenceSeriesID {
            setAttribute("recurrenceSeriesID", value: recurrenceSeriesID, on: entity)
        }
        if let habitDefinitionID = request.habitDefinitionID {
            setAttribute("habitDefinitionID", value: habitDefinitionID, on: entity)
        }
        applyPlannedDay(of: request, to: entity)
        if request.clearDueDate {
            setAttribute("dueDate", value: nil, on: entity)
        } else if let dueDate = request.dueDate {
            setAttribute("dueDate", value: dueDate, on: entity)
        }
        if request.clearScheduledStartAt {
            setAttribute("scheduledStartAt", value: nil, on: entity)
        } else if let scheduledStartAt = request.scheduledStartAt {
            setAttribute("scheduledStartAt", value: scheduledStartAt, on: entity)
        }
        if request.clearScheduledEndAt {
            setAttribute("scheduledEndAt", value: nil, on: entity)
        } else if let scheduledEndAt = request.scheduledEndAt {
            setAttribute("scheduledEndAt", value: scheduledEndAt, on: entity)
        }
        if let isAllDay = request.isAllDay {
            setAttribute("isAllDay", value: isAllDay, on: entity)
        }
        if let priority = request.priority {
            setAttribute("priority", value: priority.rawValue, on: entity)
        }
        if let type = request.type {
            setAttribute("taskType", value: type.rawValue, on: entity)
        }
        if let energy = request.energy {
            setAttribute("energy", value: energy.rawValue, on: entity)
        }
        if let category = request.category {
            setAttribute("category", value: category.rawValue, on: entity)
        }
        if let context = request.context {
            setAttribute("context", value: context.rawValue, on: entity)
        }
        if let isComplete = request.isComplete {
            setAttribute("isComplete", value: isComplete, on: entity)
            setAttribute("status", value: isComplete ? "completed" : "pending", on: entity)
        }
        if request.dateCompleted != nil || request.isComplete == false {
            setAttribute("dateCompleted", value: request.dateCompleted, on: entity)
        }
        if request.clearReminderTime {
            setAttribute("alertReminderTime", value: nil, on: entity)
        } else if let alertReminderTime = request.alertReminderTime {
            setAttribute("alertReminderTime", value: alertReminderTime, on: entity)
        }
        if request.clearEstimatedDuration {
            setAttribute("estimatedDuration", value: nil, on: entity)
        } else if let estimatedDuration = request.estimatedDuration {
            setAttribute("estimatedDuration", value: estimatedDuration, on: entity)
        }
        if let actualDuration = request.actualDuration {
            setAttribute("actualDuration", value: actualDuration, on: entity)
        }
        if request.clearRepeatPattern {
            setAttribute("repeatPatternData", value: nil, on: entity)
        } else if let repeatPattern = request.repeatPattern {
            setAttribute(
                "repeatPatternData",
                value: encodeRepeatPattern(
                    repeatPattern,
                    anchor: request.recurrenceAnchor ?? .scheduledDate
                ),
                on: entity
            )
        }
        if let planningBucket = request.planningBucket {
            setAttribute("planningBucketRaw", value: planningBucket.rawValue, on: entity)
        }
        if request.clearWeeklyOutcomeLink {
            setAttribute("weeklyOutcomeID", value: nil, on: entity)
        } else if let weeklyOutcomeID = request.weeklyOutcomeID {
            setAttribute("weeklyOutcomeID", value: weeklyOutcomeID, on: entity)
        }
        if request.clearDeferredFromWeekStart {
            setAttribute("deferredFromWeekStart", value: nil, on: entity)
        } else if let deferredFromWeekStart = request.deferredFromWeekStart {
            setAttribute("deferredFromWeekStart", value: deferredFromWeekStart, on: entity)
        }
        if let deferredCount = request.deferredCount {
            setAttribute("deferredCount", value: Int32(max(0, deferredCount)), on: entity)
        }
        if let replanCount = request.replanCount {
            setAttribute("replanCount", value: Int32(max(0, replanCount)), on: entity)
        }
        setAttribute("updatedAt", value: request.updatedAt, on: entity)
    }


    static func setAttribute(_ key: String, value: Any?, on entity: NSManagedObject) {
        guard entity.entity.attributesByName[key] != nil else { return }
        entity.setValue(value, forKey: key)
    }

    static func encodeRepeatPattern(
        _ repeatPattern: TaskRepeatPattern?,
        anchor: TaskRecurrenceRule.Anchor = .scheduledDate
    ) -> Data? {
        guard let repeatPattern else { return nil }
        return try? JSONEncoder().encode(TaskRecurrenceRule(pattern: repeatPattern, anchor: anchor))
    }
}

public final class CoreDataTaskDefinitionRepository: TaskDefinitionRepositoryProtocol, @unchecked Sendable {
    private let checklistContext: NSManagedObjectContext
    private let viewContext: NSManagedObjectContext
    let backgroundContext: NSManagedObjectContext

    /// Initializes a new instance.
    public init(container: NSPersistentContainer) {
        self.checklistContext = container.newBackgroundContext()
        self.viewContext = container.viewContext
        self.backgroundContext = container.newBackgroundContext()
        self.backgroundContext.mergePolicy = NSMergePolicy(merge: .mergeByPropertyObjectTrumpMergePolicyType)
    }

    /// Executes fetchAll.
    public func fetchAll(completion: @escaping @Sendable (Result<[TaskDefinition], Error>) -> Void) {
        fetchAll(query: nil, completion: completion)
    }

    /// Executes fetchAll.
    public func fetchAll(query: TaskDefinitionQuery?, completion: @escaping @Sendable (Result<[TaskDefinition], Error>) -> Void) {
        viewContext.perform {
            do {
                let request: NSFetchRequest<TaskDefinitionEntity> = TaskDefinitionEntity.fetchRequest()
                var predicates: [NSPredicate] = []
                if let query {
                    if let projectID = query.projectID {
                        predicates.append(NSPredicate(format: "projectID == %@", projectID as CVarArg))
                    }
                    if let sectionID = query.sectionID {
                        predicates.append(NSPredicate(format: "sectionID == %@", sectionID as CVarArg))
                    }
                    if let parentTaskID = query.parentTaskID {
                        predicates.append(NSPredicate(format: "parentTaskID == %@", parentTaskID as CVarArg))
                    }
                    if query.includeCompleted == false {
                        predicates.append(NSPredicate(format: "isComplete == NO"))
                    }
                    if let dueDateStart = query.dueDateStart {
                        predicates.append(NSPredicate(format: "dueDate >= %@", dueDateStart as CVarArg))
                    }
                    if let dueDateEnd = query.dueDateEnd {
                        predicates.append(NSPredicate(format: "dueDate <= %@", dueDateEnd as CVarArg))
                    }
                    if let updatedAfter = query.updatedAfter {
                        predicates.append(NSPredicate(format: "updatedAt >= %@", updatedAfter as CVarArg))
                    }
                    if query.planningBuckets.isEmpty == false {
                        predicates.append(NSPredicate(
                            format: "planningBucketRaw IN %@",
                            query.planningBuckets.map(\.rawValue)
                        ))
                    }
                    if let weeklyOutcomeID = query.weeklyOutcomeID {
                        predicates.append(NSPredicate(format: "weeklyOutcomeID == %@", weeklyOutcomeID as CVarArg))
                    }
                    if let searchText = query.searchText?.trimmingCharacters(in: .whitespacesAndNewlines),
                       searchText.isEmpty == false {
                        predicates.append(
                            NSCompoundPredicate(orPredicateWithSubpredicates: [
                                NSPredicate(format: "title CONTAINS[cd] %@", searchText),
                                NSPredicate(format: "notes CONTAINS[cd] %@", searchText)
                            ])
                        )
                    }
                }
                if predicates.isEmpty == false {
                    request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
                }
                request.sortDescriptors = [
                    NSSortDescriptor(key: "isComplete", ascending: true),
                    NSSortDescriptor(key: "dueDate", ascending: true),
                    NSSortDescriptor(key: "dateAdded", ascending: true),
                    NSSortDescriptor(key: "taskID", ascending: true),
                    NSSortDescriptor(key: "id", ascending: true)
                ]
                request.fetchBatchSize = 120
                if let query {
                    if let limit = query.limit, limit > 0 {
                        request.fetchLimit = limit
                        request.fetchBatchSize = min(max(50, limit), 200)
                    }
                    if let offset = query.offset, offset >= 0 {
                        request.fetchOffset = offset
                    }
                }
                let entities = try self.viewContext.fetch(request)
                completion(.success(try Self.mapTaskDefinitions(entities, context: self.viewContext)))
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// Executes fetchTaskDefinition.
    public func fetchTaskDefinition(id: UUID, completion: @escaping @Sendable (Result<TaskDefinition?, Error>) -> Void) {
        viewContext.perform {
            do {
                _ = try V2CoreDataRepositorySupport.requireID(id, field: "taskDefinition.id")
                let entity = try V2CoreDataRepositorySupport.fetchObject(
                    in: self.viewContext,
                    entityName: "TaskDefinition",
                    predicate: NSPredicate(format: "taskID == %@", id as CVarArg),
                    sort: [
                        NSSortDescriptor(key: "taskID", ascending: true),
                        NSSortDescriptor(key: "id", ascending: true)
                    ]
                )
                guard let entity else {
                    completion(.success(nil))
                    return
                }
                completion(.success(try Self.mapTaskDefinitions([entity], context: self.viewContext).first))
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// Executes create.
    public func create(_ task: TaskDefinition, completion: @escaping @Sendable (Result<TaskDefinition, Error>) -> Void) {
        let request = CreateTaskDefinitionRequest(
            id: task.id,
            recurrenceSeriesID: task.recurrenceSeriesID,
            habitDefinitionID: task.habitDefinitionID,
            title: task.title,
            details: task.details,
            projectID: task.projectID,
            projectName: task.projectName,
            iconSymbolName: task.iconSymbolName,
            lifeAreaID: task.lifeAreaID,
            sectionID: task.sectionID,
            dueDate: task.dueDate,
            scheduledStartAt: task.scheduledStartAt,
            scheduledEndAt: task.scheduledEndAt,
            isAllDay: task.isAllDay,
            parentTaskID: task.parentTaskID,
            tagIDs: task.tagIDs,
            dependencies: task.dependencies,
            priority: task.priority,
            type: task.type,
            energy: task.energy,
            category: task.category,
            context: task.context,
            isEveningTask: task.isEveningTask,
            alertReminderTime: task.alertReminderTime,
            estimatedDuration: task.estimatedDuration,
            repeatPattern: task.repeatPattern,
            recurrenceAnchor: task.recurrenceAnchor,
            planningBucket: task.planningBucket,
            weeklyOutcomeID: task.weeklyOutcomeID,
            deferredFromWeekStart: task.deferredFromWeekStart,
            deferredCount: task.deferredCount,
            replanCount: task.replanCount,
            createdAt: task.createdAt
        )
        create(request: request, completion: completion)
    }

    /// Executes create.
    public func create(
        request: CreateTaskDefinitionRequest,
        completion: @escaping @Sendable (Result<TaskDefinition, Error>) -> Void
    ) {
        backgroundContext.perform {
            do {
                _ = try V2CoreDataRepositorySupport.requireID(request.id, field: "taskDefinition.id")
                _ = try V2CoreDataRepositorySupport.requireID(request.projectID, field: "taskDefinition.projectID")
                _ = try V2CoreDataRepositorySupport.requireNonEmpty(request.title, field: "taskDefinition.title")
                let entity = try V2CoreDataRepositorySupport.upsertByID(
                    in: self.backgroundContext,
                    entityName: "TaskDefinition",
                    id: request.id
                )
                TaskDefinitionMutationApplier.applyCreateRequest(request, to: entity)
                try self.backgroundContext.save()
                let mapped = try Self.mapTaskDefinitions([entity], context: self.backgroundContext)
                if let first = mapped.first {
                    completion(.success(first))
                } else {
                    completion(.failure(NSError(
                        domain: "CoreDataTaskDefinitionRepository",
                        code: 500,
                        userInfo: [NSLocalizedDescriptionKey: "Failed to map created TaskDefinition"]
                    )))
                }
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// Executes update.
    public func update(_ task: TaskDefinition, completion: @escaping @Sendable (Result<TaskDefinition, Error>) -> Void) {
        var request = UpdateTaskDefinitionRequest(replacing: task)
        request.actualDuration = task.actualDuration
        update(request: request, completion: completion)
    }

    /// Executes update.
    public func update(
        request: UpdateTaskDefinitionRequest,
        completion: @escaping @Sendable (Result<TaskDefinition, Error>) -> Void
    ) {
        backgroundContext.perform {
            do {
                _ = try V2CoreDataRepositorySupport.requireID(request.id, field: "taskDefinition.id")
                guard let entity = try V2CoreDataRepositorySupport.canonicalWriteRepairObject(
                    in: self.backgroundContext,
                    entityName: "TaskDefinition",
                    predicate: NSPredicate(format: "taskID == %@", request.id as CVarArg),
                    sort: [
                        NSSortDescriptor(key: "taskID", ascending: true),
                        NSSortDescriptor(key: "id", ascending: true)
                    ]
                ) else {
                    completion(.failure(NSError(
                        domain: "CoreDataTaskDefinitionRepository",
                        code: 404,
                        userInfo: [NSLocalizedDescriptionKey: "TaskDefinition not found"]
                    )))
                    return
                }
                let wasComplete = (entity.value(forKey: "isComplete") as? Bool) ?? false
                TaskDefinitionMutationApplier.applyUpdateRequest(request, to: entity)
                if wasComplete == false, request.isComplete == true {
                    try Self.materializeCompletionAnchoredNextIfNeeded(
                        from: entity,
                        in: self.backgroundContext
                    )
                }
                try self.backgroundContext.save()
                completion(.success(try Self.mapTaskDefinitions([entity], context: self.backgroundContext).first ?? Self.mapTaskDefinition(entity)))
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// Completion-anchored recurrences deliberately materialize only after a
    /// completion. Scheduled-date recurrences continue to use the horizon
    /// materializer. Keeping this at the canonical repository boundary means
    /// Home, Plan, widgets, shortcuts, and batch completion all obey the same
    /// rule instead of relying on whichever screen issued the command.
    private static func materializeCompletionAnchoredNextIfNeeded(
        from completedEntity: NSManagedObject,
        in context: NSManagedObjectContext
    ) throws {
        guard
            let data = completedEntity.value(forKey: "repeatPatternData") as? Data,
            let rule = decodeRecurrenceRule(data),
            rule.anchor == .completionDate
        else {
            return
        }

        let completed = try mapTaskDefinitions([completedEntity], context: context).first
        guard let completed else { return }
        let completedAt = completed.dateCompleted ?? Date()
        let scheduledAnchor = completed.dueDate ?? completed.scheduledStartAt ?? completedAt
        guard let nextDate = rule.nextOccurrence(
            scheduledDate: scheduledAnchor,
            completedAt: completedAt
        ) else {
            return
        }

        let seriesID = completed.recurrenceSeriesID ?? completed.id
        let startOfDay = Calendar.current.startOfDay(for: nextDate)
        let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: startOfDay)
            ?? startOfDay.addingTimeInterval(86_400)
        let duplicateRequest = NSFetchRequest<NSManagedObject>(entityName: "TaskDefinition")
        duplicateRequest.fetchLimit = 1
        duplicateRequest.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSPredicate(format: "recurrenceSeriesID == %@", seriesID as CVarArg),
            NSPredicate(format: "dueDate >= %@", startOfDay as CVarArg),
            NSPredicate(format: "dueDate < %@", endOfDay as CVarArg)
        ])
        guard try context.fetch(duplicateRequest).isEmpty else { return }

        let duration = completed.scheduledStartAt.flatMap { start in
            completed.scheduledEndAt.map { max(60, $0.timeIntervalSince(start)) }
        } ?? completed.estimatedDuration
        let normalized = TaskScheduleNormalizer.normalize(
            deadlineDate: nextDate,
            existingScheduledStartAt: completed.scheduledStartAt,
            existingScheduledEndAt: completed.scheduledEndAt,
            estimatedDuration: duration,
            preserveExistingDuration: true,
            allDayIntent: completed.isAllDay
        )
        let nextID = UUID()
        let next = try V2CoreDataRepositorySupport.upsertByID(
            in: context,
            entityName: "TaskDefinition",
            id: nextID
        )
        TaskDefinitionMutationApplier.applyCreateRequest(
            CreateTaskDefinitionRequest(
                id: nextID,
                recurrenceSeriesID: seriesID,
                habitDefinitionID: completed.habitDefinitionID,
                title: completed.title,
                details: completed.details,
                projectID: completed.projectID,
                projectName: completed.projectName,
                iconSymbolName: completed.iconSymbolName,
                lifeAreaID: completed.lifeAreaID,
                sectionID: completed.sectionID,
                dueDate: normalized.dueDate,
                scheduledStartAt: normalized.scheduledStartAt,
                scheduledEndAt: normalized.scheduledEndAt,
                isAllDay: normalized.isAllDay,
                parentTaskID: completed.parentTaskID,
                tagIDs: completed.tagIDs,
                dependencies: completed.dependencies.map {
                    TaskDependencyLinkDefinition(
                        taskID: nextID,
                        dependsOnTaskID: $0.dependsOnTaskID,
                        kind: $0.kind
                    )
                },
                priority: completed.priority,
                type: completed.type,
                energy: completed.energy,
                category: completed.category,
                context: completed.context,
                isEveningTask: completed.isEveningTask,
                estimatedDuration: completed.estimatedDuration,
                repeatPattern: rule.pattern,
                recurrenceAnchor: rule.anchor,
                planningBucket: completed.planningBucket,
                weeklyOutcomeID: completed.weeklyOutcomeID,
                createdAt: Date()
            ),
            to: next
        )
    }

    /// Executes fetchChildren.
    public func fetchChildren(parentTaskID: UUID, completion: @escaping @Sendable (Result<[TaskDefinition], Error>) -> Void) {
        do {
            _ = try V2CoreDataRepositorySupport.requireID(parentTaskID, field: "taskDefinition.parentTaskID")
        } catch {
            completion(.failure(error))
            return
        }
        fetchAll(
            query: TaskDefinitionQuery(parentTaskID: parentTaskID, includeCompleted: true),
            completion: completion
        )
    }

    /// Executes delete.
    public func delete(id: UUID, completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        backgroundContext.perform {
            do {
                _ = try V2CoreDataRepositorySupport.requireID(id, field: "taskDefinition.id")
                if let entity = try V2CoreDataRepositorySupport.canonicalWriteRepairObject(
                    in: self.backgroundContext,
                    entityName: "TaskDefinition",
                    predicate: NSPredicate(format: "taskID == %@", id as CVarArg),
                    sort: [
                        NSSortDescriptor(key: "taskID", ascending: true),
                        NSSortDescriptor(key: "id", ascending: true)
                    ]
                ) {
                    self.backgroundContext.delete(entity)
                    try self.backgroundContext.save()
                }
                completion(.success(()))
            } catch {
                completion(.failure(error))
            }
        }
    }

    private static func mapTaskDefinition(from snapshot: TaskEntitySnapshot) -> TaskDefinition {
        let energy = TaskEnergy(rawValue: snapshot.energyRaw) ?? .medium
        let category = TaskCategory(rawValue: snapshot.categoryRaw) ?? .general
        let context = TaskContext(rawValue: snapshot.contextRaw) ?? .anywhere
        let recurrenceRule = snapshot.repeatPatternData.flatMap(Self.decodeRecurrenceRule)
        let repeatPattern = recurrenceRule?.pattern
        let projectName = snapshot.fallbackProjectName ?? ProjectConstants.inboxProjectName
        let planningBucket = TaskPlanningBucket(rawValue: snapshot.planningBucketRaw ?? "") ?? .thisWeek

        return TaskDefinition(
            id: snapshot.taskID,
            recurrenceSeriesID: snapshot.recurrenceSeriesID,
            habitDefinitionID: snapshot.habitDefinitionID,
            projectID: snapshot.projectID,
            projectName: projectName,
            iconSymbolName: snapshot.iconSymbolName,
            lifeAreaID: snapshot.lifeAreaID,
            sectionID: snapshot.sectionID,
            parentTaskID: snapshot.parentTaskID,
            title: snapshot.title,
            details: snapshot.notes,
            priority: TaskPriority(rawValue: snapshot.priorityRaw),
            type: TaskType(rawValue: snapshot.taskTypeRaw),
            energy: energy,
            category: category,
            context: context,
            dueDate: snapshot.dueDate,
            scheduledStartAt: snapshot.scheduledStartAt,
            scheduledEndAt: snapshot.scheduledEndAt,
            isAllDay: snapshot.isAllDay,
            isComplete: snapshot.isComplete,
            dateAdded: snapshot.dateAdded,
            dateCompleted: snapshot.dateCompleted,
            isEveningTask: snapshot.isEveningTask,
            alertReminderTime: snapshot.alertReminderTime,
            tagIDs: [],
            dependencies: [],
            estimatedDuration: snapshot.estimatedDuration,
            actualDuration: snapshot.actualDuration,
            repeatPattern: repeatPattern,
            recurrenceAnchor: recurrenceRule?.anchor ?? .scheduledDate,
            planningBucket: planningBucket,
            weeklyOutcomeID: snapshot.weeklyOutcomeID,
            deferredFromWeekStart: snapshot.deferredFromWeekStart,
            deferredCount: snapshot.deferredCount,
            replanCount: snapshot.replanCount,
            createdAt: snapshot.createdAt,
            updatedAt: snapshot.updatedAt
        )
    }

    /// Executes mapTaskDefinition.
    static func mapTaskDefinition(_ entity: NSManagedObject) -> TaskDefinition {
        if CoreDataTaskMappingConfiguration.isSnapshotMappingEnabled {
            return mapTaskDefinition(from: TaskEntitySnapshot(entity: entity))
        }

        var repairs: [String] = []
        let taskID = attributeValue("taskID", from: entity)
            ?? attributeValue("id", from: entity)
            ?? TaskDefinitionRowRepair.repairedUUID(for: entity, field: "taskID", repairs: &repairs)
        let projectID: UUID
        if let storedProjectID: UUID = attributeValue("projectID", from: entity) {
            projectID = storedProjectID
        } else {
            repairs.append("projectID")
            projectID = ProjectConstants.inboxProjectID
        }
        let storedDateAdded: Date? = attributeValue("dateAdded", from: entity)
        let storedCreatedAt: Date? = attributeValue("createdAt", from: entity)
        let storedUpdatedAt: Date? = attributeValue("updatedAt", from: entity)
        let dateAdded = TaskDefinitionRowRepair.repairedDate(
            storedDateAdded,
            fallbacks: [storedCreatedAt, storedUpdatedAt],
            field: "dateAdded",
            repairs: &repairs
        )
        let createdAt = TaskDefinitionRowRepair.repairedDate(
            storedCreatedAt,
            fallbacks: [storedDateAdded, storedUpdatedAt],
            field: "createdAt",
            repairs: &repairs
        )
        let updatedAt = TaskDefinitionRowRepair.repairedDate(
            storedUpdatedAt,
            fallbacks: [storedCreatedAt, storedDateAdded],
            field: "updatedAt",
            repairs: &repairs
        )
        TaskDefinitionRowRepair.logIfNeeded(repairs: repairs, entity: entity, path: "managed_object")
        let title = attributeValue("title", from: entity) ?? "Untitled Task"
        let details: String? = attributeValue("notes", from: entity)
        let typeRaw: Int32 = attributeValue("taskType", from: entity) ?? 1
        let priorityRaw: Int32 = attributeValue("priority", from: entity) ?? 2
        let energy = TaskEnergy(rawValue: attributeValue("energy", from: entity) ?? "") ?? .medium
        let category = TaskCategory(rawValue: attributeValue("category", from: entity) ?? "") ?? .general
        let context = TaskContext(rawValue: attributeValue("context", from: entity) ?? "") ?? .anywhere
        let projectName = resolvedProjectName(from: entity) ?? ProjectConstants.inboxProjectName
        let recurrenceRule = decodeRecurrenceRule(from: entity)
        let repeatPattern = recurrenceRule?.pattern
        let estimatedDuration = (attributeValue("estimatedDuration", from: entity) as Double?).flatMap { $0 > 0 ? $0 : nil }
        let actualDuration = (attributeValue("actualDuration", from: entity) as Double?).flatMap { $0 > 0 ? $0 : nil }
        let planningBucket = TaskPlanningBucket(rawValue: attributeValue("planningBucketRaw", from: entity) ?? "") ?? .thisWeek
        let deferredCount = max(0, Int((attributeValue("deferredCount", from: entity) as Int32?) ?? 0))
        let replanCount = max(0, Int((attributeValue("replanCount", from: entity) as Int32?) ?? 0))

        return TaskDefinition(
            id: taskID,
            recurrenceSeriesID: attributeValue("recurrenceSeriesID", from: entity),
            habitDefinitionID: attributeValue("habitDefinitionID", from: entity),
            projectID: projectID,
            projectName: projectName,
            iconSymbolName: attributeValue("iconSymbolName", from: entity),
            lifeAreaID: attributeValue("lifeAreaID", from: entity),
            sectionID: attributeValue("sectionID", from: entity),
            parentTaskID: attributeValue("parentTaskID", from: entity),
            title: title,
            details: details,
            priority: TaskPriority(rawValue: priorityRaw),
            type: TaskType(rawValue: typeRaw),
            energy: energy,
            category: category,
            context: context,
            dueDate: attributeValue("dueDate", from: entity),
            scheduledStartAt: attributeValue("scheduledStartAt", from: entity),
            scheduledEndAt: attributeValue("scheduledEndAt", from: entity),
            isAllDay: attributeValue("isAllDay", from: entity) ?? false,
            isComplete: attributeValue("isComplete", from: entity) ?? false,
            dateAdded: dateAdded,
            dateCompleted: attributeValue("dateCompleted", from: entity),
            isEveningTask: attributeValue("isEveningTask", from: entity) ?? false,
            alertReminderTime: attributeValue("alertReminderTime", from: entity),
            tagIDs: [],
            dependencies: [],
            estimatedDuration: estimatedDuration,
            actualDuration: actualDuration,
            repeatPattern: repeatPattern,
            recurrenceAnchor: recurrenceRule?.anchor ?? .scheduledDate,
            planningBucket: planningBucket,
            weeklyOutcomeID: attributeValue("weeklyOutcomeID", from: entity),
            deferredFromWeekStart: attributeValue("deferredFromWeekStart", from: entity),
            deferredCount: deferredCount,
            replanCount: replanCount,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    /// Executes mapTaskDefinitions.
    static func mapTaskDefinitions(
        _ entities: [NSManagedObject],
        context: NSManagedObjectContext
    ) throws -> [TaskDefinition] {
        guard entities.isEmpty == false else { return [] }
        if CoreDataTaskMappingConfiguration.isSnapshotMappingEnabled {
            logDebug(
                event: "taskMapSnapshotPathUsed",
                message: "Using snapshot-based Core Data task mapping path",
                fields: ["entity_count": String(entities.count)]
            )

            let snapshots = entities.map(TaskEntitySnapshot.init)
            let taskIDs = snapshots.map(\.taskID)
            let projectIDs = snapshots.map(\.projectID)
            let tagIDsByTaskID = try hydrateTagIDsByTaskID(taskIDs: taskIDs, context: context)
            let dependenciesByTaskID = try hydrateDependenciesByTaskID(taskIDs: taskIDs, context: context)
            let projectNamesByProjectID = try hydrateProjectNamesByProjectID(projectIDs: projectIDs, context: context)

            return snapshots.map { snapshot in
                var mapped = mapTaskDefinition(from: snapshot)
                mapped.tagIDs = tagIDsByTaskID[mapped.id] ?? []
                mapped.dependencies = dependenciesByTaskID[mapped.id] ?? []
                mapped.projectName = projectNamesByProjectID[mapped.projectID] ?? mapped.projectName
                return mapped
            }
        }

        let taskIDs: [UUID] = entities.compactMap { entity -> UUID? in
            let taskID: UUID? = attributeValue("taskID", from: entity)
            return taskID ?? attributeValue("id", from: entity)
        }
        let projectIDs = entities.compactMap { entity in
            attributeValue("projectID", from: entity) as UUID?
        }
        let tagIDsByTaskID = try hydrateTagIDsByTaskID(taskIDs: taskIDs, context: context)
        let dependenciesByTaskID = try hydrateDependenciesByTaskID(taskIDs: taskIDs, context: context)
        let projectNamesByProjectID = try hydrateProjectNamesByProjectID(projectIDs: projectIDs, context: context)

        return entities.map { entity in
            var mapped = mapTaskDefinition(entity)
            mapped.tagIDs = tagIDsByTaskID[mapped.id] ?? []
            mapped.dependencies = dependenciesByTaskID[mapped.id] ?? []
            mapped.projectName = projectNamesByProjectID[mapped.projectID] ?? mapped.projectName
            return mapped
        }
    }

    /// Executes hydrateTagIDsByTaskID.
    fileprivate static func hydrateTagIDsByTaskID(
        taskIDs: [UUID],
        context: NSManagedObjectContext
    ) throws -> [UUID: [UUID]] {
        guard taskIDs.isEmpty == false else { return [:] }
        let uniqueTaskIDs = Array(Set(taskIDs))
        let request = NSFetchRequest<NSManagedObject>(entityName: "TaskTagLink")
        request.predicate = NSPredicate(format: "taskID IN %@", uniqueTaskIDs as NSArray)
        request.sortDescriptors = [
            NSSortDescriptor(key: "taskID", ascending: true),
            NSSortDescriptor(key: "tagID", ascending: true),
            NSSortDescriptor(key: "id", ascending: true)
        ]

        let objects = try context.fetch(request)
        var grouped: [UUID: [UUID]] = [:]
        var seen: [UUID: Set<UUID>] = [:]

        for object in objects {
            if CoreDataTaskMappingConfiguration.isSnapshotMappingEnabled {
                let snapshot = TaskTagLinkSnapshot(object: object)
                guard let taskID = snapshot.taskID, let tagID = snapshot.tagID else {
                    continue
                }
                if seen[taskID, default: []].contains(tagID) {
                    continue
                }
                seen[taskID, default: []].insert(tagID)
                grouped[taskID, default: []].append(tagID)
                continue
            }
            guard
                let taskID: UUID = attributeValue("taskID", from: object),
                let tagID: UUID = attributeValue("tagID", from: object)
            else {
                continue
            }
            if seen[taskID, default: []].contains(tagID) {
                continue
            }
            seen[taskID, default: []].insert(tagID)
            grouped[taskID, default: []].append(tagID)
        }

        for (taskID, values) in grouped {
            grouped[taskID] = values.sorted { $0.uuidString < $1.uuidString }
        }

        return grouped
    }

    /// Executes hydrateDependenciesByTaskID.
    fileprivate static func hydrateDependenciesByTaskID(
        taskIDs: [UUID],
        context: NSManagedObjectContext
    ) throws -> [UUID: [TaskDependencyLinkDefinition]] {
        guard taskIDs.isEmpty == false else { return [:] }
        let uniqueTaskIDs = Array(Set(taskIDs))
        let request = NSFetchRequest<NSManagedObject>(entityName: "TaskDependency")
        request.predicate = NSPredicate(format: "taskID IN %@", uniqueTaskIDs as NSArray)
        request.sortDescriptors = [
            NSSortDescriptor(key: "taskID", ascending: true),
            NSSortDescriptor(key: "createdAt", ascending: true),
            NSSortDescriptor(key: "dependsOnTaskID", ascending: true),
            NSSortDescriptor(key: "id", ascending: true)
        ]

        let objects = try context.fetch(request)
        var grouped: [UUID: [TaskDependencyLinkDefinition]] = [:]
        var seen: [UUID: Set<String>] = [:]

        for object in objects {
            if CoreDataTaskMappingConfiguration.isSnapshotMappingEnabled {
                let snapshot = TaskDependencySnapshot(object: object)
                guard
                    let taskID = snapshot.taskID,
                    let dependsOnTaskID = snapshot.dependsOnTaskID,
                    let rawKind = snapshot.rawKind,
                    let kind = TaskDependencyKind(rawValue: rawKind)
                else {
                    continue
                }

                let key = V2CoreDataRepositorySupport.compositeKey([
                    taskID.uuidString,
                    dependsOnTaskID.uuidString,
                    kind.rawValue
                ])
                if seen[taskID, default: []].contains(key) {
                    continue
                }
                seen[taskID, default: []].insert(key)

                grouped[taskID, default: []].append(
                    TaskDependencyLinkDefinition(
                        id: snapshot.id,
                        taskID: taskID,
                        dependsOnTaskID: dependsOnTaskID,
                        kind: kind,
                        createdAt: snapshot.createdAt
                    )
                )
                continue
            }
            guard
                let taskID: UUID = attributeValue("taskID", from: object),
                let dependsOnTaskID: UUID = attributeValue("dependsOnTaskID", from: object),
                let rawKind: String = attributeValue("kind", from: object),
                let kind = TaskDependencyKind(rawValue: rawKind)
            else {
                continue
            }

            let key = V2CoreDataRepositorySupport.compositeKey([
                taskID.uuidString,
                dependsOnTaskID.uuidString,
                kind.rawValue
            ])
            if seen[taskID, default: []].contains(key) {
                continue
            }
            seen[taskID, default: []].insert(key)

            grouped[taskID, default: []].append(
                TaskDependencyLinkDefinition(
                    id: attributeValue("id", from: object) ?? UUID(),
                    taskID: taskID,
                    dependsOnTaskID: dependsOnTaskID,
                    kind: kind,
                    createdAt: attributeValue("createdAt", from: object) ?? Date()
                )
            )
        }

        return grouped
    }

    /// Executes hydrateProjectNamesByProjectID.
    fileprivate static func hydrateProjectNamesByProjectID(
        projectIDs: [UUID],
        context: NSManagedObjectContext
    ) throws -> [UUID: String] {
        guard projectIDs.isEmpty == false else { return [:] }
        let uniqueProjectIDs = Array(Set(projectIDs))
        let request = NSFetchRequest<NSManagedObject>(entityName: "Project")
        request.predicate = NSPredicate(format: "id IN %@", uniqueProjectIDs as NSArray)
        request.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]

        let objects = try context.fetch(request)
        var namesByID: [UUID: String] = [:]
        for object in objects {
            if CoreDataTaskMappingConfiguration.isSnapshotMappingEnabled {
                let snapshot = ProjectNameSnapshot(object: object)
                guard
                    let id = snapshot.id,
                    let name = snapshot.name,
                    name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                else {
                    continue
                }
                namesByID[id] = name
                continue
            }
            guard
                let id: UUID = attributeValue("id", from: object),
                let name: String = attributeValue("name", from: object),
                name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            else {
                continue
            }
            namesByID[id] = name
        }
        return namesByID
    }

    fileprivate static func attributeValue<T>(_ key: String, from entity: NSManagedObject) -> T? {
        guard entity.entity.attributesByName[key] != nil else { return nil }
        return entity.value(forKey: key) as? T
    }

    /// Executes resolvedProjectName.
    private static func resolvedProjectName(from entity: NSManagedObject) -> String? {
        guard let projectRef = entity.value(forKey: "projectRef") as? NSManagedObject else {
            return nil
        }
        return attributeValue("name", from: projectRef)
    }

    /// Executes decodeRepeatPattern.
    private static func decodeRepeatPattern(from entity: NSManagedObject) -> TaskRepeatPattern? {
        decodeRecurrenceRule(from: entity)?.pattern
    }

    private static func decodeRecurrenceRule(from entity: NSManagedObject) -> TaskRecurrenceRule? {
        guard
            let data = attributeValue("repeatPatternData", from: entity) as Data?,
            data.isEmpty == false
        else {
            return nil
        }
        return decodeRecurrenceRule(data)
    }

    private static func decodeRepeatPattern(_ data: Data) -> TaskRepeatPattern? {
        decodeRecurrenceRule(data)?.pattern
    }

    private static func decodeRecurrenceRule(_ data: Data) -> TaskRecurrenceRule? {
        let decoder = JSONDecoder()
        if let rule = try? decoder.decode(TaskRecurrenceRule.self, from: data) {
            return rule
        }
        guard let legacy = try? decoder.decode(TaskRepeatPattern.self, from: data) else {
            return nil
        }
        return TaskRecurrenceRule(pattern: legacy, anchor: .scheduledDate)
    }
}

public final class CoreDataTaskTagLinkRepository: TaskTagLinkRepositoryProtocol, @unchecked Sendable {
    private let viewContext: NSManagedObjectContext
    private let backgroundContext: NSManagedObjectContext

    /// Initializes a new instance.
    public init(container: NSPersistentContainer) {
        self.viewContext = container.viewContext
        self.backgroundContext = container.newBackgroundContext()
        self.backgroundContext.mergePolicy = NSMergePolicy(merge: .mergeByPropertyObjectTrumpMergePolicyType)
    }

    /// Executes fetchTagIDs.
    public func fetchTagIDs(taskID: UUID, completion: @escaping @Sendable (Result<[UUID], Error>) -> Void) {
        viewContext.perform {
            do {
                _ = try V2CoreDataRepositorySupport.requireID(taskID, field: "taskTagLink.taskID")
                let objects = try V2CoreDataRepositorySupport.fetchObjects(
                    in: self.viewContext,
                    entityName: "TaskTagLink",
                    predicate: NSPredicate(format: "taskID == %@", taskID as CVarArg),
                    sort: [NSSortDescriptor(key: "tagID", ascending: true)]
                )
                let ids = objects.compactMap { $0.value(forKey: "tagID") as? UUID }
                completion(.success(Array(Set(ids)).sorted { $0.uuidString < $1.uuidString }))
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// Executes replaceTagLinks.
    public func replaceTagLinks(taskID: UUID, tagIDs: [UUID], completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        backgroundContext.perform {
            do {
                _ = try V2CoreDataRepositorySupport.requireID(taskID, field: "taskTagLink.taskID")
                let uniqueTagIDs = Array(Set(tagIDs)).sorted { $0.uuidString < $1.uuidString }
                for tagID in uniqueTagIDs {
                    _ = try V2CoreDataRepositorySupport.requireID(tagID, field: "taskTagLink.tagID")
                }
                let existing = try V2CoreDataRepositorySupport.fetchObjects(
                    in: self.backgroundContext,
                    entityName: "TaskTagLink",
                    predicate: NSPredicate(format: "taskID == %@", taskID as CVarArg),
                    sort: [
                        NSSortDescriptor(key: "tagID", ascending: true),
                        NSSortDescriptor(key: "id", ascending: true)
                    ]
                )

                let existingByTagID = Dictionary(
                    grouping: existing,
                    by: { $0.value(forKey: "tagID") as? UUID ?? UUID() }
                )
                let uniqueSet = Set(uniqueTagIDs)

                for object in existing {
                    let tagID = object.value(forKey: "tagID") as? UUID
                    if let tagID, uniqueSet.contains(tagID) == false {
                        self.backgroundContext.delete(object)
                    }
                }

                for tagID in uniqueTagIDs {
                    let duplicates = existingByTagID[tagID] ?? []
                    if let canonical = duplicates.first {
                        canonical.setValue(taskID, forKey: "taskID")
                        canonical.setValue(tagID, forKey: "tagID")
                        canonical.setValue(canonical.value(forKey: "createdAt") as? Date ?? Date(), forKey: "createdAt")
                        for duplicate in duplicates.dropFirst() {
                            self.backgroundContext.delete(duplicate)
                        }
                    } else {
                        let object = NSEntityDescription.insertNewObject(forEntityName: "TaskTagLink", into: self.backgroundContext)
                        object.setValue(UUID(), forKey: "id")
                        object.setValue(taskID, forKey: "taskID")
                        object.setValue(tagID, forKey: "tagID")
                        object.setValue(Date(), forKey: "createdAt")
                    }
                }

                try self.backgroundContext.save()
                completion(.success(()))
            } catch {
                completion(.failure(error))
            }
        }
    }
}


/// A local preview. The approval identifier is also the new step's identifier.
/// Nothing is sent to a provider or committed when creating this value.
public struct EvaChecklistReview: Identifiable, Sendable {
    public let id: UUID
    public let task: TaskDefinition
    public let steps: [TaskDefinition]
}

public enum EvaChecklistRequest: Sendable {
    case review(UUID)
    case approve(EvaChecklistReview, title: String)
    case undo(taskID: UUID, approvalID: UUID)

    fileprivate var taskID: UUID {
        switch self {
        case .review(let id), .undo(let id, _): return id
        case .approve(let review, _): return review.task.id
        }
    }
}

public enum EvaChecklistResult: Sendable {
    case review(EvaChecklistReview)
    case changed(EvaChecklistReview)
    case added(EvaChecklistReview, approvalID: UUID)
    case undone(EvaChecklistReview)
}

public enum EvaChecklistFailure: Error {
    case unavailable, changed, invalidTitle
}

public protocol EvaChecklistWriting: Sendable {
    func performChecklist(_ request: EvaChecklistRequest,
                          completion: @escaping @Sendable (Result<EvaChecklistResult, Error>) -> Void)
}

extension CoreDataTaskDefinitionRepository: EvaChecklistWriting {
    // Multiple scenes may have independent repositories over the same store.
    private static let approvalLock = NSLock()

    public func performChecklist(_ request: EvaChecklistRequest,
                                 completion: @escaping @Sendable (Result<EvaChecklistResult, Error>) -> Void) {
        checklistContext.perform { [self] in
            let result = Result {
                try Self.approvalLock.withLock {
                    defer { checklistContext.reset() }
                    return try Self.performChecklist(request, in: checklistContext)
                }
            }
            completion(result)
        }
    }

    private static func performChecklist(_ request: EvaChecklistRequest,
                                         in context: NSManagedObjectContext) throws -> EvaChecklistResult {
        let taskID = request.taskID
        func rows(_ entity: String, _ predicate: NSPredicate) throws -> [NSManagedObject] {
            let fetch = NSFetchRequest<NSManagedObject>(entityName: entity)
            fetch.predicate = predicate
            return try context.fetch(fetch)
        }
        func taskRows(_ id: UUID) throws -> [NSManagedObject] {
            try rows("TaskDefinition", NSPredicate(format: "taskID == %@ OR id == %@", id as CVarArg, id as CVarArg))
        }
        func snapshot() throws -> EvaChecklistReview {
            let parents = try taskRows(taskID)
            guard parents.count == 1, let task = try mapTaskDefinitions(parents, context: context).first,
                  task.id == taskID else { throw EvaChecklistFailure.unavailable }
            let children = try rows("TaskDefinition", NSPredicate(format: "parentTaskID == %@", taskID as CVarArg))
            let steps = try mapTaskDefinitions(children, context: context)
                .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
            guard Set(steps.map(\.id)).count == steps.count else { throw EvaChecklistFailure.unavailable }
            return EvaChecklistReview(id: UUID(), task: task, steps: steps)
        }

        let current = try snapshot()
        if case .review = request { return .review(current) }
        let approvalID: UUID
        switch request {
        case .approve(let review, _): approvalID = review.id
        case .undo(_, let id): approvalID = id
        case .review: return .review(current)
        }
        let runs = try rows("AssistantActionRun", NSPredicate(format: "id == %@", approvalID as CVarArg))
        let matches = try taskRows(approvalID)
        let source = "eva.step." + taskID.uuidString
        if let receipt = runs.first {
            guard runs.count == 1, receipt.value(forKey: "threadID") as? String == source else {
                throw EvaChecklistFailure.changed
            }
            let status = receipt.value(forKey: "status") as? String
            if status == AssistantActionStatus.undone.rawValue, case .undo = request, matches.isEmpty {
                return .undone(current)
            }
            guard status == AssistantActionStatus.applied.rawValue, matches.count == 1,
                  let row = matches.first, row.value(forKey: "source") as? String == "eva.step",
                  let step = current.steps.first(where: { $0.id == approvalID }),
                  step.parentTaskID == taskID,
                  receipt.value(forKey: "appliedAt") as? Date == step.updatedAt,
                  receipt.value(forKey: "createdAt") as? Date == step.createdAt else {
                throw EvaChecklistFailure.changed
            }
            if case .approve(_, let title) = request {
                guard step.title == title.trimmingCharacters(in: .whitespacesAndNewlines) else {
                    throw EvaChecklistFailure.changed
                }
                return .added(current, approvalID: approvalID)
            }

            // Refuse to cascade into a nested step, tag or dependency, including
            // links written by legacy clients that only populated foreign keys.
            guard !step.isComplete, step.tagIDs.isEmpty, step.dependencies.isEmpty,
                  step.actualDuration == nil, step.details == nil,
                  (row.value(forKey: "version") as? NSNumber)?.intValue == 1 else {
                throw EvaChecklistFailure.changed
            }
            for relation in row.entity.relationshipsByName.values where relation.deleteRule == .cascadeDeleteRule {
                guard (row.value(forKey: relation.name) as? NSSet)?.count == 0 else { throw EvaChecklistFailure.changed }
            }
            for (entity, field) in [("TaskDefinition", "parentTaskID"), ("TaskDependency", "dependsOnTaskID"),
                                    ("TaskDependency", "taskID"), ("TaskTagLink", "taskID")] {
                guard try rows(entity, NSPredicate(format: "%K == %@", field, approvalID as CVarArg)).isEmpty else {
                    throw EvaChecklistFailure.changed
                }
            }
            context.delete(row)
            receipt.setValue(AssistantActionStatus.undone.rawValue, forKey: "status")
            receipt.setValue(AssistantRollbackStatus.verified.rawValue, forKey: "rollbackStatus")
            receipt.setValue(Date(), forKey: "rollbackVerifiedAt")
            try context.save()
            return .undone(try snapshot())
        }

        guard case .approve(let reviewed, let input) = request, matches.isEmpty else {
            throw EvaChecklistFailure.changed
        }
        guard !current.task.isComplete, reviewed.task == current.task, reviewed.steps == current.steps else {
            return .changed(current)
        }
        let title = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw EvaChecklistFailure.invalidTitle }
        let parent = current.task
        let create = CreateTaskDefinitionRequest(
            id: approvalID, title: title, projectID: parent.projectID, lifeAreaID: parent.lifeAreaID,
            sectionID: parent.sectionID, parentTaskID: taskID, type: parent.type, energy: parent.energy,
            category: parent.category, context: parent.context, isEveningTask: parent.type == .evening
        )
        let child = NSEntityDescription.insertNewObject(forEntityName: "TaskDefinition", into: context)
        TaskDefinitionMutationApplier.applyCreateRequest(create, to: child)
        child.setValue("eva.step", forKey: "source")
        // Same CloudSync store and same save as the child. No task or draft text
        // is copied into the assistant log. Undo only targets this approval ID.
        let receipt = NSEntityDescription.insertNewObject(forEntityName: "AssistantActionRun", into: context)
        receipt.setValue(approvalID, forKey: "id")
        receipt.setValue(source, forKey: "threadID")
        receipt.setValue(AssistantActionStatus.applied.rawValue, forKey: "status")
        receipt.setValue(create.createdAt, forKey: "createdAt")
        receipt.setValue(create.createdAt, forKey: "confirmedAt")
        receipt.setValue(child.value(forKey: "updatedAt"), forKey: "appliedAt")
        try context.save()
        return .added(try snapshot(), approvalID: approvalID)
    }
}

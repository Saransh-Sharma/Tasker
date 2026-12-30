@preconcurrency import CoreData
import Foundation

/// Reads whole record types as JSON objects.
///
/// It reads the stores rather than the feature repositories because those hide
/// archived trackers and medications, which "everything" includes. Call it on
/// the context's own queue.
struct ExportRecordReader {
    let context: NSManagedObjectContext

    /// The stores that hold `entity`, the device-only one first: health records
    /// can sit in both, and that copy is the current one.
    static func stores(holding entity: String, in coordinator: NSPersistentStoreCoordinator) -> [NSPersistentStore] {
        coordinator.persistentStores
            .filter { store in
                guard let entities = coordinator.managedObjectModel
                    .entities(forConfigurationName: store.configurationName) else { return true }
                return entities.contains { $0.name == entity }
            }
            .sorted { $0.configurationName == "LocalOnly" && $1.configurationName != "LocalOnly" }
    }

    /// Each record once, whatever number of stores hold it.
    func objects(_ section: ExportSection) throws -> [NSManagedObject] {
        guard let coordinator = context.persistentStoreCoordinator,
              let entity = coordinator.managedObjectModel.entitiesByName[section.entityName] else { return [] }
        var seen: Set<UUID> = []
        var found: [NSManagedObject] = []
        for store in Self.stores(holding: section.entityName, in: coordinator) {
            let request = NSFetchRequest<NSManagedObject>(entityName: section.entityName)
            request.affectedStores = [store]
            request.fetchBatchSize = 200
            if section.sourcePrefixes.isEmpty == false {
                request.predicate = NSCompoundPredicate(orPredicateWithSubpredicates: section.sourcePrefixes.map {
                    NSPredicate(format: "source BEGINSWITH %@", $0)
                })
            }
            if section.entityName == "TaskDefinition" { request.predicate = try taskPredicate(inTemplates: section.isTemplateTasks) }
            if entity.attributesByName["createdAt"] != nil {
                request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: true)]
            }
            for object in try context.fetch(request) {
                if entity.attributesByName["id"] != nil, let id = object.value(forKey: "id") as? UUID,
                   seen.insert(id).inserted == false { continue }
                found.append(object)
            }
        }
        return found
    }

    func count(_ entity: String) throws -> Int {
        guard let coordinator = context.persistentStoreCoordinator,
              coordinator.managedObjectModel.entitiesByName[entity] != nil else { return 0 }
        let stores = Self.stores(holding: entity, in: coordinator)
        if stores.count > 1 { return try objects(ExportSection(name: entity, entityName: entity)).count }
        guard let store = stores.first else { return 0 }
        let request = NSFetchRequest<NSManagedObject>(entityName: entity)
        request.affectedStores = [store]
        if entity == "TaskDefinition" { request.predicate = try taskPredicate(inTemplates: false) }
        return try context.count(for: request)
    }

    /// A template's tasks go with the template, never among the person's tasks.
    private func taskPredicate(inTemplates: Bool) throws -> NSPredicate? {
        guard inTemplates else { return try ProjectTemplateTasks.excluding(from: nil, in: context) }
        return NSPredicate(format: "projectID IN %@", try ProjectTemplateTasks.templateIDs(in: context))
    }

    func inventory() throws -> DataInventory {
        DataInventory(
            tasks: try count("TaskDefinition"),
            notes: try count("KnowledgeNote"),
            entries: try DataInventory.entryEntities.reduce(0) { try $0 + count($1) }
        )
    }

    // MARK: Values

    static func fields(of section: ExportSection, in model: NSManagedObjectModel) -> [String] {
        (model.entitiesByName[section.entityName]?.attributesByName.keys.sorted() ?? [])
            .filter { section.leavesOut.contains($0) == false }
    }

    func row(_ object: NSManagedObject, leavingOut: Set<String>) -> [String: Any] {
        var row: [String: Any] = [:]
        for (name, attribute) in object.entity.attributesByName where leavingOut.contains(name) == false {
            guard let value = object.value(forKey: name),
                  let json = Self.json(value, isBoolean: attribute.attributeType == .booleanAttributeType) else { continue }
            row[name] = json
        }
        return row
    }

    /// Nil when JSON has no form for the value.
    static func json(_ value: Any, isBoolean: Bool = false) -> Any? {
        switch value {
        case let text as String: return text
        case let date as Date: return date.formatted(.iso8601)
        case let id as UUID: return id.uuidString
        case let url as URL: return url.absoluteString
        case let data as Data:
            // Stored settings are JSON already; anything else stays as bytes.
            if let decoded = try? JSONSerialization.jsonObject(with: data) { return decoded }
            return data.base64EncodedString()
        case let number as NSNumber:
            if isBoolean { return number.boolValue }
            return number.doubleValue.isFinite ? number : nil
        case let list as [Any]: return list.compactMap { json($0) }
        case let set as NSSet: return set.allObjects.compactMap { json($0) }
        default: return nil
        }
    }
}

/// Keeps the names of sensitive trackers out of an export.
///
/// The entries stay, under "Private tracker 1". The name, unit, choices and
/// notes go, and so does the name where a routine step or a goal repeats it.
struct SensitiveTrackerNames {
    private var labels: [UUID: String] = [:]
    private var titles: [String: String] = [:]

    static let none = SensitiveTrackerNames()

    init() {}

    init(trackers: [NSManagedObject]) {
        for tracker in trackers {
            // Not marked is treated as sensitive everywhere else too.
            let privacy = (tracker.value(forKey: "privacyClassRaw") as? String).flatMap(TrackerPrivacyClass.init(rawValue:))
            guard privacy ?? .sensitive == .sensitive, let id = tracker.value(forKey: "id") as? UUID else { continue }
            let label = DataControlCopy.privateTracker(labels.count + 1)
            labels[id] = label
            let title = Self.folded(tracker.value(forKey: "title") as? String ?? "")
            if title.isEmpty == false { titles[title] = label }
        }
    }

    func cleaned(_ row: [String: Any], in section: ExportSection, of kind: ExportKind) -> [String: Any] {
        guard labels.isEmpty == false else { return row }
        switch (kind, section.entityName) {
        case (.trackers, "TrackerDefinition"):
            guard let label = label(of: row["id"]) else { return row }
            var row = row
            row["title"] = label
            row["unitLabel"] = nil
            row["choiceOptionsData"] = nil
            return row
        case (.trackers, "TrackerEntry"):
            guard label(of: row["trackerID"]) != nil else { return row }
            var row = row
            row["note"] = nil
            row["valueData"] = row["valueData"].map(Self.withoutWords)
            return row
        case (.routines, _), (.goals, _):
            return row.mapValues(renamed)
        default:
            return row
        }
    }

    private func label(of id: Any?) -> String? {
        (id as? String).flatMap(UUID.init(uuidString:)).flatMap { labels[$0] }
    }

    private func renamed(_ value: Any) -> Any {
        switch value {
        case let text as String: titles[Self.folded(text)] ?? text
        case let list as [Any]: list.map(renamed)
        case let object as [String: Any]: object.mapValues(renamed)
        default: value
        }
    }

    /// A choice, a text answer or a unit can say what the tracker is.
    private static func withoutWords(_ value: Any) -> Any {
        switch value {
        case is String: ""
        case let list as [Any]: list.map(withoutWords)
        case let object as [String: Any]: object.mapValues(withoutWords)
        default: value
        }
    }

    private static func folded(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

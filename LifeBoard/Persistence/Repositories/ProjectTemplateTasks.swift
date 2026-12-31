import CoreData
import Foundation

/// The tasks inside a saved project template. They are kept to be copied, not
/// done, so no list, count, search or suggestion may show them.
///
/// A template is an archived project whose `templateID` is its own id.
public enum ProjectTemplateTasks {
    public static func templateIDs(in context: NSManagedObjectContext) throws -> [UUID] {
        guard let entity = NSEntityDescription.entity(forEntityName: "Project", in: context),
              entity.attributesByName["templateID"] != nil else { return [] }
        let request = NSFetchRequest<NSManagedObject>(entityName: "Project")
        request.predicate = NSPredicate(format: "isArchived == YES AND templateID != nil")
        return try context.fetch(request).compactMap { project in
            guard let id = project.value(forKey: "id") as? UUID,
                  project.value(forKey: "templateID") as? UUID == id else { return nil }
            return id
        }
    }

    /// `predicate` without template tasks. A task with no project stays.
    public static func excluding(from predicate: NSPredicate?, in context: NSManagedObjectContext) throws -> NSPredicate? {
        let templates = try templateIDs(in: context)
        guard templates.isEmpty == false else { return predicate }
        let outside = NSPredicate(format: "projectID == nil OR NOT (projectID IN %@)", templates)
        return NSCompoundPredicate(andPredicateWithSubpredicates: [predicate, outside].compactMap { $0 })
    }

    /// `predicate` within one template, or without any template's tasks.
    public static func scoping(
        _ predicate: NSPredicate,
        toTemplate templateID: UUID?,
        in context: NSManagedObjectContext
    ) throws -> NSPredicate? {
        guard let templateID else { return try excluding(from: predicate, in: context) }
        let inside = NSPredicate(format: "projectID == %@", templateID as CVarArg)
        return NSCompoundPredicate(andPredicateWithSubpredicates: [predicate, inside])
    }
}

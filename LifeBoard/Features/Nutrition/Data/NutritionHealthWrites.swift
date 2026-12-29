import CoreData
import Foundation

/// A meal's macros as Apple Health writes.
enum NutritionHealthWrites {
    private static let roles: [(field: NutritionField, metric: HealthMetric, role: String)] = [
        (.calories, .dietaryEnergy, "calories"),
        (.protein, .dietaryProtein, "protein"),
        (.carbohydrate, .dietaryCarbohydrates, "carbohydrates"),
        (.fat, .dietaryFat, "fat")
    ]

    /// Unknown values are not written. An edit that blanks a value takes back
    /// the sample written for it.
    static func enqueue(_ entry: NutritionLogEntry, isNew: Bool, in context: NSManagedObjectContext) throws {
        let macros = entry.resolvedMacrosSnapshot
        let known = roles.compactMap { item in
            macros.value(item.field).map { value in
                HealthWritePayload(
                    localID: entry.id, metric: item.metric, role: item.role,
                    value: value, startDate: entry.loggedAt
                )
            }
        }
        try HealthOutboxCoreDataWriter.enqueue(payloads: known, kind: .update, in: context)
        guard isNew == false else { return }
        let blanked = roles.filter { macros.value($0.field) == nil }.map { item in
            HealthWritePayload(localID: entry.id, metric: item.metric, role: item.role, startDate: entry.loggedAt)
        }
        try HealthOutboxCoreDataWriter.enqueue(payloads: blanked, kind: .delete, in: context)
    }
}

import CloudKit
@preconcurrency import CoreData
import Foundation

/// The records iCloud holds for this app, as `CloudCopyEraser` needs them.
protocol CloudRecordZone: Sendable {
    /// Every record still there.
    func remaining() async throws -> [CKRecord.ID]
    func delete(_ records: [CKRecord.ID]) async throws
}

/// Empties the synced store and then the copy in iCloud.
///
/// The records are deleted, not the zone. A deleted record reaches every other
/// device as a deletion. A deleted zone may not: a device that still has its
/// own copy can treat the missing zone as a fault and send everything back.
///
/// Deleting the store file alone would do worse, since the next launch would
/// bring it all back. So the rows go first, Core Data sends the deletions, and
/// this waits until iCloud itself says nothing is left.
struct CloudCopyEraser: Sendable {
    struct StillThere: WipeLeftover, Equatable {
        let left: Int
    }

    let container: NSPersistentContainer
    let zone: any CloudRecordZone
    /// How often to look, and how many looks Core Data gets to send the
    /// deletions before what remains is deleted directly. What remains then is
    /// usually something this device never received.
    var looks = 45
    var looksBeforeDeleting = 5
    var pause: @Sendable () async throws -> Void = { try await Task.sleep(for: .seconds(2)) }

    func erase() async throws {
        // Asked first, so that being offline deletes nothing here.
        var left = try await zone.remaining().count
        try await Self.deleteSyncedRows(in: container)
        for look in 1...max(1, looks) {
            let records = try await zone.remaining()
            if records.isEmpty { return }
            left = records.count
            if look > looksBeforeDeleting { try await zone.delete(records) }
            try await pause()
        }
        // The last round may have deleted what the last look found.
        if try await zone.remaining().isEmpty { return }
        throw StillThere(left: left)
    }

    /// Deletes one object at a time, as the health records' own iCloud cleanup
    /// does, so Core Data records each deletion and sends it.
    static func deleteSyncedRows(in container: NSPersistentContainer) async throws {
        let context = container.newBackgroundContext()
        context.transactionAuthor = "DeleteEverything"
        context.undoManager = nil
        context.mergePolicy = NSMergePolicy(merge: .mergeByPropertyObjectTrumpMergePolicyType)
        try await context.perform {
            guard let coordinator = context.persistentStoreCoordinator,
                  let store = coordinator.persistentStores.first(where: { $0.configurationName == "CloudSync" })
            else { return }
            let entities = coordinator.managedObjectModel.entities(forConfigurationName: "CloudSync") ?? []
            for name in entities.compactMap(\.name) {
                let request = NSFetchRequest<NSManagedObject>(entityName: name)
                request.affectedStores = [store]
                request.includesPropertyValues = false
                request.fetchLimit = 400
                while true {
                    let objects = try context.fetch(request)
                    if objects.isEmpty { break }
                    objects.forEach(context.delete)
                    try context.save()
                    context.reset()
                }
            }
        }
    }
}

/// The private-database zone Core Data mirrors into.
struct MirroredCloudZone: CloudRecordZone {
    let containerIdentifier: String

    private var zoneID: CKRecordZone.ID {
        CKRecordZone.ID(zoneName: "com.apple.coredata.cloudkit.zone", ownerName: CKCurrentUserDefaultName)
    }

    private var database: CKDatabase { CKContainer(identifier: containerIdentifier).privateCloudDatabase }

    func isReachable() async -> Bool {
        (try? await CKContainer(identifier: containerIdentifier).accountStatus()) == .available
    }

    func remaining() async throws -> [CKRecord.ID] {
        var found: Set<CKRecord.ID> = []
        var token: CKServerChangeToken?
        var hasMore = true
        while hasMore {
            try Task.checkCancellation()
            do {
                let page = try await database.recordZoneChanges(inZoneWith: zoneID, since: token, desiredKeys: [])
                found.formUnion(page.modificationResultsByID.keys)
                found.subtract(page.deletions.map(\.recordID))
                token = page.changeToken
                hasMore = page.moreComing
            } catch let error as CKError where [CKError.Code.zoneNotFound, .userDeletedZone, .unknownItem].contains(error.code) {
                // Never synced, or already removed in iCloud settings.
                return []
            }
        }
        return Array(found)
    }

    func delete(_ records: [CKRecord.ID]) async throws {
        for start in stride(from: 0, to: records.count, by: 200) {
            let batch = Array(records[start..<min(start + 200, records.count)])
            let result = try await database.modifyRecords(saving: [], deleting: batch, atomically: false)
            for case .failure(let error) in result.deleteResults.values {
                if let error = error as? CKError, error.code == .unknownItem { continue }
                throw error
            }
        }
    }
}

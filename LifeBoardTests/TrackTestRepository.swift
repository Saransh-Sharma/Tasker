@preconcurrency import CoreData
import XCTest
@testable import LifeBoard

/// An in-memory Track repository whose health records are open for writing.
enum TrackTestRepository {
    static func make() async throws -> CoreDataLifeBoardPhaseIIRepository {
        try await makePair().phaseII
    }

    /// Both Track repositories over one store.
    static func makePair() async throws -> (
        track: CoreDataTrackFoundationRepository, phaseII: CoreDataLifeBoardPhaseIIRepository
    ) {
        let container = try await makeContainer()
        return (CoreDataTrackFoundationRepository(container: container), CoreDataLifeBoardPhaseIIRepository(container: container))
    }

    /// The store itself, for tests that also read the Apple Health queue.
    static func makeContainer() async throws -> NSPersistentContainer {
        let model = try XCTUnwrap(NSManagedObjectModel(
            contentsOf: try PersistenceTestModel.url().appendingPathComponent("TaskModelV3_BehaviorFlagship.mom")
        ))
        let container = NSPersistentContainer(name: "Track-\(UUID().uuidString)", managedObjectModel: model)
        container.persistentStoreDescriptions = ["CloudSync", "LocalOnly"].map { configuration in
            let store = NSPersistentStoreDescription()
            store.type = NSInMemoryStoreType
            store.configuration = configuration
            store.url = URL(fileURLWithPath: "/dev/null/\(configuration)-\(UUID().uuidString)")
            store.shouldAddStoreAsynchronously = false
            return store
        }
        var failure: (any Error)?
        container.loadPersistentStores { _, error in failure = failure ?? error }
        if let failure { throw failure }

        let local = try XCTUnwrap(container.persistentStoreCoordinator.persistentStores.first {
            $0.configurationName == "LocalOnly"
        })
        let context = container.newBackgroundContext()
        try await context.perform {
            let checkpoint = NSEntityDescription.insertNewObject(forEntityName: "HealthMigrationCheckpoint", into: context)
            context.assign(checkpoint, to: local)
            checkpoint.setValue("overall", forKey: "id")
            checkpoint.setValue("validated", forKey: "phaseRaw")
            checkpoint.setValue(Date(), forKey: "completedAt")
            checkpoint.setValue(Date(), forKey: "updatedAt")
            try context.save()
        }
        return container
    }

    /// Correction receipts in their own folder, so tests never share them.
    static func makeReceipts() -> LocalTrackCorrectionReceiptRepository {
        LocalTrackCorrectionReceiptRepository(
            rootURL: FileManager.default.temporaryDirectory.appendingPathComponent("TrackReceipts-\(UUID().uuidString)")
        )
    }
}

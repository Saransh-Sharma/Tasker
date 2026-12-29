@preconcurrency import CoreData
import XCTest
@testable import LifeBoard

@MainActor
final class WaterLogTests: XCTestCase {
    private var readFlag = false
    private var writeFlag = false

    override func setUp() async throws {
        readFlag = V2FeatureFlags.healthIntegrationsV1Enabled
        writeFlag = V2FeatureFlags.healthWriteBackV1Enabled
        V2FeatureFlags.healthIntegrationsV1Enabled = true
        V2FeatureFlags.healthWriteBackV1Enabled = true
    }

    override func tearDown() async throws {
        V2FeatureFlags.healthIntegrationsV1Enabled = readFlag
        V2FeatureFlags.healthWriteBackV1Enabled = writeFlag
    }

    func testLastAmountLeadsAndUndoRemovesTheHealthCopy() async throws {
        let container = try await TrackTestRepository.makeContainer()
        let ledger = CoreDataHealthSyncLedger(container: container)
        try await ledger.writePreference(domain: .hydration, enabled: true, optedInAt: Date())
        let store = try makeStore(CoreDataTrackFoundationRepository(container: container))
        await store.load()
        XCTAssertEqual(store.buttonAmounts, [250, 500, 750])

        let added = await store.add(330, in: .milliliters)
        let log = try XCTUnwrap(added)
        XCTAssertEqual(store.buttonAmounts, [330, 250, 500], "The last amount leads")

        // The copy reaches Apple Health.
        let gateway = WaterHealthGateway()
        let sync = HealthSyncService(
            gateway: gateway, ledger: ledger,
            projections: CoreDataHealthProjectionRepository(container: container),
            featureFlags: { (read: true, write: true) }
        )
        try await sync.processOutbox()
        let written = gateway.saved
        XCTAssertEqual(written.count, 1)

        await store.undo()
        try await sync.processOutbox()
        XCTAssertEqual(gateway.deleted, written)
        XCTAssertTrue(store.todayLogs.isEmpty)
        let copies = try await ledger.correspondences(localID: log.id, metric: .water)
        XCTAssertTrue(copies.isEmpty)
    }

    /// A write still waiting for Health must not run after the Undo.
    func testUndoCancelsACopyNotWrittenYet() async throws {
        let container = try await TrackTestRepository.makeContainer()
        let ledger = CoreDataHealthSyncLedger(container: container)
        try await ledger.writePreference(domain: .hydration, enabled: true, optedInAt: Date())
        let store = try makeStore(CoreDataTrackFoundationRepository(container: container))
        await store.add(250, in: .milliliters)
        await store.undo()

        let later = Date().addingTimeInterval(86_400)
        let waiting = try await ledger.pendingOperations(now: later, limit: 64)
        XCTAssertFalse(waiting.contains { $0.kind != .delete })
    }

    func testUndoSurvivesTheReceiptClosing() async throws {
        let store = try makeStore(try await TrackTestRepository.makePair().track)
        await store.add(500, in: .milliliters)
        await store.add(250, in: .milliliters)
        store.clearReceipt()
        await store.undo()
        XCTAssertEqual(store.totalMilliliters, 500)
    }

    func testAButtonLogsExactlyWhatItSays() {
        let glass = HydrationLog(amount: 250, unit: .milliliters)
        XCTAssertEqual(WaterAmounts.buttons(last: glass, in: .fluidOunces), [8, 16, 24])
        let bottle = HydrationLog(amount: 500, unit: .milliliters)
        XCTAssertEqual(WaterAmounts.buttons(last: bottle, in: .fluidOunces), [17, 8, 16])
        XCTAssertEqual(WaterAmounts.buttons(last: bottle, in: .milliliters), [500, 250, 750])
    }

    func testWhatHealthImportedIsNotRepeated() {
        let mine = HydrationLog(amount: 300, unit: .milliliters, timestamp: Date().addingTimeInterval(-600))
        let imported = HydrationLog(amount: 90, unit: .milliliters, source: .healthKit)
        XCTAssertEqual(WaterAmounts.last(in: [imported, mine])?.id, mine.id)
    }

    private func makeStore(_ repository: any TrackFoundationRepository) throws -> WaterLogStore {
        let suite = "WaterLogTests-\(UUID().uuidString)"
        return WaterLogStore(repository: repository, defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
    }
}

private final class WaterHealthGateway: HealthKitGatewayProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var savedIDs: [UUID] = []
    private var deletedIDs: [UUID] = []
    var saved: [UUID] { lock.withLock { savedIDs } }
    var deleted: [UUID] { lock.withLock { deletedIDs } }

    var isHealthDataAvailable: Bool { true }
    func requestAuthorization(writeDomains: Set<HealthDomain>) async throws {}
    func writeAuthorization(for metric: HealthMetric) async -> HealthWriteAuthorization { .authorized }
    func anchoredChanges(metric: HealthMetric, anchorData: Data?) async throws -> HealthAnchoredChanges {
        .init(samples: [], deletedObjectIDs: [], newAnchorData: anchorData)
    }
    func aggregate(metric: HealthMetric, from start: Date, to end: Date) async throws -> HealthAggregateValue {
        .init(metric: metric, value: 0, start: start, end: end)
    }
    func save(_ payload: HealthWritePayload, syncVersion: Int64) async throws -> [HealthSavedObject] {
        let id = UUID()
        lock.withLock { savedIDs.append(id) }
        return [.init(role: payload.role, uuid: id)]
    }
    func deleteObject(uuid: UUID, metric: HealthMetric) async throws {
        lock.withLock { deletedIDs.append(uuid) }
    }
    func installObserver(metric: HealthMetric, update: @escaping @Sendable (@escaping () -> Void) -> Void) {}
    func enableBackgroundDelivery(for metric: HealthMetric) async throws {}
}

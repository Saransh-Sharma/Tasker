@preconcurrency import CoreData
import CoreSpotlight
import Foundation
import SwiftData
import UserNotifications
import WidgetKit
#if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
import ActivityKit
#endif

/// The app's own stores and accounts, as the two screens use them.
///
/// Tests never call `live()`: they build the parts over folders of their own.
@MainActor
struct DataControlSource {
    struct Surroundings: Sendable, Equatable {
        var inventory: DataInventory
        var cloud: CloudCopyState
        var hasEvaAccount: Bool
    }

    let archiver: ExportArchiver
    let survey: @MainActor () async throws -> Surroundings
    /// The steps for what `survey` found, in order.
    let steps: @MainActor (Surroundings) -> [WipeStep]

    /// `isSyncedStoreOpen` is false when the app could only open the store that
    /// never syncs.
    static func live(container: NSPersistentContainer, isSyncedStoreOpen: Bool) -> DataControlSource {
        let files = FileManager.default
        let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? files.temporaryDirectory
        // The store says which iCloud container it mirrors to, if any.
        let zone = container.persistentStoreDescriptions
            .compactMap { $0.cloudKitContainerOptions?.containerIdentifier }.first
            .map(MirroredCloudZone.init(containerIdentifier:))
        return DataControlSource(
            archiver: ExportArchiver(
                container: container,
                workspace: files.temporaryDirectory.appendingPathComponent("LifeBoardExport", isDirectory: true),
                recordings: support.appendingPathComponent("LifeBoardJournalAudio", isDirectory: true),
                settings: {
                    ExportSettings.rows(
                        standard: .standard, shared: UserDefaults(suiteName: AppGroupConstants.suiteName) ?? .standard
                    )
                }
            ),
            survey: {
                let context = container.newBackgroundContext()
                let inventory = try await context.perform { try ExportRecordReader(context: context).inventory() }
                var cloud = CloudCopyState.off
                if isSyncedStoreOpen == false {
                    // The synced store did not open, so its copy is out of reach.
                    cloud = .unreachable
                } else if let zone {
                    cloud = await zone.isReachable() ? .synced : .unreachable
                }
                // The stored session decides, not the account on screen, which
                // may not have loaded yet. Deleting needs it loaded.
                let account = EvaCloudAccountState.shared
                let hasEvaAccount = try await account.transport.sessionStore.load() != nil
                if hasEvaAccount, account.isAuthenticated == false { await account.refresh() }
                return Surroundings(inventory: inventory, cloud: cloud, hasEvaAccount: hasEvaAccount)
            },
            steps: { found in
                var steps: [WipeStep] = []
                if found.hasEvaAccount {
                    steps.append(WipeStep(id: .evaAccount) { _ in
                        try await EvaCloudAccountState.shared.deleteCloudAccount()
                    })
                }
                if found.cloud == .synced, let zone {
                    steps.append(WipeStep(id: .iCloud) { _ in
                        try await CloudCopyEraser(container: container, zone: zone).erase()
                    })
                }
                return steps + LiveWipe.deviceSteps(container)
            }
        )
    }
}

/// The steps for this device.
enum LiveWipe {
    enum Failure: Error { case chatsUnavailable }

    static func deviceSteps(_ container: NSPersistentContainer) -> [WipeStep] {
        [
            WipeStep(id: .chats) { _ in try await deleteChats() },
            WipeStep(id: .records) { context in
                let keepsSynced = context.skipped.contains(.iCloud)
                // What stays behind for iCloud must hold no records.
                if keepsSynced { try await CloudCopyEraser.deleteSyncedRows(in: container) }
                try StoreFileEraser.erase(container, keepsSynced: keepsSynced)
            },
            WipeStep(id: .reminders) { _ in try await clearSystemSurfaces() },
            WipeStep(id: .files) { context in try await clearFiles(keepsSyncedStore: context.skipped.contains(.iCloud)) },
            WipeStep(id: .signIns) { _ in try await endSignIns() },
            WipeStep(id: .settings) { _ in PreferenceEraser.erase(domains: PreferenceEraser.liveDomains()) }
        ]
    }

    @MainActor
    private static func deleteChats() async throws {
        guard let chats = await LLMDataController.load() else { throw Failure.chatsUnavailable }
        let context = chats.mainContext
        for thread in try context.fetch(FetchDescriptor<Thread>()) {
            await ThreadContextAttachmentStore.shared.clear(threadID: thread.id)
        }
        try context.delete(model: Thread.self)
        try context.delete(model: Message.self)
        try context.save()
    }

    private static func clearSystemSurfaces() async throws {
        let notifications = UNUserNotificationCenter.current()
        notifications.removeAllPendingNotificationRequests()
        notifications.removeAllDeliveredNotifications()
        // The alarm carries its session's id, which goes with the settings.
        if let session = FocusEndAlarmChoice.sessionID() { await FocusAlarmSystem.scheduler.cancel(id: session) }
        try? await notifications.setBadgeCount(0)
        #if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
        for activity in Activity<FocusActivityAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
        for activity in Activity<FastingActivityAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
        for activity in Activity<RoutineActivityAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
        #endif
        try await CSSearchableIndex.default().deleteAllSearchableItems()
    }

    static func clearFiles(keepsSyncedStore: Bool) async throws {
        await forgetWhatIsInMemory()
        try DeviceFolders.sweep(DeviceFolders.live(keepsSyncedStore: keepsSyncedStore))
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// These write their files again from memory unless they are emptied first.
    @MainActor
    private static func forgetWhatIsInMemory() {
        RetentionPilot.shared.revoke()
        JournalTrash.eraseLocalCopies()
        // Takes the lock the share extension takes, so a capture being filed
        // now is not written back after the sweep.
        _ = PendingCaptureInbox.clear()
        DurableReceiptStore.shared.purgeExpired()
        for source in DurableReceiptSource.allCases {
            while let receipt = DurableReceiptStore.shared.latest(for: source) {
                DurableReceiptStore.shared.remove(receipt.id)
            }
        }
        TaskSemanticRetrievalService.shared.releaseInMemoryResources()
    }

    @MainActor
    private static func endSignIns() async throws {
        // Reached signed in only when the person went on without deleting the
        // account; then this device still signs out of it.
        if EvaCloudAccountState.shared.isAuthenticated { await EvaCloudAccountState.shared.deactivateCloud() }
        try EvaInstallationIdentity.reset()
        try KeychainEraser.erase()
    }
}

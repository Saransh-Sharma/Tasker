import Foundation

/// What is about to go, counted from the stores.
struct DataInventory: Sendable, Equatable {
    var tasks = 0
    var notes = 0
    /// Everything logged: journal entries, tracker entries, check-ins, doses,
    /// water, fasts, sleep, meals, weight and workouts.
    var entries = 0

    static let entryEntities = [
        "JournalBlock", "TrackerEntry", "MoodEnergyCheckIn", "MedicationEvent", "HydrationLog",
        "FastingSession", "SleepNote", "SleepContextRecord", "NutritionLogEntry",
        "BodyMetricSample", "WorkoutRecord"
    ]
}

/// The copy in iCloud, as this device can reach it now.
enum CloudCopyState: Sendable, Equatable {
    /// This app does not sync here.
    case off
    case synced
    /// It syncs, but iCloud cannot be reached from here: signed out,
    /// restricted, or the synced store did not open.
    case unreachable
}

/// Removed in this order. The first two need the network and leave everything
/// else alone when they do not finish.
enum WipeStepID: String, CaseIterable, Sendable {
    case evaAccount, iCloud, chats, records, reminders, files, signIns, settings

    /// A person can go on without these; the rest is this device.
    var canBeSkipped: Bool { self == .evaAccount || self == .iCloud }
}

struct WipeContext: Sendable, Equatable {
    /// Steps the person chose to go on without.
    var skipped: Set<WipeStepID> = []
}

struct WipeStep: Sendable {
    let id: WipeStepID
    let run: @Sendable (WipeContext) async throws -> Void
}

/// An error that knows how many things would not go.
protocol WipeLeftover: Error {
    var left: Int { get }
}

/// What went and what did not. Never empty-handed: a step that did not run is
/// listed as not removed.
struct WipeReport: Sendable, Equatable {
    var removed: [WipeStepID] = []
    var notRemoved: [WipeStepID] = []
    /// How many things a step could not remove, when it knows.
    var left: [WipeStepID: Int] = [:]

    var isComplete: Bool { notRemoved.isEmpty }
}

/// The one confirmation, and the only maker of a `DeletionPermit`.
struct DeletionConfirmation: Sendable {
    static let holdsFor: TimeInterval = 3

    let openedAt: Date

    func secondsLeft(at now: Date) -> Int {
        max(0, Int((Self.holdsFor - now.timeIntervalSince(openedAt)).rounded(.up)))
    }

    /// Nil until the three seconds are over and, when the journal lock is on,
    /// until the person has proved it is their device.
    func permit(at now: Date, needsAuthentication: Bool, isAuthenticated: Bool) -> DeletionPermit? {
        guard now.timeIntervalSince(openedAt) >= Self.holdsFor else { return nil }
        guard needsAuthentication == false || isAuthenticated else { return nil }
        return DeletionPermit()
    }
}

/// Needed to delete anything, so no other path in the app can start it.
struct DeletionPermit: Sendable {
    fileprivate init() {}
}

/// Runs the steps and reports every one of them.
enum DataEraser {
    static func run(
        _ steps: [WipeStep],
        permit _: DeletionPermit,
        alreadyRemoved: Set<WipeStepID> = [],
        skipping skipped: Set<WipeStepID> = [],
        onStart: @MainActor @Sendable (WipeStepID) -> Void = { _ in }
    ) async -> WipeReport {
        var report = WipeReport()
        let context = WipeContext(skipped: skipped)
        var hasStopped = false
        for step in steps {
            if alreadyRemoved.contains(step.id) {
                report.removed.append(step.id)
                continue
            }
            guard hasStopped == false, skipped.contains(step.id) == false else {
                report.notRemoved.append(step.id)
                continue
            }
            await onStart(step.id)
            do {
                try await step.run(context)
                report.removed.append(step.id)
            } catch {
                logWarning(
                    event: "delete_everything_step_unfinished",
                    message: "A delete-everything step did not finish",
                    fields: ["step": step.id.rawValue]
                )
                report.notRemoved.append(step.id)
                report.left[step.id] = (error as? any WipeLeftover)?.left
                // The network steps come first so that nothing else is gone
                // when one of them cannot finish.
                hasStopped = step.id.canBeSkipped
            }
        }
        return report
    }
}

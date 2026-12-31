import Foundation
import LifeBoardDomain

/// The streak recount, as far as its callers need to know it.
public protocol HabitStreakRecounting: Sendable {
    func execute(
        habitIDs: [UUID]?,
        referenceDate: Date,
        completion: @escaping @Sendable (Result<[HabitDefinitionRecord], Error>) -> Void
    )
}

extension RecomputeHabitStreaksUseCase: HabitStreakRecounting {}

/// Recounts streaks when "Week starts on" changes, because weekly goals are
/// counted in those weeks.
///
/// Watches the stored preference rather than one screen: Settings and
/// onboarding both write it.
public actor HabitWeekStartRecounter {
    public static let shared = HabitWeekStartRecounter()

    private let store: WorkspacePreferencesStore
    private var recompute: (any HabitStreakRecounting)?
    /// The week start the stored streaks were last counted with.
    private var counted: Weekday?
    private var isCounting = false
    private var observer: NSObjectProtocol?

    public init(store: WorkspacePreferencesStore = .shared) {
        self.store = store
    }

    public func install(recompute: any HabitStreakRecounting) {
        self.recompute = recompute
        if counted == nil { counted = store.load().weekStartsOn }
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: WorkspacePreferencesStore.didChangeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            // Read later, not here: the store posts while it holds its lock.
            Task { await self?.recountIfNeeded() }
        }
    }

    /// One recount per change. A change made during a recount is picked up by
    /// the same pass, so two never race to store different answers.
    public func recountIfNeeded() async {
        guard let recompute, isCounting == false else { return }
        isCounting = true
        defer { isCounting = false }
        while true {
            let chosen = store.load().weekStartsOn
            guard chosen != counted else { return }
            counted = chosen
            let result: Result<[HabitDefinitionRecord], Error> = await withCheckedContinuation { continuation in
                recompute.execute(habitIDs: nil, referenceDate: Date()) { continuation.resume(returning: $0) }
            }
            if case .failure(let error) = result {
                logWarning(
                    event: "habit_week_start_recount_failed",
                    message: "Could not recount streaks after the week start changed",
                    fields: ["error": error.localizedDescription]
                )
            }
            // Even with the same streaks, "2 of 3 this week" may now read
            // differently, so open screens reload.
            TaskNotificationDispatcher.postOnMain(name: .homeHabitMutation, object: nil)
        }
    }
}

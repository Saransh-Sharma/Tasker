import Foundation
import LifeBoardContracts

extension BehaviorOccurrenceActionCommand {
    /// Whether a log made on the Watch still changes anything here.
    ///
    /// A Watch out of reach delivers its taps late, sometimes the next day. The
    /// habit was done when it was tapped, so a late log is kept; only one this
    /// phone already shows as settled is not worth applying.
    func isWorthApplying(given occurrences: [BehaviorOccurrenceSurfaceSnapshot]) -> Bool {
        occurrences.contains {
            $0.occurrenceID == occurrenceID && $0.behaviorID == behaviorID
                && ($0.result == .completed || $0.result == .skipped)
        } == false
    }
}

extension ResolveHabitOccurrenceUseCase {
    /// A log queued by a widget. `completion` says whether it is settled; one
    /// that could not be saved yet stays queued for the next time.
    func apply(
        widgetCommand command: BehaviorOccurrenceActionCommand,
        otherBehavior: ResolveOccurrenceUseCase,
        amounts: LogHabitAmountUseCase? = nil,
        completion: @escaping @Sendable (Bool) -> Void
    ) {
        execute(watchCommand: command, amounts: amounts) { result in
            guard case .failure(let error) = result else {
                completion(true)
                return
            }
            switch error as? HabitRuntimeError {
            case .habitNotFound?:
                guard command.origin == nil else { completion(true); return }
                // Trackers share this command and have no streak to recount.
                otherBehavior.execute(
                    id: command.occurrenceID,
                    resolution: command.action == .complete ? .completed : .skipped
                ) { result in
                    if case .success = result { completion(true) } else { completion(command.expiresAt <= Date()) }
                }
            case .occurrenceNotFound?, .scheduleTemplateNotFound?:
                completion(true)
            default:
                completion(false)
            }
        }
    }
}

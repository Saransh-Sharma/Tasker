import Combine
import SwiftUI

/// Says that a log or a finished task was saved, from any screen.
///
/// Track and Insights read once per visit, so a habit logged beside History,
/// or while Insights was kept in another tab, stayed out of both.
enum RecordedLogChanges {
    static let names: [Notification.Name] = [
        .homeHabitMutation, .homeTaskMutation, .foundationDomainMaintenanceCommitted
    ]

    static func publisher(center: NotificationCenter = .default) -> AnyPublisher<Void, Never> {
        Publishers.MergeMany(names.map { center.publisher(for: $0) })
            .map { _ in () }
            .receive(on: RunLoop.main)
            .eraseToAnyPublisher()
    }
}

extension View {
    /// Runs `changed` after each saved habit, task or care log. It runs on a
    /// hidden screen too, so that screen can read again when it comes back.
    func onRecordedLogs(
        in repository: any TrackFoundationRepository,
        changed: @escaping @MainActor () -> Void
    ) -> some View {
        modifier(RecordedLogReload(repository: repository, changed: changed))
    }
}

private struct RecordedLogReload: ViewModifier {
    let repository: any TrackFoundationRepository
    let changed: @MainActor () -> Void
    @State private var changes = RecordedLogChanges.publisher()

    func body(content: Content) -> some View {
        content
            .onReceive(changes) { _ in changed() }
            .task {
                // Water and mood save without a notification; the store's
                // ledger reports them.
                guard let ledger = (repository as? CoreDataTrackFoundationRepository)?.sourceRevisions else { return }
                let subscription = ledger.subscribe(recordKinds: [.hydration, .mood])
                defer { subscription.cancel() }
                var isReplay = true
                for await _ in subscription.wakes {
                    guard _Concurrency.Task.isCancelled == false else { return }
                    guard subscription.takePending() != nil else { continue }
                    // The first event is the state at subscribing, not a change.
                    if isReplay { isReplay = false } else { changed() }
                }
            }
    }
}

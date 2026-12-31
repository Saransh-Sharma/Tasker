import Foundation

private final class MaintainOccurrencesErrorRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var firstError: Error?

    func record(_ error: Error) {
        lock.lock()
        if firstError == nil {
            firstError = error
        }
        lock.unlock()
    }

    func error() -> Error? {
        lock.lock()
        let firstError = firstError
        lock.unlock()
        return firstError
    }
}

public final class MaintainOccurrencesUseCase: @unchecked Sendable {
    private let occurrenceRepository: OccurrenceRepositoryProtocol
    private let tombstoneRepository: TombstoneRepositoryProtocol

    /// Initializes a new instance.
    public init(
        occurrenceRepository: OccurrenceRepositoryProtocol,
        tombstoneRepository: TombstoneRepositoryProtocol
    ) {
        self.occurrenceRepository = occurrenceRepository
        self.tombstoneRepository = tombstoneRepository
    }

    /// Executes execute.
    public func execute(completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        let now = Date()
        let pastWindow = Calendar.current.date(byAdding: .day, value: -365, to: now) ?? now
        occurrenceRepository.fetchInRange(start: pastWindow, end: now) { result in
            switch result {
            case .success(let occurrences):
                let staleUnresolved = occurrences.filter {
                    guard $0.state == .pending else { return false }
                    guard let age = Calendar.current.dateComponents([.day], from: $0.scheduledAt, to: now).day else { return false }
                    return age > 30
                }

                let resolvedForPurge = occurrences.filter {
                    // Habit check-ins are the only record of a person's
                    // history. Purging them shortened every streak longer than
                    // the window and synced the loss to their other devices.
                    guard $0.sourceType != .habit else { return false }
                    guard $0.state == .completed || $0.state == .skipped || $0.state == .missed else { return false }
                    guard let age = Calendar.current.dateComponents([.day], from: $0.scheduledAt, to: now).day else { return false }
                    return age > 90
                }

                let group = DispatchGroup()
                let errors = MaintainOccurrencesErrorRecorder()

                for occurrence in staleUnresolved {
                    let resolution = OccurrenceResolutionDefinition(
                        id: UUID(),
                        occurrenceID: occurrence.id,
                        resolutionType: .missed,
                        resolvedAt: now,
                        actor: "system",
                        reason: "Auto-marked missed after 30 days",
                        createdAt: now
                    )
                    group.enter()
                    self.occurrenceRepository.resolve(resolution) { result in
                        if case .failure(let error) = result {
                            errors.record(error)
                        }
                        group.leave()
                    }
                }

                for occurrence in resolvedForPurge {
                    let tombstone = TombstoneDefinition(
                        entityType: "Occurrence",
                        entityID: occurrence.id,
                        deletedAt: now,
                        deletedBy: "system",
                        purgeAfter: Calendar.current.date(byAdding: .day, value: 90, to: now) ?? now
                    )
                    group.enter()
                    self.tombstoneRepository.create(tombstone) { result in
                        if case .failure(let error) = result {
                            errors.record(error)
                        }
                        group.leave()
                    }
                }

                group.notify(queue: .main) {
                    if let firstError = errors.error() {
                        completion(.failure(firstError))
                        return
                    }

                    let purgeIDs = resolvedForPurge.map(\.id)
                    guard purgeIDs.isEmpty == false else {
                        completion(.success(()))
                        return
                    }

                    self.occurrenceRepository.deleteOccurrences(ids: purgeIDs) { deleteResult in
                        completion(deleteResult)
                    }
                }
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }
}

public final class PurgeExpiredTombstonesUseCase: @unchecked Sendable {
    private let tombstoneRepository: TombstoneRepositoryProtocol

    /// Initializes a new instance.
    public init(tombstoneRepository: TombstoneRepositoryProtocol) {
        self.tombstoneRepository = tombstoneRepository
    }

    /// Executes execute.
    public func execute(referenceDate: Date = Date(), completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        tombstoneRepository.fetchExpired(before: referenceDate) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let expired):
                let ids = expired.map(\.id)
                guard ids.isEmpty == false else {
                    completion(.success(()))
                    return
                }
                self.tombstoneRepository.delete(ids: ids, completion: completion)
            }
        }
    }
}

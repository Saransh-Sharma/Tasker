import Foundation

/// Several tasks added in one go, and what one Undo takes back.
public struct TaskBatchCreateReceipt: Identifiable, Equatable, Sendable {
    public let id: UUID
    /// The tasks asked for, in order. Copies of a repeating one are not listed.
    public let taskIDs: [UUID]
}

public enum TaskBatchCreateError: Error, Equatable, Sendable {
    case empty
    /// A task could not be saved, and some of those before it could not be removed.
    case rollbackIncomplete(remaining: Int)
}

extension CreateTaskDefinitionUseCase {
    /// Adds every task or none.
    ///
    /// The repository has no transaction, so a failure removes whatever was
    /// written, repeats included. Nothing is announced until all are stored, so
    /// no screen shows a batch that is then taken back.
    func executeBatch(_ requests: [CreateTaskDefinitionRequest]) async throws -> TaskBatchCreateReceipt {
        guard requests.isEmpty == false else { throw TaskBatchCreateError.empty }
        // Named here, so a rollback can find the copies of a repeating task.
        let named = requests.map { request in
            var request = request
            if request.repeatPattern != nil { request.recurrenceSeriesID = request.recurrenceSeriesID ?? UUID() }
            return request
        }
        var created: [TaskDefinition] = []
        do {
            for request in named { created.append(try await store(request)) }
        } catch {
            try await remove(named)
            throw error
        }
        created.forEach(Self.announce)
        return TaskBatchCreateReceipt(id: UUID(), taskIDs: created.map(\.id))
    }

    /// Deletes every task the batch added, with the copies of repeating ones.
    /// It tries them all, so asking again after a failure finishes the job.
    static func undoBatch(_ receipt: TaskBatchCreateReceipt, using deleteTask: DeleteTaskDefinitionUseCase) async throws {
        var firstError: Error?
        for taskID in receipt.taskIDs {
            let result: Result<Void, Error> = await withCheckedContinuation { continuation in
                deleteTask.execute(taskID: taskID, scope: .series) { continuation.resume(returning: $0) }
            }
            if case .failure(let error) = result, firstError == nil { firstError = error }
        }
        if let firstError { throw firstError }
    }

    private func store(_ request: CreateTaskDefinitionRequest) async throws -> TaskDefinition {
        try await withCheckedThrowingContinuation { continuation in
            persist(request: request, scheduleIsIndependent: true) { continuation.resume(with: $0) }
        }
    }

    private func remove(_ requests: [CreateTaskDefinitionRequest]) async throws {
        let ids = Set(requests.map(\.id))
        let seriesIDs = Set(requests.compactMap(\.recurrenceSeriesID))
        let stored: [TaskDefinition] = try await withCheckedThrowingContinuation { continuation in
            repository.fetchAll(query: nil) { continuation.resume(with: $0) }
        }
        var remaining = 0
        for task in stored where ids.contains(task.id) || task.recurrenceSeriesID.map(seriesIDs.contains) == true {
            let result: Result<Void, Error> = await withCheckedContinuation { continuation in
                repository.delete(id: task.id) { continuation.resume(returning: $0) }
            }
            if case .failure = result { remaining += 1 }
        }
        if remaining > 0 { throw TaskBatchCreateError.rollbackIncomplete(remaining: remaining) }
    }
}

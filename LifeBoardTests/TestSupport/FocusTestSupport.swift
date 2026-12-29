import Foundation
@testable import LifeBoard

/// Focus sessions in memory, run through the real state machine.
actor FocusSessionMemoryRepository: FocusExecutionCoordinator {
    private struct NotFound: Error {}
    private(set) var stored: [UUID: FocusSessionV2] = [:]

    func activeSession() async throws -> FocusSessionV2? {
        stored.values.first { $0.state == .running || $0.state == .paused }
    }

    func session(id: UUID) async throws -> FocusSessionV2? { stored[id] }
    func sessions(since: Date?) async throws -> [FocusSessionV2] { Array(stored.values) }
    func commandReceipts(since: Date?) async throws -> [FocusCommandReceipt] { [] }

    func start(taskID: UUID?, timeBlockID: UUID?, targetDuration: TimeInterval, at: Date) async throws -> FocusSessionV2 {
        let session = FocusSessionV2(taskID: taskID, timeBlockID: timeBlockID, targetDuration: targetDuration, startedAt: at)
        stored[session.id] = session
        return session
    }

    func handle(_ command: FocusSessionCommand) async throws -> FocusSessionV2 {
        guard let session = stored[command.sessionID] else { throw NotFound() }
        let updated = FocusSessionStateMachine.applying(command, to: session)
        stored[updated.id] = updated
        return updated
    }

    func updateReflection(sessionID: UUID, energyAfter: Int?, reflection: String?) async throws -> FocusSessionV2 {
        guard var session = stored[sessionID] else { throw NotFound() }
        session.energyAfter = energyAfter
        session.reflection = reflection
        stored[sessionID] = session
        return session
    }
}

/// Focus commands over the memory repository and a companion file of their own.
struct FocusCommandsFixture {
    let repository = FocusSessionMemoryRepository()
    let commands: FocusSessionCommands
    private let root: URL

    init() {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FocusCommands-\(UUID().uuidString)", isDirectory: true)
        commands = FocusSessionCommands(
            repository: repository,
            companionStore: FocusSessionCompanionStore(rootURL: root)
        )
    }

    func removeFiles() { try? FileManager.default.removeItem(at: root) }
}

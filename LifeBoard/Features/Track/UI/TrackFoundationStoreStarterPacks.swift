import Foundation

/// The records a pack made, as they were when they were read.
private struct StarterPackThings {
    var goals: [GoalDefinition]
    var routines: [RoutineDefinition]
    var habitIDs: Set<UUID>
}

private enum StarterPackError: Error {
    case cannotCreate
}

extension TrackFoundationStore {
    func installedPack(_ pack: StarterPack) -> StarterPackInstallation? {
        starterPackInstallations.first { $0.pack == pack && $0.removedAt == nil }
    }

    /// False again once a goal or routine it made is gone.
    func hasAdded(_ item: StarterPackItem, from pack: StarterPack) -> Bool {
        let ids = starterPackInstallations
            .filter { $0.pack == pack && $0.removedAt == nil }
            .reduce(into: Set<UUID>()) { $0.formUnion($1.createdIDs[item.kind] ?? []) }
        return switch item.kind {
        case .goal: definitions.contains { ids.contains($0.id) }
        case .routine: routines.contains { ids.contains($0.id) && $0.isArchived == false }
        case .habit, .reminder: ids.isEmpty == false
        }
    }

    /// Adds one thing. Returns what to say when it could not.
    @discardableResult
    func addStarterItem(_ item: StarterPackItem, from pack: StarterPack) async -> String? {
        guard hasAdded(item, from: pack) == false else { return nil }
        do {
            let id = try await create(item, from: pack)
            var installation = installedPack(pack) ?? StarterPackInstallation(pack: pack, createdIDs: [:])
            installation.createdIDs[item.kind, default: []].insert(id)
            do { try await repository.saveStarterPackInstallation(installation) } catch {
                // Without its record it could not be removed with the pack.
                await load()
                try? await set(things(in: [item.kind: [id]]), archived: true)
                throw error
            }
            await load()
            Haptic.commit.play()
            SystemSurfaceRefresher.requestRefreshSoon()
            UndoReceipts.track.offer(String(localized: "\(item.title) added")) { [self] in
                await takeBack(id, kind: item.kind, from: pack)
            }
            return nil
        } catch {
            Haptic.fail.play()
            await load()
            let problem = error as NSError
            return problem.domain == "LifeBoard.StarterPack"
                ? problem.localizedDescription
                : String(localized: "Couldn’t add \(item.title). Try again.")
        }
    }

    private func create(_ item: StarterPackItem, from pack: StarterPack) async throws -> UUID {
        switch item.kind {
        case .goal:
            let goal = GoalDefinition(title: item.title, type: .completion)
            try await repository.saveGoal(goal)
            return goal.id
        case .routine:
            let routine = RoutineDefinition(title: item.title, steps: Self.steps(for: pack))
            try await repository.saveRoutine(routine)
            try await repository.saveRoutineSchedule(Self.defaultSchedule(for: pack, routineID: routine.id))
            return routine.id
        case .habit:
            guard let starterPackMutationApplier else { throw StarterPackError.cannotCreate }
            return try await starterPackMutationApplier.createHabit(title: item.title, pack: pack, itemKind: item.kind)
        case .reminder:
            // A reminder is not a habit. No pack offers one; old installs may hold some.
            throw StarterPackError.cannotCreate
        }
    }

    private func takeBack(_ id: UUID, kind: StarterPackItemKind, from pack: StarterPack) async -> Bool {
        await load()
        do {
            try await set(things(in: [kind: [id]]), archived: true)
            if var installation = starterPackInstallations.first(where: {
                $0.pack == pack && $0.createdIDs[kind]?.contains(id) == true
            }) {
                installation.createdIDs[kind]?.remove(id)
                if installation.createdIDs.values.allSatisfy(\.isEmpty) { installation.removedAt = Date() }
                try await repository.saveStarterPackInstallation(installation)
            }
        } catch {
            errorMessage = String(localized: "Couldn’t undo. Try again.")
            return false
        }
        await load()
        SystemSurfaceRefresher.requestRefreshSoon()
        return true
    }

    /// Archives what the pack made. Reversible, so it runs at once with Undo.
    func removeStarterPack(_ installation: StarterPackInstallation) async {
        guard installation.removedAt == nil else { return }
        let made = things(in: installation.createdIDs)
        do {
            try await set(made, archived: true)
            var removed = installation
            removed.removedAt = Date()
            try await repository.saveStarterPackInstallation(removed)
        } catch {
            Haptic.fail.play()
            try? await set(made, archived: false)
            errorMessage = String(localized: "Couldn’t remove pack. Try again.")
            await load()
            return
        }
        await load()
        Haptic.commit.play()
        SystemSurfaceRefresher.requestRefreshSoon()
        UndoReceipts.track.offer(String(localized: "\(StarterPackCopy.title(installation.pack)) archived")) { [self] in
            await restore(made, of: installation)
        }
    }

    private func restore(_ made: StarterPackThings, of installation: StarterPackInstallation) async -> Bool {
        do {
            try await set(made, archived: false)
            try await repository.saveStarterPackInstallation(installation)
        } catch {
            errorMessage = String(localized: "Couldn’t undo. Try again.")
            return false
        }
        await load()
        SystemSurfaceRefresher.requestRefreshSoon()
        return true
    }

    /// Only what is still in use: something archived earlier by hand is not
    /// brought back by undoing the pack's removal.
    private func things(in createdIDs: [StarterPackItemKind: Set<UUID>]) -> StarterPackThings {
        StarterPackThings(
            goals: definitions.filter { createdIDs[.goal]?.contains($0.id) == true },
            routines: routines.filter { createdIDs[.routine]?.contains($0.id) == true && $0.isArchived == false },
            habitIDs: (createdIDs[.habit] ?? []).union(createdIDs[.reminder] ?? [])
        )
    }

    private func set(_ things: StarterPackThings, archived: Bool) async throws {
        for var goal in things.goals {
            goal.isArchived = archived
            goal.updatedAt = Date()
            try await repository.saveGoal(goal)
        }
        for var routine in things.routines {
            routine.isArchived = archived
            routine.updatedAt = Date()
            try await repository.saveRoutine(routine)
        }
        for id in things.habitIDs {
            try await starterPackMutationApplier?.setHabitArchived(id: id, isArchived: archived)
        }
    }

    private static func steps(for pack: StarterPack) -> [RoutineStep] {
        switch pack {
        case .morningFoundation:
            [.init(title: String(localized: "Rate your energy"), kind: .checkIn, ordinal: 0), .init(title: String(localized: "Pick today’s theme"), kind: .choice, ordinal: 1, choices: [String(localized: "Focus"), String(localized: "Care"), String(localized: "Recovery")])]
        case .workdayReset:
            [.init(title: String(localized: "Close distractions"), kind: .instruction, ordinal: 0), .init(title: String(localized: "Slow breathing"), kind: .timer, ordinal: 1, duration: 120)]
        case .lowEnergyRecovery:
            [.init(title: String(localized: "Pick what you need"), kind: .choice, ordinal: 0, choices: [String(localized: "Rest"), String(localized: "Water"), String(localized: "A smaller step")]), .init(title: String(localized: "Do one thing"), kind: .instruction, ordinal: 1)]
        case .medicationSupport:
            [.init(title: String(localized: "Check medications"), kind: .instruction, ordinal: 0), .init(title: String(localized: "Log doses"), kind: .checkIn, ordinal: 1)]
        case .eveningWindDown:
            [.init(title: String(localized: "Close the day"), kind: .instruction, ordinal: 0), .init(title: String(localized: "Quick reflection"), kind: .checkIn, ordinal: 1, isRequired: false, isSkippable: true)]
        }
    }

    private static func defaultSchedule(for pack: StarterPack, routineID: UUID) -> RoutineSchedule {
        let daypart: ResolvedDaypart
        switch pack {
        case .morningFoundation: daypart = .morning
        case .workdayReset, .lowEnergyRecovery, .medicationSupport: daypart = .afternoon
        case .eveningWindDown: daypart = .evening
        }
        return RoutineSchedule(routineID: routineID, weekdays: Set(1...7), daypart: daypart)
    }
}

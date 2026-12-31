import Foundation

// MARK: - Starting and running

extension TrackFoundationStore {
    /// Starts the routine, or asks which version when it has a short one. One
    /// run at a time, so an open run comes back instead.
    func chooseRoutineStart(_ routine: RoutineDefinition) async {
        guard activeRoutineRun == nil else { return reopenRoutine() }
        if routine.shortVersion != nil {
            routineToStart = routine
        } else {
            await startRoutine(routine)
        }
    }

    func startRoutine(_ routine: RoutineDefinition, length: RoutineLength = .full) async {
        guard !isChangingRoutineRun else { return }
        guard activeRoutineRun == nil else { return reopenRoutine() }
        isChangingRoutineRun = true
        defer { isChangingRoutineRun = false }
        let run = routineService.begin(routine.limited(to: length), at: Date())
        do {
            try await repository.saveRoutineRun(run)
            minimizedRoutineRunID = nil
            activeRoutineRun = run
            // A run on its way needs no reminder today, however it ends.
            if hasLoaded {
                let (routines, schedules, runs) = (routines, routineSchedules, [run] + routineRuns)
                Task { await RoutineReminderScheduler.shared.synchronize(routines: routines, schedules: schedules, runs: runs) }
            }
            await RoutineLiveActivityCoordinator.shared.synchronize(run: run)
        } catch {
            activeRoutineRun = nil
            errorMessage = Self.readableFailure(error)
        }
    }

    func saveRoutineSchedule(_ schedule: RoutineSchedule) async {
        do {
            try await repository.saveRoutineSchedule(schedule)
            await load()
        } catch { errorMessage = Self.readableFailure(error) }
    }

    func saveRoutine(
        existing: RoutineDefinition? = nil,
        title: String,
        steps: [RoutineStep],
        weekdays: Set<Int>,
        daypart: ResolvedDaypart?,
        reminderTimeMinutes: Int?
    ) async {
        let normalized = steps.enumerated().map { index, step in
            var value = step
            value.ordinal = index
            return value
        }
        guard title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
              normalized.isEmpty == false else { return }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let routine = RoutineDefinition(
            id: existing?.id ?? UUID(),
            title: trimmedTitle,
            version: existing.map { $0.version + 1 } ?? 1,
            steps: normalized,
            isArchived: existing?.isArchived ?? false,
            createdAt: existing?.createdAt ?? Date(),
            updatedAt: Date()
        )
        let validation = routineValidator.validate(routine)
        guard validation.isValid else {
            errorMessage = Self.routineValidationMessage(validation)
            return
        }
        do {
            errorMessage = nil
            let existingSchedule = existing.flatMap { definition in
                routineSchedules.first(where: { $0.routineID == definition.id })
            }
            try await repository.saveRoutine(routine, schedule: .init(
                id: existingSchedule?.id ?? UUID(),
                routineID: routine.id,
                weekdays: weekdays,
                daypart: daypart,
                reminderTimeMinutes: daypart == nil ? nil : reminderTimeMinutes,
                timeZoneIdentifier: existingSchedule?.timeZoneIdentifier ?? TimeZone.current.identifier,
                isEnabled: existingSchedule?.isEnabled ?? true,
                updatedAt: Date()
            ))
            await load()
            SystemSurfaceRefresher.requestRefreshSoon()
        } catch { errorMessage = Self.readableFailure(error) }
    }

    func deleteRoutine(_ routine: RoutineDefinition) async {
        guard activeRoutineRun?.routineID != routine.id else {
            errorMessage = String(localized: "End the routine before deleting it.")
            return
        }
        do {
            try await repository.deleteRoutine(id: routine.id)
            await load()
            SystemSurfaceRefresher.requestRefreshSoon()
        } catch { errorMessage = Self.readableFailure(error) }
    }

    func advanceRoutine(response: String? = nil, skip: Bool = false,
                        expectedRunID: UUID? = nil, expectedStepID: UUID? = nil) async {
        guard let activeRoutineRun,
              expectedRunID == nil || activeRoutineRun.id == expectedRunID,
              expectedStepID == nil || activeRoutineRun.currentStepID == expectedStepID else { return }
        let key = "\(activeRoutineRun.id.uuidString):\(activeRoutineRun.currentStepID?.uuidString ?? "end"):user"
        let command: RoutineRunCommand = skip
            ? .skip(reason: response ?? "Skipped by user", idempotencyKey: key)
            : .advance(response: response, idempotencyKey: key)
        await applyRoutineCommand(command)
    }

    func pauseRoutine() async {
        await applyRoutineCommand(.pause)
    }

    /// Pauses a running run and takes the runner off screen. The run, its place
    /// and its timer are kept; `reopenRoutine()` brings the runner back.
    func minimizeRoutine() async {
        guard let run = activeRoutineRun else { return }
        if run.status == .running { await pauseRoutine() }
        minimizedRoutineRunID = run.id
    }

    func reopenRoutine() {
        minimizedRoutineRunID = nil
    }

    func resumeRoutine() async {
        await applyRoutineCommand(.resume)
    }

    func interruptRoutine() async {
        await applyRoutineCommand(.interrupt)
    }

    private func applyRoutineCommand(_ command: RoutineRunCommand) async {
        guard let activeRoutineRun, isChangingRoutineRun == false else { return }
        isChangingRoutineRun = true
        let transition = routineService.apply(command: command, to: activeRoutineRun, at: Date())
        guard transition.run != activeRoutineRun else {
            isChangingRoutineRun = false
            return
        }
        let idempotencyKey: String? = switch command {
        case let .advance(_, key), let .skip(_, key): key
        case .pause, .resume, .interrupt, .stop: nil
        }
        do {
            if transition.didApplyEvent,
               let mutation = transition.linkedMutation,
               let targetID = transition.linkedEntityID,
               let idempotencyKey {
                guard let linkedMutationApplier else {
                    throw NSError(
                        domain: "TrackFoundationStore.Routine",
                        code: 1,
                        userInfo: [NSLocalizedDescriptionKey: String(localized: "Couldn’t complete this step. Try again.")]
                    )
                }
                let stepID = activeRoutineRun.currentStepID ?? transition.run.events.last?.stepID ?? UUID()
                var receipt = try await repository.fetchRoutineLinkedMutationReceipt(idempotencyKey: idempotencyKey)
                    ?? RoutineLinkedMutationReceipt(
                        runID: activeRoutineRun.id,
                        stepID: stepID,
                        mutation: mutation,
                        targetID: targetID,
                        idempotencyKey: idempotencyKey
                    )
                guard receipt.runID == activeRoutineRun.id, receipt.stepID == stepID,
                      receipt.targetID == targetID, receipt.mutation == mutation else {
                    throw TrackCorrectionReceiptFailure.mismatchedPayload
                }
                if receipt.status == .prepared {
                    try await repository.saveRoutineLinkedMutationReceipt(receipt)
                    if try await linkedMutationApplier.isApplied(mutation, targetID: targetID, at: receipt.preparedAt) {
                        receipt.status = .reconciled
                        receipt.reconciledAt = Date()
                    } else {
                        try await linkedMutationApplier.apply(mutation, targetID: targetID, at: receipt.preparedAt)
                        receipt.status = .applied
                        receipt.appliedAt = Date()
                    }
                    try await repository.saveRoutineLinkedMutationReceipt(receipt)
                }
            }
            try await repository.saveRoutineRun(transition.run)
            await RoutineLiveActivityCoordinator.shared.synchronize(run: transition.run)
            self.activeRoutineRun = switch transition.run.status {
            case .running, .paused, .interrupted: transition.run
            case .completed, .partial, .abandoned, .skipped: nil
            }
            if transition.didApplyEvent, transition.run.status == .completed,
               activeRoutineRun.status != .completed, transition.run.events.contains(where: { !$0.wasSkipped }) {
                FirstLightCommitment.record(.routine)
                Haptic.commit.play()
            }
            if let summary = Self.routineFinishSummary(transition.run) {
                routineFinishReceipt = summary
            }
            isChangingRoutineRun = false
            await load()
        } catch {
            isChangingRoutineRun = false
            errorMessage = Self.readableFailure(error)
        }
    }

    /// Adds a minute to the step on screen. The routine keeps its own time.
    func extendRoutineStep() async {
        guard let run = activeRoutineRun, isChangingRoutineRun == false else { return }
        isChangingRoutineRun = true
        defer { isChangingRoutineRun = false }
        let extended = run.extendingCurrentStep(by: 60, at: Date())
        do {
            try await repository.saveRoutineRun(extended)
            activeRoutineRun = extended
            Haptic.pick.play()
            await RoutineLiveActivityCoordinator.shared.synchronize(run: extended)
        } catch {
            Haptic.fail.play()
            errorMessage = String(localized: "Couldn’t add a minute. Try again.")
        }
    }

    func abandonRoutine() async {
        await applyRoutineCommand(.stop)
    }

    func clearRoutineFinishReceipt() {
        routineFinishReceipt = nil
    }

    /// "Routine done · 12 min", then "4 done, 1 skipped". Nil while the run is
    /// still open. Linked task and habit completions stay done, so there is
    /// no Undo to offer here — only an honest account of what happened.
    static func routineFinishSummary(_ run: RoutineRun) -> ActionReceiptPresentation? {
        let message: String
        switch run.status {
        case .running, .paused, .interrupted: return nil
        case .completed:
            let elapsed = (run.endedAt ?? run.updatedAt).timeIntervalSince(run.startedAt) - run.effectivePausedDuration
            let duration = LifeBoardDuration.text(minutes: max(1, Int((elapsed / 60).rounded())))
            message = String(localized: "Routine done · \(duration)")
        case .partial, .abandoned, .skipped: message = String(localized: "Routine ended")
        }
        guard run.events.isEmpty == false else { return ActionReceiptPresentation(message: message) }
        let skipped = run.events.filter(\.wasSkipped).count
        let done = run.events.count - skipped
        var parts: [String] = [String(localized: "\(done) done")]
        if skipped > 0 { parts.append(String(localized: "\(skipped) skipped")) }
        return ActionReceiptPresentation(message: message, detail: parts.joined(separator: ", "))
    }
}

// MARK: - Validation and what is due

extension TrackFoundationStore {
    static func routineValidationMessage(_ report: RoutineValidationReport) -> String {
        guard let first = report.issues.first else { return String(localized: "This routine is ready.") }
        return switch first {
        case .noSteps:
            String(localized: "Add at least one step.")
        case .emptyTitle:
            String(localized: "Name every step.")
        case .invalidDuration:
            String(localized: "Set a duration for each timer.")
        case .duplicateStepID:
            String(localized: "Two steps conflict. Delete one and add it again.")
        case .duplicateOrdinal:
            String(localized: "Two steps share a position. Reorder them.")
        case .invalidChoice:
            String(localized: "Each choice needs its own label.")
        case .branchSourceMismatch:
            String(localized: "A branch starts from the wrong step.")
        case .missingBranchDestination:
            String(localized: "A branch points to a deleted step.")
        case .unreachableStep:
            String(localized: "A step can’t be reached from the start.")
        case .loop:
            String(localized: "Steps loop back. Point branches forward.")
        case .missingLinkedEntity:
            String(localized: "A linked step needs a task or habit.")
        case .linkedEntityUnavailable:
            String(localized: "Couldn’t find a linked task or habit.")
        }
    }

    /// Routines for this part of the day that have not been run today.
    nonisolated static func dueRoutines(
        routines: [RoutineDefinition],
        schedules: [RoutineSchedule],
        at date: Date,
        calendar: Calendar,
        runs: [RoutineRun] = []
    ) -> [RoutineDefinition] {
        let weekday = calendar.component(.weekday, from: date)
        let daypart = DaypartResolver.resolve(selection: .automatic, at: date, calendar: calendar)
        let dueIDs = Set(schedules.filter { schedule in
            schedule.isEnabled
                && schedule.weekdays.contains(weekday)
                && schedule.daypart == daypart
        }.map(\.routineID))
        let doneIDs = Set(runs.filter { $0.counts(on: date, calendar: calendar) }.map(\.routineID))
        return routines.filter { dueIDs.contains($0.id) && doneIDs.contains($0.id) == false }
    }
}

import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class TrackFoundationStore {
    private(set) var snapshot = TrackTodaySnapshot(
        unresolvedMedicationEvents: [], habitGrades: [], dueRoutines: [], goals: [],
        hydrationAmountMilliliters: nil, hydrationTargetMilliliters: nil, generatedAt: .distantPast
    )
    private(set) var definitions: [GoalDefinition] = []
    private(set) var goalLinks: [GoalLink] = []
    private(set) var routines: [RoutineDefinition] = []
    private(set) var archivedRoutines: [RoutineDefinition] = []
    let routineArchiveReceipts = RoutineArchiveReceipts.shared
    private(set) var routineSchedules: [RoutineSchedule] = []
    private(set) var routineRuns: [RoutineRun] = []
    private(set) var habitPolicies: [HabitResiliencePolicy] = []
    private(set) var habitGroups: [HabitGroup] = []
    private(set) var habitOccurrenceHistory: [UUID: [HabitOccurrenceEvidence]] = [:]
    private(set) var starterPackInstallations: [StarterPackInstallation] = []
    private(set) var medications: [MedicationDefinitionValue] = []
    private(set) var medicationSchedules: [MedicationScheduleValue] = []
    let mood: MoodStore
    var checkIns: [MoodEnergyCheckInValue] { mood.checkIns }
    private(set) var sleepRecords: [SleepContextRecord] = []
    private(set) var hydrationLogs: [HydrationLog] = []
    private(set) var hydrationHistory: [HydrationLog] = []
    private(set) var correctionReceipts: [TrackCorrectionReceipt] = []
    /// Water's amounts, unit, receipt and Undo, shared with its sheet.
    let water: WaterLogStore
    private var undoableDeletion: TrackDeletionReceipt?
    /// The last record deleted from a history row or composer, with the write
    /// that puts it back. Deleting a log is reversible, so it runs at once and
    /// offers Undo instead of asking first (DESIGN.md launch contract 1).
    private(set) var deletionReceipt: TrackDeletionReceipt?
    /// What the last routine run did, shown after the runner closes so the
    /// finish is more than a haptic.
    var routineFinishReceipt: ActionReceiptPresentation?
    private(set) var hasLoaded = false
    private(set) var isLoading = false
    var errorMessage: String?
    var activeRoutineRun: RoutineRun?
    /// The routine waiting for a choice between its full and short versions.
    var routineToStart: RoutineDefinition?
    /// One change to the run at a time, so a double tap finishes one step.
    @ObservationIgnored var isChangingRoutineRun = false
    /// The run the person tucked away with Minimize.
    ///
    /// A paused or interrupted run stays "active", and the runner used to be a
    /// full-screen cover bound to `activeRoutineRun != nil` with no way out
    /// except End — reopening Track threw it straight back over the screen.
    /// Persisted so a fresh store (another Track surface, a relaunch) honours it.
    var minimizedRoutineRunID: UUID? = RoutineRunnerMinimizeMemory.load() {
        didSet { RoutineRunnerMinimizeMemory.save(minimizedRoutineRunID) }
    }

    /// The run the runner should cover the screen for, if any.
    var presentedRoutineRun: RoutineRun? {
        guard let activeRoutineRun, activeRoutineRun.id != minimizedRoutineRunID else { return nil }
        return activeRoutineRun
    }

    /// An active run the person minimized — what the Resume banner offers.
    var minimizedRoutineRun: RoutineRun? {
        guard let activeRoutineRun, activeRoutineRun.id == minimizedRoutineRunID else { return nil }
        return activeRoutineRun
    }

    let repository: any TrackFoundationRepository
    let phaseIIRepository: any PhaseIIRepository
    private let trackerService: TrackerDefinitionService
    let routineService: any RoutineExecutionService
    let routineValidator: RoutineValidator
    private let goalService: any GoalProgressService
    private let goalLifecycleService: GoalLifecycleService
    private let goalSampleProvider: (any GoalSampleRepository)?
    private let habitProjectionService: (any TrackHabitProjectionService)?
    private let habitGradeEngine: any HabitGradeService
    let linkedMutationApplier: (any RoutineLinkedMutationApplying)?
    let starterPackMutationApplier: (any StarterPackCanonicalMutationApplying)?
    private let habitRecoveryMutationApplier: (any HabitRecoveryMutationApplying)?
    private let correctionReceiptRepository: any TrackCorrectionReceiptRepository

    init(
        repository: any TrackFoundationRepository,
        phaseIIRepository: any PhaseIIRepository,
        routineService: any RoutineExecutionService = DefaultRoutineExecutionService(),
        goalService: any GoalProgressService = DefaultGoalProgressService(),
        goalSampleProvider: (any GoalSampleRepository)? = nil,
        habitProjectionService: (any TrackHabitProjectionService)? = nil,
        habitGradeEngine: any HabitGradeService = DefaultHabitGradeService(),
        linkedMutationApplier: (any RoutineLinkedMutationApplying)? = nil,
        starterPackMutationApplier: (any StarterPackCanonicalMutationApplying)? = nil,
        habitRecoveryMutationApplier: (any HabitRecoveryMutationApplying)? = nil,
        correctionReceiptRepository: any TrackCorrectionReceiptRepository = LocalTrackCorrectionReceiptRepository.shared
    ) {
        self.repository = repository
        water = WaterLogStore(repository: repository)
        mood = MoodStore(repository: phaseIIRepository)
        self.phaseIIRepository = phaseIIRepository
        trackerService = TrackerDefinitionService(repository: phaseIIRepository)
        self.routineService = routineService
        routineValidator = RoutineValidator()
        self.goalService = goalService
        goalLifecycleService = GoalLifecycleService(repository: repository)
        self.goalSampleProvider = goalSampleProvider
        self.habitProjectionService = habitProjectionService
        self.habitGradeEngine = habitGradeEngine
        self.linkedMutationApplier = linkedMutationApplier
        self.starterPackMutationApplier = starterPackMutationApplier
        self.habitRecoveryMutationApplier = habitRecoveryMutationApplier
        self.correctionReceiptRepository = correctionReceiptRepository
    }

    @ObservationIgnored private let refreshDrain = PresentationRefreshDrain()

    func load() async {
        await refreshDrain.run { [weak self] in
            guard let self else { return }
            self.isLoading = !hasLoaded
            await self.performLoadPass()
            self.isLoading = false
        }
    }

    private func performLoadPass() async {
        let revision = refreshDrain.revision
        await MedicationDoseLog(repository: phaseIIRepository).bringUpToDate()
        do {
            let bounds = Self.todayBounds()
            async let goalsValue = repository.fetchGoals()
            async let linksValue = repository.fetchGoalLinks(goalID: nil)
            async let routinesValue = repository.fetchRoutines()
            async let archivedRoutinesValue = repository.fetchArchivedRoutines()
            async let schedulesValue = repository.fetchRoutineSchedules(routineID: nil)
            async let runsValue = repository.fetchRoutineRuns(routineID: nil)
            async let policiesValue = repository.fetchHabitResiliencePolicies()
            async let groupsValue = repository.fetchHabitGroups()
            async let installationsValue = repository.fetchStarterPackInstallations()
            async let hydrationValue = repository.fetchHydrationLogs(from: bounds.start, to: bounds.end)
            let careHistoryStart = Calendar.current.date(byAdding: .day, value: -29, to: bounds.start) ?? bounds.start
            async let hydrationHistoryValue = repository.fetchHydrationLogs(from: careHistoryStart, to: bounds.end)
            async let targetValue = repository.fetchHydrationTarget()
            async let sleepValue = repository.fetchSleepContextRecords(from: careHistoryStart, to: bounds.end)
            async let medicationsValue = phaseIIRepository.fetchMedications()
            async let medicationSchedulesValue = phaseIIRepository.fetchMedicationSchedules(medicationID: nil)
            async let medicationEventsValue = phaseIIRepository.fetchMedicationEvents(from: bounds.start, to: bounds.end)
            let moodHistoryStart = Calendar.current.date(byAdding: .day, value: -29, to: bounds.start) ?? bounds.start
            async let checkInsValue = phaseIIRepository.fetchMoodCheckIns(from: moodHistoryStart, to: bounds.end)
            async let trackersValue = phaseIIRepository.fetchTrackers()
            async let trackerEntriesValue = phaseIIRepository.fetchTrackerEntries(trackerID: nil, from: bounds.start, to: bounds.end)
            async let journalDaysValue = phaseIIRepository.fetchJournalEvidence(from: bounds.start, to: bounds.end)
            async let correctionValues = correctionReceiptRepository.fetchTrackCorrectionReceipts()

            let trackers: [TrackerDefinitionValue]
            let trackerEntries: [TrackerEntryValue]
            let journalDays: [JournalEvidenceSummary]
            let hydrationHistoryResult: [HydrationLog]
            let (definitions, links, routines, routineSchedules, routineRuns, habitPolicies, habitGroups, starterPackInstallations, hydrationLogs, target, sleepRecords, medications, medicationSchedules, medicationEvents, checkIns) = try await (
                goalsValue, linksValue, routinesValue, schedulesValue, runsValue, policiesValue, groupsValue, installationsValue,
                hydrationValue, targetValue, sleepValue, medicationsValue, medicationSchedulesValue, medicationEventsValue, checkInsValue
            )
            (trackers, trackerEntries, journalDays, hydrationHistoryResult) = try await (
                trackersValue, trackerEntriesValue, journalDaysValue, hydrationHistoryValue
            )
            let correctionReceipts = try await correctionValues
            let archivedRoutines = try await archivedRoutinesValue

            let unresolved = medicationEvents.filter(MedicationDoseSchedule.isOpen)
            let goalSamples = try await goalSampleProvider?.samples(for: links, asOf: Date()) ?? []
            let progress = definitions.map { goal in
                goalService.progress(
                    for: goal,
                    links: links.filter { $0.goalID == goal.id },
                    samples: goalSamples
                )
            }
            let historyStart = Calendar.current.date(byAdding: .day, value: -29, to: bounds.start) ?? bounds.start
            let evidence = try await habitProjectionService?.occurrenceEvidence(
                from: historyStart, to: bounds.end,
                now: Date(), calendar: .current
            ) ?? [:]
            let policyByHabitID = Dictionary(habitPolicies.map { ($0.habitID, $0) }, uniquingKeysWith: { _, newer in newer })
            let storedStreaks = try await habitProjectionService?.storedStreaks() ?? [:]
            let grades = evidence.keys.sorted(by: { $0.uuidString < $1.uuidString }).map { habitID in
                var grade = habitGradeEngine.evaluate(
                    habitID: habitID, occurrences: evidence[habitID] ?? [],
                    policy: policyByHabitID[habitID] ?? HabitResiliencePolicy(habitID: habitID),
                    now: Date(), calendar: .current
                )
                if let streak = storedStreaks[habitID] { grade.streak = streak }
                return grade
            }
            let hydrationTotal = hydrationLogs.reduce(0) { partial, log in
                partial + HydrationMeasurementService.convert(log.amount, from: log.unit, to: .milliliters)
            }
            let targetML = target.map { HydrationMeasurementService.convert($0.amount, from: $0.unit, to: .milliliters) }
            let dueRoutines = Self.dueRoutines(
                routines: routines,
                schedules: routineSchedules,
                at: Date(),
                calendar: .current,
                runs: routineRuns
            )
            let projections = Self.projections(
                hydrationLogs: hydrationLogs,
                medicationEvents: medicationEvents,
                checkIns: checkIns,
                sleepRecords: sleepRecords,
                routines: dueRoutines,
                routineRuns: routineRuns,
                goals: progress,
                habitGrades: grades,
                trackers: trackers,
                trackerEntries: trackerEntries.filter { $0.timestamp >= bounds.start && $0.timestamp < bounds.end },
                journalDays: journalDays.filter { $0.day >= bounds.start && $0.day < bounds.end },
                correctionReceipts: correctionReceipts,
                now: Date()
            )
            var candidate = TrackTodaySnapshot(
                unresolvedMedicationEvents: unresolved,
                habitGrades: grades,
                dueRoutines: dueRoutines,
                goals: progress,
                hydrationAmountMilliliters: hydrationLogs.isEmpty && target == nil ? nil : hydrationTotal,
                hydrationTargetMilliliters: targetML,
                context: projections.context,
                normalizedEvents: projections.events,
                completeness: .complete,
                generatedAt: Date()
            )
            guard revision == refreshDrain.revision else { return }
            let previousGeneratedAt = snapshot.generatedAt
            candidate.generatedAt = previousGeneratedAt
            if !hasLoaded || candidate != snapshot {
                candidate.generatedAt = Date()
                snapshot = candidate
                PerformanceTrace.event("TrackPresentationCommitted")
            }
            if self.definitions != definitions { self.definitions = definitions }
            if self.goalLinks != links { self.goalLinks = links }
            if self.routines != routines { self.routines = routines }
            if self.archivedRoutines != archivedRoutines { self.archivedRoutines = archivedRoutines }
            if self.routineSchedules != routineSchedules { self.routineSchedules = routineSchedules }
            if self.routineRuns != routineRuns { self.routineRuns = routineRuns }
            if self.habitPolicies != habitPolicies { self.habitPolicies = habitPolicies }
            if self.habitGroups != habitGroups { self.habitGroups = habitGroups }
            if self.starterPackInstallations != starterPackInstallations { self.starterPackInstallations = starterPackInstallations }
            if self.hydrationLogs != hydrationLogs { self.hydrationLogs = hydrationLogs }
            if self.sleepRecords != sleepRecords { self.sleepRecords = sleepRecords }
            if self.medications != medications { self.medications = medications }
            if self.medicationSchedules != medicationSchedules { self.medicationSchedules = medicationSchedules }
            mood.adopt(checkIns)
            if self.hydrationHistory != hydrationHistoryResult { self.hydrationHistory = hydrationHistoryResult }
            water.adopt(history: hydrationHistoryResult, targetMilliliters: targetML)
            if self.correctionReceipts != correctionReceipts { self.correctionReceipts = correctionReceipts }
            if self.habitOccurrenceHistory != evidence { self.habitOccurrenceHistory = evidence }
            let active = routineRuns.first {
                $0.status == .running || $0.status == .paused || $0.status == .interrupted
            }
            // Ended from somewhere else while its runner was open here.
            if let open = presentedRoutineRun, active?.id != open.id,
               let ended = routineRuns.first(where: { $0.id == open.id }),
               let summary = Self.routineFinishSummary(ended) {
                routineFinishReceipt = summary
            }
            if activeRoutineRun != active { activeRoutineRun = active }
            Task { await RoutineReminderScheduler.shared.synchronize(routines: routines, schedules: routineSchedules, runs: routineRuns) }
            if !hasLoaded {
                hasLoaded = true
                PerformanceTrace.event("TrackFirstUsableContent")
            }
            errorMessage = nil
        } catch {
            guard revision == refreshDrain.revision else { return }
            errorMessage = Self.readableFailure(error)
        }
    }

    func correctHydration(_ log: HydrationLog, amountMilliliters: Double) async {
        var corrected = log
        corrected.amount = HydrationMeasurementService.convert(max(0, amountMilliliters), from: .milliliters, to: log.unit)
        corrected.correctedAt = Date()
        do {
            try await applyCorrection(previous: .hydration(log), corrected: .hydration(corrected))
            await load()
        } catch { errorMessage = Self.readableFailure(error) }
    }

    func deleteHydration(_ log: HydrationLog, offersUndo: Bool = false) async {
        do {
            try await repository.deleteHydrationLog(id: log.id)
            if offersUndo {
                let repository = repository
                offerDeletionUndo(.hydration, message: String(localized: "Deleted water entry")) {
                    try await repository.saveHydrationLog(log)
                }
            }
            await load()
        } catch {
            Haptic.fail.play()
            errorMessage = String(localized: "Couldn’t delete water entry.")
        }
    }

    private func offerDeletionUndo(
        _ domain: TrackDeletionReceipt.Domain,
        message: String,
        restore: @escaping @MainActor () async throws -> Void
    ) {
        Haptic.commit.play()
        let receipt = TrackDeletionReceipt(domain: domain, message: message, restore: restore)
        undoableDeletion = receipt
        deletionReceipt = receipt
    }

    /// Hides the receipt; Undo keeps its restore, as with water above.
    func clearDeletionReceipt() {
        deletionReceipt = nil
    }

    /// Puts back the record the receipt is about. A failure keeps the receipt
    /// so the person can try again, and says what happened.
    func undoDeletion() async {
        guard let receipt = undoableDeletion else { return }
        undoableDeletion = nil
        deletionReceipt = nil
        do {
            try await receipt.restore()
            Haptic.pick.play()
            await load()
        } catch {
            Haptic.fail.play()
            undoableDeletion = receipt
            deletionReceipt = receipt
            errorMessage = String(localized: "Couldn’t restore entry. Try Undo again.")
        }
    }

    /// Reports whether the check-in reached disk, so a composer can show a
    /// truthful commit phase. `@discardableResult` keeps Void call sites intact.
    @discardableResult
    func saveMood(_ checkIn: MoodEnergyCheckInValue) async -> Bool {
        do {
            if let previous = checkIns.first(where: { $0.id == checkIn.id }), previous != checkIn {
                try await applyCorrection(previous: .mood(previous), corrected: .mood(checkIn))
            } else {
                try await mood.write(checkIn)
            }
            await load()
            return true
        } catch {
            errorMessage = Self.readableFailure(error)
            return false
        }
    }

    func deleteMood(_ checkIn: MoodEnergyCheckInValue, offersUndo: Bool = false) async {
        do {
            let restore = try await mood.remove(checkIn)
            if offersUndo {
                offerDeletionUndo(.mood, message: String(localized: "Deleted check-in"), restore: restore)
            }
            await load()
        } catch {
            Haptic.fail.play()
            errorMessage = String(localized: "Couldn’t delete check-in.")
        }
    }

    func resolveMedication(event: MedicationEventValue, status: MedicationEventStatus) async {
        let updated = MedicationDoseSchedule.resolved(event, as: status)
        do {
            try await applyCorrection(previous: .medication(event), corrected: .medication(updated))
            FirstLightCommitment.recordDose(updated, previous: event)
            Haptic.commit.play()
            await load()
            guard let until = MedicationDoseSchedule.snoozedUntil(updated) else { return }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0, until.timeIntervalSinceNow) + 1))
                await self?.load()
            }
        } catch { errorMessage = Self.readableFailure(error) }
    }

    func snoozeMedication(event: MedicationEventValue) async {
        await resolveMedication(event: event, status: .snoozed)
    }

    func medicationName(id: UUID) -> String { medications.first(where: { $0.id == id })?.name ?? String(localized: "Medication") }

    func habitPolicy(for habitID: UUID) -> HabitResiliencePolicy {
        habitPolicies.first(where: { $0.habitID == habitID }) ?? HabitResiliencePolicy(habitID: habitID)
    }

    func saveHabitPolicy(_ policy: HabitResiliencePolicy) async {
        var updated = policy
        updated.updatedAt = Date()
        do {
            try await repository.saveHabitResiliencePolicy(updated)
            try await habitRecoveryMutationApplier?.daysOffChanged(habitID: updated.habitID)
            await load()
        } catch { errorMessage = Self.readableFailure(error) }
    }

    func recoverHabit(habitID: UUID, day: PlanningDay) async -> HabitRecoveryReceipt? {
        var policy = habitPolicy(for: habitID)
        guard policy.recoveryEnabled else {
            errorMessage = String(localized: "Recovery is off for this habit.")
            return nil
        }
        guard policy.recoveryReceipts.contains(where: { $0.day == day }) == false else {
            return policy.recoveryReceipts.first(where: { $0.day == day })
        }
        guard let habitRecoveryMutationApplier else {
            errorMessage = String(localized: "Habits are still loading. Try again.")
            return nil
        }

        do {
            let receipt = try await habitRecoveryMutationApplier.recover(habitID: habitID, day: day)
            policy.recoveryReceipts.removeAll { $0.day == day }
            policy.recoveryReceipts.append(receipt)
            policy.updatedAt = Date()
            do {
                try await repository.saveHabitResiliencePolicy(policy)
            } catch {
                // Do not leave an unlabelled completion behind if Track metadata
                // failed to persist.
                try? await habitRecoveryMutationApplier.revert(receipt)
                throw error
            }
            Haptic.commit.play()
            await load()
            return receipt
        } catch {
            errorMessage = Self.readableFailure(error)
            return nil
        }
    }

    func undoHabitRecovery(habitID: UUID, day: PlanningDay) async -> Bool {
        let original = habitPolicy(for: habitID)
        guard let receipt = original.recoveryReceipts.first(where: { $0.day == day }) else { return true }
        guard let habitRecoveryMutationApplier else {
            errorMessage = String(localized: "Habits are still loading. Try again.")
            return false
        }
        var updated = original
        updated.recoveryReceipts.removeAll { $0.day == day }
        updated.updatedAt = Date()

        do {
            try await repository.saveHabitResiliencePolicy(updated)
            do {
                try await habitRecoveryMutationApplier.revert(receipt)
            } catch {
                // Restore the visible receipt if the canonical reversal fails.
                try? await repository.saveHabitResiliencePolicy(original)
                throw error
            }
            Haptic.commit.play()
            await load()
            return true
        } catch {
            errorMessage = Self.readableFailure(error)
            return false
        }
    }

    func saveHabitGroup(_ group: HabitGroup) async {
        var value = group
        value.title = value.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.title.isEmpty == false else { return }
        do {
            try await repository.saveHabitGroup(value)
            await load()
        } catch { errorMessage = Self.readableFailure(error) }
    }

    func deleteHabitGroup(_ group: HabitGroup) async {
        do {
            try await repository.deleteHabitGroup(id: group.id)
            await load()
        } catch { errorMessage = Self.readableFailure(error) }
    }

    func saveGoal(
        existing: GoalDefinition? = nil,
        title: String,
        type: GoalType,
        target: Double?,
        unit: String?,
        targetDate: Date?,
        intent: GoalIntent? = nil,
        baseline: Double? = nil,
        confidence: GoalConfidence? = nil,
        whyItMatters: String? = nil,
        checkInCadence: GoalCheckInCadence? = nil
    ) async {
        await saveGoal(
            existing: existing,
            draft: .init(
                areaID: existing?.areaID,
                title: title,
                type: type,
                intent: intent ?? existing?.effectiveIntent ?? .outcome,
                targetValue: target,
                baselineValue: baseline ?? existing?.baselineValue,
                unitLabel: unit,
                targetDate: targetDate,
                confidence: confidence
                    ?? existing?.confidenceRaw.flatMap(GoalConfidence.init(rawValue:)),
                whyItMatters: whyItMatters ?? existing?.whyItMatters,
                checkInCadence: checkInCadence
                    ?? existing?.checkInCadenceRaw.flatMap(GoalCheckInCadence.init(rawValue:))
                    ?? .weekly
            )
        )
    }

    func saveGoal(
        existing: GoalDefinition? = nil,
        draft: GoalDraft
    ) async {
        do {
            _ = try await goalLifecycleService.save(
                draft: draft,
                existing: existing
            )
            await load()
            SystemSurfaceRefresher.requestRefreshSoon()
        } catch { errorMessage = Self.readableFailure(error) }
    }

    func archiveGoal(_ goal: GoalDefinition) async {
        do {
            _ = try await goalLifecycleService.transition(goal, to: .archived, reason: "Archived by user")
            await load()
            SystemSurfaceRefresher.requestRefreshSoon()
        } catch { errorMessage = Self.readableFailure(error) }
    }

    func transitionGoal(
        _ goal: GoalDefinition,
        to status: GoalStatus,
        reason: String? = nil
    ) async -> GoalTransitionReceipt? {
        do {
            let receipt = try await goalLifecycleService.transition(goal, to: status, reason: reason)
            await load()
            SystemSurfaceRefresher.requestRefreshSoon()
            return receipt
        } catch {
            errorMessage = Self.readableFailure(error)
            return nil
        }
    }

    func undoGoalTransition(_ receipt: GoalTransitionReceipt) async {
        do {
            _ = try await goalLifecycleService.undo(receipt)
            await load()
            SystemSurfaceRefresher.requestRefreshSoon()
        } catch { errorMessage = Self.readableFailure(error) }
    }

    func deleteGoal(_ goal: GoalDefinition) async {
        do {
            try await repository.deleteGoal(id: goal.id)
            await load()
        } catch { errorMessage = Self.readableFailure(error) }
    }

    @ObservationIgnored private var pendingLinks: Set<String> = []

    @discardableResult
    func saveGoalLink(goalID: UUID, source: GoalLinkSource, sourceID: UUID) async -> Bool {
        let key = "\(goalID).\(source.rawValue).\(sourceID)"
        guard pendingLinks.insert(key).inserted else { return false }
        defer { pendingLinks.remove(key) }
        do {
            let current = try await repository.fetchGoalLinks(goalID: goalID)
            if !current.contains(where: { $0.source == source && $0.sourceID == sourceID }) {
                try await repository.saveGoalLink(.init(goalID: goalID, source: source, sourceID: sourceID))
            }
            await load()
            return true
        } catch {
            errorMessage = Self.readableFailure(error)
            return false
        }
    }

    func saveSleep(bedtime: Date, wakeTime: Date, rest: Int?, interruptions: Int, notes: String?) async {
        await saveSleep(.init(
            bedtime: bedtime, wakeTime: wakeTime, perceivedRest: rest,
            interruptionCount: interruptions, notes: notes
        ))
    }

    func saveSleep(_ record: SleepContextRecord) async {
        do {
            if let previous = sleepRecords.first(where: { $0.id == record.id }), previous != record {
                try await applyCorrection(previous: .sleep(previous), corrected: .sleep(record))
            } else {
                try await repository.saveSleepContextRecord(record)
            }
            await load()
        } catch { errorMessage = Self.readableFailure(error) }
    }

    func deleteSleep(_ record: SleepContextRecord, offersUndo: Bool = false) async {
        do {
            try await repository.deleteSleepContextRecord(id: record.id)
            if offersUndo {
                let repository = repository
                offerDeletionUndo(.sleep, message: String(localized: "Deleted sleep entry")) {
                    try await repository.saveSleepContextRecord(record)
                }
            }
            await load()
        } catch {
            Haptic.fail.play()
            errorMessage = String(localized: "Couldn’t delete sleep entry.")
        }
    }
}

extension TrackFoundationStore {
    func activeCorrection(domain: TrackCorrectionDomain, sourceID: UUID) -> TrackCorrectionReceipt? {
        correctionReceipts
            .filter { $0.domain == domain && $0.sourceID == sourceID && $0.isReversed == false }
            .max { lhs, rhs in lhs.appliedAt < rhs.appliedAt }
    }

    func undoCorrection(_ receipt: TrackCorrectionReceipt) async {
        do {
            guard activeCorrection(domain: receipt.domain, sourceID: receipt.sourceID)?.id == receipt.id else {
                throw TrackCorrectionReceiptFailure.staleReceipt
            }
            try await saveCorrectionPayload(receipt.previous, replacing: receipt.corrected)
            var reversed = receipt
            reversed.reversedAt = Date()
            do {
                try await correctionReceiptRepository.saveTrackCorrectionReceipt(reversed)
            } catch {
                try? await saveCorrectionPayload(receipt.corrected, replacing: receipt.previous)
                throw error
            }
            await load()
        } catch { errorMessage = Self.readableFailure(error) }
    }

    private func applyCorrection(previous: TrackCorrectionPayload, corrected: TrackCorrectionPayload) async throws {
        guard previous != corrected else { return }
        let receipt = try TrackCorrectionReceipt.deterministic(previous: previous, corrected: corrected)
        try await saveCorrectionPayload(corrected, replacing: previous)
        do {
            try await correctionReceiptRepository.saveTrackCorrectionReceipt(receipt)
        } catch {
            try? await saveCorrectionPayload(previous, replacing: corrected)
            throw error
        }
    }

    private func saveCorrectionPayload(_ payload: TrackCorrectionPayload, replacing old: TrackCorrectionPayload) async throws {
        switch payload {
        case .hydration(let value): try await repository.saveHydrationLog(value)
        case .sleep(let value): try await repository.saveSleepContextRecord(value)
        case .mood(let value): try await mood.write(value)
        case .medication(let value):
            guard case .medication(let oldValue) = old else { throw TrackCorrectionReceiptFailure.mismatchedPayload }
            try await MedicationDoseLog(repository: phaseIIRepository).save(value, replacing: oldValue)
        case .tracker(let value):
            try await trackerService.saveEntry(value)
        case .fasting(let value):
            guard case .fasting(let expected) = old, value.id == expected.id else {
                throw TrackCorrectionReceiptFailure.mismatchedPayload
            }
            try await phaseIIRepository.saveFastingSession(value, replacing: expected)
            await FastingReminderScheduler.synchronize(value)
        }
    }

    /// Human copy for a failed write. Our own errors already carry a sentence
    /// written for people; a system error's text ("The operation couldn't be
    /// completed. (NSCocoaErrorDomain error 134030.)") never reaches the screen.
    static func readableFailure(_ error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain.hasPrefix("TrackFoundationStore") {
            return nsError.localizedDescription
        }
        // A Swift error that describes itself was written for this app.
        // Foundation and Core Data errors were not.
        if nsError.domain != NSCocoaErrorDomain,
           let described = (error as? LocalizedError)?.errorDescription,
           described.isEmpty == false {
            return described
        }
        return String(localized: "Try again.")
    }

    private static func todayBounds() -> (start: Date, end: Date) {
        let start = Calendar.current.startOfDay(for: Date())
        return (start, Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400))
    }

    nonisolated static func medicationWindowEnded(
        _ event: MedicationEventValue,
        schedules: [MedicationScheduleValue],
        now: Date
    ) -> Bool {
        let schedule = schedules.first { $0.medicationID == event.medicationID }
        let windowDuration = schedule.map { max(0, $0.windowEndMinutes - $0.windowStartMinutes) * 60 } ?? 0
        return now > event.scheduledAt.addingTimeInterval(TimeInterval(windowDuration))
    }
}

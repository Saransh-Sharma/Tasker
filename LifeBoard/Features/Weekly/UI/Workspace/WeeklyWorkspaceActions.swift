import SwiftUI

// The workspace's actions and derived state, apart from its layout.
extension WeeklyPlanningWorkspaceView {
    // MARK: Actions

    func pulse(_ day: PlanningDay) {
        pulsedDay = day
        Haptic.settle.play()
        pulseDismissal?.cancel()
        pulseDismissal = Task {
            try? await Task.sleep(nanoseconds: 320_000_000)
            guard Task.isCancelled == false else { return }
            pulsedDay = nil
        }
    }

    /// Shows a receipt, replacing any receipt already on screen.
    ///
    /// The dismissal used to compare the message *text* after sleeping, so two
    /// identical consecutive receipts — place a task, undo, place it again —
    /// meant the first timer tore down the second toast almost as soon as it
    /// appeared, taking Undo with it. Identity and a cancellable handle, not
    /// value equality.
    func show(
        _ message: String,
        undoToken: WeeklyWorkspaceUndoToken? = .planMutation,
        placed: Int = 0
    ) {
        if undoToken == .planMutation { placements.record(store.lastMutationReceiptID, placed: placed) }
        receiptDismissal?.cancel()
        receipt = WorkspaceReceipt(message: message, undoToken: undoToken)
        // A receipt with Undo stays until it is dismissed or replaced:
        // `DESIGN.md`'s Undo never times out. Only a message folds on its own.
        guard undoToken == nil else { return }
        let id = receipt?.id
        receiptDismissal = Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard Task.isCancelled == false, receipt?.id == id else { return }
            receipt = nil
        }
    }

    func undo(_ token: WeeklyWorkspaceUndoToken) async {
        switch token {
        case .planMutation:
            let undone = store.lastMutationReceiptID
            await store.undoLastMutation()
            if store.lastMutationReceiptID != undone { placements.remove(undone) }
        case .review:
            guard await review?.undo() == true else {
                show(String(localized: "Couldn’t undo review. Try again."), undoToken: .review)
                Haptic.fail.play()
                return
            }
        case .meeting(let decisionReceipt):
            decisions.restore(decisionReceipt)
            if let previous = decisionReceipt.previousIntent {
                meetingOverrides[decisionReceipt.occurrenceKey] = previous
            } else {
                meetingOverrides.removeValue(forKey: decisionReceipt.occurrenceKey)
            }
        }
        receiptDismissal?.cancel()
        receipt = nil
        Haptic.pick.play()
    }

    func finishPlanning() {
        motionEvent = .weekCommitted
        completionTrigger &+= 1
        review?.onPlanned(placements.placed)
        Haptic.commit.play()
        Task { @MainActor in
            if LifeBoardAnimation.animationsDisabled(reduceMotion: reduceMotion) == false {
                try? await Task.sleep(for: .milliseconds(620))
            }
            showsCompletion = false
            onClose?()
        }
    }

    func settleShelf(travel: CGFloat) {
        shelfDragOffset = 0
        let current = shelfDetent.rawValue
        let nextRaw: Int
        if travel > 56 {
            nextRaw = min(WeeklyWorkspaceShelfDetent.expanded.rawValue, current + 1)
        } else if travel < -56 {
            nextRaw = max(WeeklyWorkspaceShelfDetent.compact.rawValue, current - 1)
        } else {
            nextRaw = current
        }
        guard let next = WeeklyWorkspaceShelfDetent(rawValue: nextRaw) else { return }
        withAnimation(reduceMotion ? nil : LifeBoardAnimation.directManipulation) {
            shelfDetent = next
        }
        motionEvent = .shelfChanged(next)
        Haptic.pick.play()
    }

    func updateDropHover(day: PlanningDay, isTargeted: Bool) {
        dropHoverTask?.cancel()
        guard isTargeted, day != store.selectedDay else { return }
        dropHoverTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard Task.isCancelled == false else { return }
            select(day)
        }
    }

    // MARK: Derived state

    func workspacePlannedTasks(on day: PlanningDay) -> [PlanningTaskSummary] {
        WeeklyWorkspaceSectionCopy.plannedTasks(store: store, pendingPlacements: pendingPlacements, on: day)
    }

    func skippedCommitmentIDs(on day: PlanningDay) -> Set<String> {
        WeeklyWorkspaceSectionCopy.skippedCommitmentIDs(store: store, overrides: meetingOverrides, on: day)
    }

    var allDays: [PlanningDay] { WeeklyWorkspaceSectionCopy.allDays(store: store) }

    var placeableDays: [PlanningDay] { WeeklyWorkspaceSectionCopy.placeableDays(store: store) }

    var spreadDays: [WeeklySpreadDay] {
        placeableDays.map { day in
            let usable = store.usableMinutes(on: day, skippingCommitmentIDs: skippedCommitmentIDs(on: day))
            return WeeklySpreadDay(
                day: day,
                remainingMinutes: usable > 0
                    ? WeeklyWorkspaceLoad.remainingMinutes(
                        plannedMinutes: store.plannedMinutes(on: day),
                        usableMinutes: usable
                    )
                    : nil,
                placedCount: workspacePlannedTasks(on: day).count
            )
        }
    }

    var briefing: WeeklyOverdueBriefing { store.overdueBriefing() }

    /// The week as it stands, under "Week planned · 9 placed".
    var ritualSummary: String {
        let days = placeableDays
        let count = days.reduce(0) { $0 + workspacePlannedTasks(on: $1).count }
        let free = days.reduce(0) { total, day in
            let usable = store.usableMinutes(on: day, skippingCommitmentIDs: skippedCommitmentIDs(on: day))
            return total + WeeklyWorkspaceLoad.remainingMinutes(
                plannedMinutes: store.plannedMinutes(on: day),
                usableMinutes: usable
            )
        }
        let skipped = allDays.reduce(0) { count, day in
            count + meetings(on: day).filter { $0.intent == .skipping }.count
        }
        return WeeklyWorkspaceCopy.closingSummary(
            tasks: count,
            tasksReleased: sessionSummary.tasksReleased,
            meetingsReleased: skipped,
            freeMinutes: free
        )
    }

    var weekTitle: String {
        weekStart > Date() ? String(localized: "Next week") : WeeklyWorkspaceCopy.title
    }

    func shortDayName(_ day: PlanningDay) -> String {
        WeeklyWorkspaceSectionCopy.shortDayName(store: store, day)
    }
}

// The workspace's mutation surface.
extension WeeklyPlanningWorkspaceView {
    /// Changes the day through the store rather than assigning `selectedDay`.
    ///
    /// Assigning it directly left `daySnapshot` pointing at whichever day was
    /// last *loaded*, so everything derived from it — free windows, and
    /// therefore time-boxing — answered about the wrong day. `select(day:)`
    /// re-points the snapshot synchronously when the day is inside the loaded
    /// week, so this stays a tap-speed interaction.
    func select(_ day: PlanningDay) {
        guard day != store.selectedDay else { return }
        Haptic.pick.play()
        motionEvent = .daySelected(day)
        ribbonRefractStrength = 0.72
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(210))
            withAnimation(reduceMotion ? nil : LifeBoardAnimation.selection) {
                ribbonRefractStrength = 0
            }
        }
        Task { await store.select(day: day) }
    }

    func place(_ ids: Set<UUID>, on day: PlanningDay) async {
        guard ids.isEmpty == false else { return }
        let resolved = ids.compactMap(store.task(for:))
        guard resolved.isEmpty == false else { return }
        withAnimation(reduceMotion ? nil : LifeBoardAnimation.cardReflow) {
            for id in ids { pendingPlacements[id] = day }
            pendingMutationIDs.formUnion(ids)
        }
        motionEvent = resolved.count == 1 ? .taskPickedUp(resolved[0].id) : .shelfChanged(shelfDetent)

        await mutationCoordinator.acquire()
        let placed: Bool
        if resolved.count == 1, let task = resolved.first {
            placed = await store.place(task, on: day)
        } else {
            placed = await store.placeAll(ids, on: day)
        }
        await mutationCoordinator.release()

        withAnimation(reduceMotion ? nil : LifeBoardAnimation.cardReflow) {
            ids.forEach {
                pendingPlacements.removeValue(forKey: $0)
                pendingMutationIDs.remove($0)
            }
        }
        guard placed else {
            motionEvent = .taskPlacementFailed(resolved[0].id)
            show(store.errorMessage ?? String(localized: "Couldn’t place task."), undoToken: nil)
            Haptic.fail.play()
            return
        }

        sessionSummary.recordPlaced(ids.count)
        motionEvent = .taskPlaced(resolved[0].id, day)
        landingTrigger &+= 1
        triageTrigger &+= 1
        if resolved.count == 1, let task = resolved.first {
            show(
                WeeklyWorkspaceCopy.placedAnnouncement(
                    title: task.title,
                    dayName: shortDayName(day)
                ),
                undoToken: .planMutation,
                placed: 1
            )
        } else {
            show(String(localized: "\(ids.count) moved to \(shortDayName(day))"), undoToken: .planMutation, placed: ids.count)
        }
        selection = []
        isSelecting = false
        pulse(day)
    }

    /// A drop onto a row: reorder within the day, or place onto the day first.
    func drop(_ id: UUID, before target: UUID) async {
        let day = store.selectedDay
        guard let task = store.task(for: id) else { return }
        if task.metadata.planningDay != day {
            await place([id], on: day)
            guard store.task(for: id)?.metadata.planningDay == day else { return }
        }
        if await store.reorder(on: day, moving: id, before: target) {
            placements.record(store.lastMutationReceiptID)
            Haptic.settle.play()
        }
    }

    /// Keyboard and VoiceOver equivalent of a reorder drag.
    func nudge(_ task: PlanningTaskSummary, by offset: Int) async {
        let ordered = store.orderedPlannedTasks(on: store.selectedDay).map(\.id)
        guard let index = ordered.firstIndex(of: task.id) else { return }
        let destination = index + offset
        guard destination >= 0, destination <= ordered.count - 1 else { return }
        // Moving down means landing *before* the row after the target, which is
        // one further along than the naive index.
        let target: UUID? = offset > 0
            ? (destination + 1 < ordered.count ? ordered[destination + 1] : nil)
            : ordered[destination]
        guard await store.reorder(on: store.selectedDay, moving: task.id, before: target) else { return }
        placements.record(store.lastMutationReceiptID)
        Haptic.pick.play()
    }

    func timeBox(_ task: PlanningTaskSummary) async {
        guard let start = await store.timeBox(
            task,
            on: store.selectedDay,
            skippingCommitmentIDs: skippedCommitmentIDs(on: store.selectedDay)
        ) else {
            show(String(localized: "No free time on \(shortDayName(store.selectedDay))"), undoToken: nil)
            return
        }
        let formatter = DateFormatter()
        formatter.calendar = store.workspaceCalendar
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        show("\(task.title) at \(formatter.string(from: start))", undoToken: .planMutation)
        Haptic.commit.play()
    }

    /// Returns a placed task to the tray without deciding anything else about
    /// it. Taking a day off a task is a normal planning move, and the only way
    /// back was previously Someday, which says something much stronger.
    func unplace(_ task: PlanningTaskSummary) async {
        guard await store.unplace(task) else { return }
        show(String(localized: "Removed from day"))
    }

    func releaseToSomeday(_ ids: Set<UUID>) async {
        guard await store.releaseToSomeday(ids) else {
            Haptic.fail.play()
            return
        }
        Haptic.commit.play()
        sessionSummary.recordReleased(ids.count)
        show(
            ids.count == 1 ? String(localized: "Moved to Someday") : String(localized: "\(ids.count) moved to Someday"),
            undoToken: .planMutation
        )
        selection = []
        isSelecting = false
    }

    func spreadOverdue() async {
        let candidates = store.workspaceTasks(in: .overdue).map {
            WeeklySpreadCandidate(
                taskID: $0.id,
                estimatedMinutes: $0.estimatedDuration.map { Int($0 / 60) }
            )
        }
        let plan = WeeklyBacklogSpread.plan(candidates: candidates, days: spreadDays)
        showsBriefing = false
        guard await store.applySpread(plan) else {
            show(String(localized: "The week is full"), undoToken: nil)
            return
        }
        sessionSummary.recordPlaced(plan.placements.count)
        landingTrigger &+= 1
        triageTrigger &+= 1
        show(plan.summary, undoToken: .planMutation, placed: plan.placements.count)
        Haptic.commit.play()
    }

    func releaseOverdue() async {
        let ids = Set(store.workspaceTasks(in: .overdue).map(\.id))
        await releaseToSomeday(ids)
    }

    func commitComposer() async {
        let text = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.isEmpty == false else { return }
        // Multi-line paste becomes one task per line, in one pass, rather than
        // a single task with newlines in its title.
        let lines = text
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.isEmpty == false }
        // The field is *not* cleared yet. It used to be emptied before the first
        // await, so any write failure — a missing repository, a throwing store —
        // took the user's typing with it and said nothing, because this view
        // never reads `store.errorMessage`. Clear only what actually persisted.
        composerFocused = true
        let today = store.todayPlanningDay()
        var created = 0
        var failed: [String] = []
        var lastDay = store.selectedDay
        var redirected = false
        for line in lines {
            let parsed = WeeklyComposerPlacement.resolve(
                TaskCaptureParser.parse(line),
                rawText: line,
                today: today,
                calendar: store.workspaceCalendar,
                timeZone: store.workspaceCalendar.timeZone
            )
            guard let parsed else { continue }
            let day = parsed.day ?? store.selectedDay
            if let retryID = composerRetryIDs[line], let task = store.task(for: retryID) {
                guard await store.place(task, on: day) else {
                    failed.append(line)
                    continue
                }
                composerRetryIDs.removeValue(forKey: line)
            } else {
                guard let outcome = await store.createWorkspaceTask(
                    titled: parsed.title,
                    on: day,
                    estimatedMinutes: parsed.estimatedMinutes
                ) else {
                    failed.append(line)
                    continue
                }
                guard outcome.wasPlaced else {
                    composerRetryIDs[line] = outcome.taskID
                    failed.append(line)
                    continue
                }
            }
            created += 1
            placements.record(store.lastMutationReceiptID, placed: 1)
            if parsed.day != nil, day != store.selectedDay { redirected = true }
            lastDay = day
        }
        // Anything that failed stays in the field so it can be retried. Silence
        // plus an empty box is the worst possible outcome for typed text.
        composerText = failed.joined(separator: "\n")
        guard created > 0 else {
            show(
                store.errorMessage ?? String(localized: "Couldn’t add task. Try again."),
                undoToken: nil
            )
            Haptic.fail.play()
            return
        }
        if failed.isEmpty == false {
            show(String(localized: "\(created) added · \(failed.count) not added"), undoToken: nil)
            pulse(lastDay)
            return
        }
        // Say where it went whenever the typed phrase overrode the composer's
        // own day, so a task that leaves the visible lane is never a surprise.
        if created == 1 {
            show(
                redirected
                    ? String(localized: "Added to \(shortDayName(lastDay))")
                    : String(localized: "Added to \(shortDayName(store.selectedDay))"),
                undoToken: nil
            )
        } else {
            show(String(localized: "\(created) added"), undoToken: nil)
        }
        sessionSummary.recordPlaced(created)
        landingTrigger &+= 1
        pulse(lastDay)
    }

    /// A move from the sheet, on the same receipt and Undo as a placement.
    func adoptMove(_ result: MoveResult) async {
        guard let text = result.receiptText else { return }
        store.adoptMove(result)
        await store.load()
        let week = Set(allDays)
        let placed = result.taskIDs.filter { id in
            store.task(for: id)?.metadata.planningDay.map(week.contains) ?? false
        }
        landingTrigger &+= 1
        show(text, undoToken: .planMutation, placed: placed.count)
        selection = []
        isSelecting = false
    }

    /// Takes back every change of this sitting, newest first.
    func undoPlan() async {
        store.errorMessage = nil
        for id in placements.undoOrder {
            if await store.restoreMutationReceipt(id: id) {
                guard await store.undo(receiptID: id) else { return couldNotUndoPlan() }
            } else if store.errorMessage != nil {
                return couldNotUndoPlan()
            }
            // Not applied any more: it was undone somewhere else.
            placements.remove(id)
        }
        sessionSummary = WeeklyWorkspaceSessionSummary()
        showsCompletion = false
        show(String(localized: "Week plan undone"), undoToken: nil)
        Haptic.decline.play()
    }

    private func couldNotUndoPlan() {
        showsCompletion = false
        show(String(localized: "Couldn’t undo plan. Try again."), undoToken: nil)
        Haptic.fail.play()
    }
}

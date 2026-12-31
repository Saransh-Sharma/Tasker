import Foundation
import LifeBoardContracts
import LifeBoardDomain

extension NowSelector.TaskItem {
    init(_ task: PlanningTaskSummary, isSavedToContinue: Bool = false) {
        let priority = switch task.priority {
        case .low: 0
        case .medium: 1
        case .high: 2
        case .urgent: 3
        }
        self.init(
            id: task.id, title: task.title,
            isMustDo: task.metadata.commitmentLevel == .mustDo,
            isSavedToContinue: isSavedToContinue,
            pinOrder: task.metadata.pinOrder,
            startAt: task.scheduledStartAt, dueAt: task.dueDate, priority: priority
        )
    }
}

/// Today's tasks as the Now selector reads them. Home and the widget snapshot
/// both build their input here, so both start from the same list.
struct NowTaskPool: Equatable {
    var ready: [NowSelector.TaskItem] = []
    /// On today's list but waiting, paused or blocked.
    var heldCount = 0

    static func today(
        in openTasks: [PlanningTaskSummary],
        now: Date,
        calendar: Calendar = .current,
        defaults: UserDefaults = .standard
    ) -> NowTaskPool {
        let saved = FocusContinueLater.task(in: openTasks, defaults: defaults)
        var today = HomeTaskAgendaProjection
            .build(tasks: openTasks, selectedDate: now, now: now, calendar: calendar).dueTasks
        // Put down to continue: offered even when its day was not today.
        if let saved, today.contains(where: { $0.id == saved.id }) == false { today.append(saved) }
        let ready = today.filter { task in
            guard task.metadata.availability == .actionable, task.dependenciesReady else { return false }
            if let start = task.metadata.startDay?.startDate(calendar: calendar),
               calendar.startOfDay(for: start) > calendar.startOfDay(for: now) { return false }
            return true
        }
        return .init(
            ready: ready.map { .init($0, isSavedToContinue: $0.id == saved?.id) },
            heldCount: today.count - ready.count
        )
    }
}

extension OnboardingFirstAction {
    static func read(_ data: Data?) -> Self? {
        guard let data, !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    /// On the first visit a saved task may be started early. Its day, the
    /// agenda and the widget stay untouched. Use the current open record.
    func startableTask(
        in tasks: [PlanningTaskSummary], now: Date, calendar: Calendar = .current
    ) -> NowSelector.TaskItem? {
        guard let firstDay, calendar.isDate(firstDay, inSameDayAs: now) || calendar.startOfDay(for: now) < firstDay,
              let task = tasks.first(where: { $0.id == taskID }),
              task.dependenciesReady, task.metadata.availability == .actionable,
              task.metadata.unscheduledDisposition == .inbox else { return nil }
        if let start = task.metadata.startDay?.startDate(calendar: calendar),
           start > calendar.startOfDay(for: now) { return nil }
        return .init(task)
    }
}

/// What the Now card shows, and the hero the rest of Home reads it as.
struct HomeNow: Equatable {
    static let allDoneID = "all-done"

    let choice: NowSelector.Choice
    let hero: AdaptiveHeroSnapshot
    /// The running or finished session, for its minutes.
    var session: FocusSessionV2?
    var pages: [HomeNowID] = []
    var neighbors: [HomeNowID:String] = [:]
    var pageID: HomeNowID { HomeNowID(choice) }

    /// The task the card is about, which the task list then leaves out.
    var taskID: UUID? {
        switch choice {
        case .task(let task): task.id
        case .focusRunning(let focus), .focusEnded(let focus): focus.taskID
        case .event, .dose, .routine, .nothingPlanned, .allDone: nil
        }
    }

    var eventID: String? {
        if case .event(let event) = choice { event.id } else { nil }
    }

    /// Something to do, rather than a word about the day.
    var isNextStep: Bool {
        switch choice {
        case .nothingPlanned, .allDone: false
        case .focusRunning, .focusEnded, .event, .dose, .task, .routine: true
        }
    }
}

extension HomeLifeOSProjectionStore {
    /// The Now card's content, or `nil` before today has been read.
    ///
    /// The recommendation depends on the clock. The visible page also
    /// depends on the record chosen in this particular visit.
    func now(
        permitsSensitiveContent: Bool,
        isDoseHidden: (UUID) -> Bool = { _ in false },
        finishedCount: Int,
        hasFinishedTasks: Bool,
        firstAction: OnboardingFirstAction? = nil,
        selection: HomeStackSelection<HomeNowID> = .init()
    ) -> HomeNow? {
        guard hasLoadedCore else { return nil }
        // The agenda is the observed value; `planningTasks` is not.
        _ = taskAgenda
        let date = presentationDate
        let session = activeFocusSession.flatMap { $0.state == .ended ? nil : $0 }
        let pool = NowTaskPool.today(in: planningTasks, now: date)
        let finished = max(finishedCount, lastCompletedTask == nil ? 0 : 1)
        var choices = NowSelector.choices(
            .init(
                focus: session.map { .init(sessionID: $0.id, taskID: $0.taskID, hasEnded: focusHasEnded($0)) },
                events: (planSnapshot?.commitments ?? []).map {
                    .init(id: $0.id, title: $0.title, startAt: $0.startAt, endAt: $0.endAt)
                },
                doses: (trackSnapshot?.unresolvedMedicationEvents ?? [])
                    .filter { ($0.status == .unresolved || $0.scheduledAt <= date) && isDoseHidden($0.id) == false }
                    .map { .init(id: $0.id, scheduledAt: $0.scheduledAt) },
                permitsSensitiveContent: permitsSensitiveContent,
                tasks: pool.ready,
                routines: (trackSnapshot?.dueRoutines ?? []).map { .init(id: $0.id, title: $0.title) },
                heldTaskCount: pool.heldCount,
                finishedCount: finished,
                inboxCount: planSnapshot?.unscheduledTasks.count ?? 0
            ),
            now: date
        )
        if case .nothingPlanned = choices.first,
           let first = firstAction?.startableTask(in: planningTasks, now: date) {
            choices = [.task(first)]
        }
        var seen: Set<HomeNowID> = []
        let pages = choices.map(HomeNowID.init).filter { seen.insert($0).inserted }
        let selected = selection.visible(in: pages)
        guard let choice = choices.first(where: { HomeNowID($0) == selected }) else { return nil }
        var neighbors = [HomeNowID:String]()
        if let current = pages.firstIndex(of: HomeNowID(choice)), pages.count > 1 {
            for offset in [-1,1] {
                let key = pages[(current + offset + pages.count) % pages.count]
                if let neighbor = choices.first(where: { HomeNowID($0) == key }) {
                    neighbors[key] = hero(for:neighbor, session:session,
                        isNothingPlanned:isNothingPlannedToday(hasFinishedTasks:hasFinishedTasks),
                        at:Calendar.current.startOfDay(for:date)).title
                }
            }
        }
        return HomeNow(
            choice: choice,
            hero: hero(
                for: choice, session: session,
                isNothingPlanned: isNothingPlannedToday(hasFinishedTasks: hasFinishedTasks),
                // The day, not the minute: equal content must stay equal.
                at: Calendar.current.startOfDay(for: date)
            ),
            session: session, pages: pages, neighbors: neighbors
        )
    }

    /// Only the focus companion can tell a finished session from a Pomodoro
    /// break. The store reads it and then describes the session; until that
    /// arrives the session counts as running.
    private func focusHasEnded(_ session: FocusSessionV2) -> Bool {
        session.isTimeUp && heroSnapshot?.sourceID == session.id && heroSnapshot?.detail != nil
    }

    private func hero(
        for choice: NowSelector.Choice, session: FocusSessionV2?, isNothingPlanned: Bool, at date: Date
    ) -> AdaptiveHeroSnapshot {
        switch choice {
        case .focusRunning(let focus), .focusEnded(let focus):
            let title = planningTasks.first { $0.id == focus.taskID }?.title
                ?? (heroSnapshot?.sourceID == focus.sessionID ? heroSnapshot?.detail : nil)
            return .init(
                id: "active-focus:\(focus.sessionID.uuidString)", priority: .activeFocus,
                title: title ?? String(localized: "Focus session"),
                primaryActionTitle: String(localized: "Open focus"), sourceID: focus.sessionID, generatedAt: date
            )
        case .event(let event):
            return .init(
                id: "commitment:\(event.id)", priority: .fixedCommitment, title: event.title,
                detail: event.startAt.formatted(date: .omitted, time: .shortened),
                primaryActionTitle: String(localized: "Open day"), generatedAt: date
            )
        case .dose(let dose):
            let time = dose.scheduledAt.formatted(date: .omitted, time: .shortened)
            return .init(
                id: Self.doseHeroID(dose.id), priority: .safetySensitiveCare,
                // Never the medicine's name: Home is what gets screen-shared.
                title: String(localized: "Medication"), detail: String(localized: "Due \(time)"),
                primaryActionTitle: String(localized: "Review"), sourceID: dose.id, generatedAt: date
            )
        case .task(let task):
            let kind = task.isMustDo ? "must-do" : task.isSavedToContinue ? "continue" : "focus"
            return .init(
                id: "\(kind):\(task.id.uuidString)",
                priority: task.isMustDo ? .urgentPlannedWork : .generalFocus, title: task.title,
                detail: task.isSavedToContinue ? String(localized: "Saved to continue") : nil,
                primaryActionTitle: String(localized: "Start"), sourceID: task.id, generatedAt: date
            )
        case .routine(let routine):
            return .init(
                id: "routine:\(routine.id.uuidString)", priority: .timedRoutine, title: routine.title,
                detail: String(localized: "Ready now"),
                primaryActionTitle: String(localized: "Begin"), sourceID: routine.id, generatedAt: date
            )
        case .nothingPlanned(let inboxCount):
            return .init(
                id: Self.chooseFocusID, priority: .generalFocus,
                // A day with only an event or a held task on it is not empty.
                title: isNothingPlanned ? String(localized: "Nothing planned") : String(localized: "Pick what’s next"),
                detail: inboxCount > 0 ? String(localized: "\(inboxCount) in Inbox") : nil,
                primaryActionTitle: String(localized: "Browse backlog"), generatedAt: date
            )
        case .allDone(let count):
            return .init(
                id: HomeNow.allDoneID, priority: .generalFocus, title: String(localized: "All done"),
                detail: String(localized: "\(count) of \(count) today"),
                primaryActionTitle: String(localized: "Close the day"), generatedAt: date
            )
        }
    }

    /// Also the identifier "Hide for today" is remembered under.
    nonisolated static func doseHeroID(_ id: UUID) -> String { "care:\(id.uuidString)" }
}

extension AdaptiveHome {
    /// Rebuilt per use; `nowRevision` is what the minute clock bumps.
    var currentNow: HomeNow? {
        _ = nowRevision
        let snapshot = projectionAdapter.snapshot
        return lifeOSStore.now(
            permitsSensitiveContent: permitsSensitiveHomeContent && router.dashboardMode != .work,
            isDoseHidden: { store.hidesSuggestion(HomeLifeOSProjectionStore.doseHeroID($0)) },
            finishedCount: snapshot.finishedTaskCount,
            hasFinishedTasks: snapshot.completionRate > 0, firstAction: firstAction, selection: stacks.now
        )
    }

    /// The minute changes facts and eligibility. Only a real return resets
    /// which still-eligible record is visible.
    func followNow() async {
        while Task.isCancelled == false {
            let second = HomeReferenceClock.now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60)
            try? await Task.sleep(for: .seconds(60 - second))
            guard Task.isCancelled == false else { return }
            nowRevision &+= 1
        }
    }
}

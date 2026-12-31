import Combine
import Foundation
import SwiftUI
import LifeBoardContracts
import LifeBoardDomain
import Observation

/// Identity survives a change of title, time, priority or progress.
enum HomeNowID: Hashable {
    case focus(UUID), event(String), dose(UUID), task(UUID), routine(UUID)
    case empty, done

    init(_ choice: NowSelector.Choice) {
        switch choice {
        case .focusRunning(let focus), .focusEnded(let focus): self = .focus(focus.sessionID)
        case .event(let event): self = .event(event.id)
        case .dose(let dose): self = .dose(dose.id)
        case .task(let task): self = .task(task.id)
        case .routine(let routine): self = .routine(routine.id)
        case .nothingPlanned: self = .empty
        case .allDone: self = .done
        }
    }
}

/// Never retain the records themselves. Even the first render after removal
/// or a privacy change must resolve the selection against the new input.
struct HomeStackSelection<ID: Hashable>: Equatable {
    private(set) var selected: ID?

    func visible(in ids: [ID]) -> ID? {
        if let selected, ids.contains(selected) { return selected }
        return ids.first
    }

    mutating func update(_ ids: [ID], recommend: Bool = false) {
        selected = recommend ? ids.first : visible(in: ids)
    }

    mutating func turn(_ step: Int, from id: ID, among ids: [ID]) {
        guard ids.count > 1, visible(in: ids) == id, let index = ids.firstIndex(of: id) else { return }
        selected = ids[(index + ids.count + step % ids.count) % ids.count]
    }
}

@MainActor
@Observable
final class HomeCardStacks {
    var now = HomeStackSelection<HomeNowID>()
    var deadlines = HomeStackSelection<UUID>()
    var detailID: UUID?
    var showsAll = false
    var isPaging = false
    var isStarting = false
    var hasReaderFocus = false
    var deadlineReaderFocus = false
    var lastSelectionGeneration: UInt64?
    var calendarIDs = Set(WorkspacePreferencesStore.shared.load().selectedCalendarIDs)
    private(set) var orderedAt: Date?
    private(set) var needsRecommendation = true
    private(set) var loaded = false

    func leave() {
        needsRecommendation = true
        loaded = false
    }

    func finishedRead() { loaded = true }

    /// A read may finish while an entity, Eva or a sheet covers Home.
    /// A transient inactive scene does not start another visit.
    func recommendIfNeeded(nowIDs: [HomeNowID], deadlineIDs: [UUID], at date: Date, visible: Bool) {
        guard visible, needsRecommendation, loaded, !isPaging, !isStarting, !hasReaderFocus,
              !deadlineReaderFocus, !DeadlinePlanAction.shared.isBusy else { return }
        now.update(nowIDs, recommend: true)
        deadlines.update(deadlineIDs, recommend: true)
        if !showsAll, detailID != deadlines.selected { detailID = nil }
        orderedAt = date
        needsRecommendation = false
    }

    /// An explicit choice during the initial load wins over any slower provider.
    func choseCard(at date: Date) {
        if orderedAt == nil { orderedAt = date }
        needsRecommendation = false
    }
}

enum HomeDeadlineOrder {
    /// Nearest upcoming time today, then oldest arrived deadline, then
    /// date-only work for today. A start time is never a deadline.
    static func ordered(
        _ tasks: [PlanningTaskSummary], now: Date, calendar: Calendar = .current
    ) -> [PlanningTaskSummary] {
        let start = calendar.startOfDay(for: now)
        let ordered = tasks.sorted(by: HomeTaskAgendaProjection.taskOrder)
        var upcoming: [PlanningTaskSummary] = []
        var earlier: [PlanningTaskSummary] = []
        var untimed: [PlanningTaskSummary] = []
        for task in ordered {
            guard let due = task.dueDate else { continue }
            if due >= start && TaskScheduleNormalizer.isDateOnly(due, calendar: calendar) {
                untimed.append(task)
            } else if due > now {
                upcoming.append(task)
            } else {
                earlier.append(task)
            }
        }
        return upcoming + earlier + untimed
    }
}

struct HomeDeadlineFacts {
    let label: String
    let time: String?

    init(due: Date, now: Date, calendar: Calendar = .current) {
        if calendar.isDate(due, inSameDayAs: now) {
            label = String(localized: "Due today")
        } else if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
                  calendar.isDate(due, inSameDayAs: yesterday) {
            label = String(localized: "Due yesterday")
        } else {
            let date = HomeTaskAgendaDatePicker.title(for: due, now: now, calendar: calendar)
            label = String(localized: "Due \(date)")
        }
        time = TaskScheduleNormalizer.isDateOnly(due, calendar: calendar) ? nil : due.formatted(
            Date.FormatStyle(date: .omitted, time: .shortened, locale: calendar.locale ?? .autoupdatingCurrent,
                             calendar: calendar, timeZone: calendar.timeZone)
        )
    }

    /// The same gaps as Plan, clipped to the interval before the deadline.
    /// Never infer availability from a failed, stale or unselected calendar.
    static func freeTime(
        before due: Date, now: Date, plan: PlanDaySnapshot?, calendar: Calendar = .current
    ) -> TimeInterval? {
        guard due > now, calendar.isDate(due, inSameDayAs: now), let plan,
              plan.calendarAuthorization == .authorized, case .fresh = plan.calendarState,
              plan.day == PlanningDay(date: now, timeZone: calendar.timeZone, calendar: calendar),
              !plan.workingIntervals.isEmpty else { return nil }
        return plan.freeWindows.reduce(0) { total, gap in
            total + max(0, min(due, gap.endAt).timeIntervalSince(max(now, gap.startAt)))
        }
    }
}

extension AdaptiveHome {
    var deadlineTasks: [PlanningTaskSummary] {
        let date = lifeOSStore.presentationDate
        let agenda = lifeOSStore.taskAgenda
        if Calendar.current.isDate(agenda.selectedDate, inSameDayAs: date) {
            return agenda.unplannedDeadlines
        }
        // The picker changes the task card, never the day the stacks are about.
        return TodaysOpenTasks.unplannedDeadlines(in: lifeOSStore.planningTasks, through: date)
    }

    private var homeInFront: Bool {
        router.selectedDestination == .home
            && router.path(for: .home).isEmpty && router.evaSheetRequest == nil && router.activeAlert == nil
            && captureRouter.activeRequest == nil && contextReasonCandidate == nil && !store.isCustomizing
            && !showsMoodDial && !store.showsGallery
    }

    private var visibleForRecommendation: Bool {
        homeInFront && rootActivity.performsContinuousWork && scenePhase == .active
            && !isScrolling && !stacks.hasReaderFocus && !stacks.deadlineReaderFocus
            && !stacks.isPaging && !stacks.isStarting && !DeadlinePlanAction.shared.isBusy
    }

    func canShowFeatureHint(_ context: HomeSlotContext) -> Bool {
        homeInFront && context.stage != .repair && context.stage != .rest
            && lifeOSStore.loadState == .loaded && lifeOSStore.activeFocusSession == nil
            && lifeOSStore.taskMutationError == nil && store.errorMessage == nil && router.shellReceipt == nil
            && contextSuppressionReceipt == nil && !repairReceiptIsShowing && !showsFastEndReceipt
            && DurableReceiptStore.shared.latest(for: .home) == nil
    }

    func recommendIfVisible() {
        guard stacks.needsRecommendation, stacks.loaded, visibleForRecommendation else { return }
        let now = lifeOSStore.presentationDate
        let ids = HomeDeadlineOrder.ordered(deadlineTasks, now: now).map(\.id)
        stacks.recommendIfNeeded(nowIDs: currentNow?.pages ?? [], deadlineIDs: ids, at: now, visible: true)
        stacks.lastSelectionGeneration = router.selectionGeneration
    }

    func stackLifecycle(now: HomeNow?) -> some ViewModifier {
        AdaptiveHomeChain { content in
            content
                .onChange(of: now?.pages, initial: true) { _, ids in stacks.now.update(ids ?? []) }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background { stacks.leave() }
                }
                .onChange(of: router.selectionGeneration, initial: true) { _, generation in
                    if router.selectedDestination != .home || stacks.lastSelectionGeneration != generation {
                        stacks.leave()
                    }
                }
                .onChange(of: visibleForRecommendation) { _, visible in
                    if visible { recommendIfVisible() }
                }
                .onReceive(NotificationCenter.default.publisher(for: WorkspacePreferencesStore.didChangeNotification)
                    .receive(on: DispatchQueue.main)) { _ in refreshCalendarScope() }
        }
    }

    func refreshCalendarScope() {
        let selected = Set(WorkspacePreferencesStore.shared.load().selectedCalendarIDs)
        guard stacks.calendarIDs != selected else { return }
        stacks.calendarIDs = selected
        contextReasonCandidate = nil
        lifeOSStore.invalidateCalendarScope()
        store.refreshContext(candidates: [], permitsSensitiveHomeContent: false, force: true)
    }

    func nowPager(for now: HomeNow?) -> HomeStackPager? {
        guard let now, now.pages.count > 1, let index = now.pages.firstIndex(of: now.pageID) else { return nil }
        return HomeStackPager(kind: .now, index: index, count: now.pages.count, stacks: stacks) { step in
            guard let current = currentNow, current.pageID == now.pageID, !stacks.isStarting else { return }
            stacks.choseCard(at: lifeOSStore.presentationDate)
            stacks.now.turn(step, from: now.pageID, among: current.pages)
            Haptic.pick.play()
        }
    }
}

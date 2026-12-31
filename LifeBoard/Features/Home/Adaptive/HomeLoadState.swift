import SwiftUI
import LifeBoardDomain

/// Whether Home has read today yet. "Not loaded" and "couldn't load" are never
/// drawn as an empty day.
enum HomeLoadState: Equatable {
    case loading, loaded, failed

    /// A failure outranks earlier content: the rows stay, but Home says they
    /// could not be refreshed. A retry before anything has loaded is loading.
    static func resolve(hasLoadedCore: Bool, isLoading: Bool, coreFailed: Bool) -> HomeLoadState {
        if isLoading, hasLoadedCore == false { return .loading }
        if coreFailed { return .failed }
        return hasLoadedCore ? .loaded : .loading
    }

    /// The top card's own state. A real hero stays up through a failed refresh;
    /// without one, tasks alone cannot say the day is empty until the plan is in.
    static func resolveHero(day: HomeLoadState, hasHero: Bool, awaitsPlan: Bool) -> HomeLoadState {
        if hasHero { return .loaded }
        return day == .loaded && awaitsPlan ? .loading : day
    }
}

extension HomeLifeOSProjectionStore {
    var loadState: HomeLoadState {
        .resolve(
            hasLoadedCore: hasLoadedCore,
            isLoading: isLoading,
            // Without a planning store there is nothing that could load.
            coreFailed: loadFailed || (planningRepository == nil && hasLoadedCore == false)
        )
    }

    /// Tasks publish before the calendar and time blocks do. Until the first
    /// plan arrives, "nothing" is not known yet. Not tied to `isLoading`: a
    /// superseded first pass can publish tasks and Track but no plan, and the
    /// pass that follows it no longer counts as loading.
    var isAwaitingFirstPlan: Bool {
        guard planningRepository != nil, !loadFailed else { return false }
        guard let planSnapshot, let day = planSnapshot.day.startDate(calendar: .current) else { return true }
        return !Calendar.current.isDate(day, inSameDayAs: presentationDate)
    }

    /// Home's own load. One `load` is one read: a task saved during it rejects
    /// the plan, so a Home with no plan yet asks once more, for a fresh read.
    func loadForHome(isCurrent: @escaping @MainActor () -> Bool) async {
        await load(isCurrent: isCurrent)
        guard isAwaitingFirstPlan, isCurrent() else { return }
        await load(isCurrent: isCurrent)
    }

    func heroLoadState(for now: HomeNow?) -> HomeLoadState {
        .resolveHero(day: loadState, hasHero: now?.isNextStep ?? false, awaitsPlan: isAwaitingFirstPlan)
    }

    /// Nothing was planned today, as opposed to everything planned being done.
    func isNothingPlannedToday(hasFinishedTasks: Bool) -> Bool {
        guard loadState == .loaded, !isAwaitingFirstPlan,
              Calendar.current.isDate(taskAgendaDate, inSameDayAs: presentationDate), let planSnapshot,
              hasFinishedTasks == false, lastCompletedTask == nil else { return false }
        let now = presentationDate
        return planSnapshot.plannedTasks.isEmpty
            && planSnapshot.blocks.isEmpty
            && HomeTaskAgendaProjection.build(tasks: planningTasks, selectedDate: now, now: now).dueTasks.isEmpty
            && HomeTodayStorySection.upNextItems(lifeOSStore: self, now: now).isEmpty
    }

    /// Records which cards the finished load pass could not refresh.
    func recordLoadOutcome(_ inputs: HomeProjectionInputs) {
        projectionFailures.subtract([.focusNow, .tasks, .scheduleCapacity, .compactTimeline, .lifeSnapshot])
        if inputs.trackFailed { projectionFailures.insert(.lifeSnapshot) }
        if inputs.planFailed { projectionFailures.formUnion([.focusNow, .tasks, .scheduleCapacity, .compactTimeline, .lifeSnapshot]) }
        if loadFailed != inputs.planFailed { loadFailed = inputs.planFailed }
    }
}

extension EnvironmentValues {
    /// Home's canonical projection, for cards that need to know whether today
    /// had tasks. Passed by reference so only the reading card observes it.
    @Entry var homeDayProjection: HomeProjectionCoordinator? = nil
}

/// Home's one message for a day that could not be read. Draws nothing otherwise.
struct HomeLoadFailureNotice: View {
    let lifeOSStore: HomeLifeOSProjectionStore
    var density: StatusSurface.Density = .standard

    var body: some View {
        if lifeOSStore.loadState == .failed {
            StatusSurface(
                state: .recoverableError,
                title: String(localized: "Couldn’t load today."),
                message: "",
                density: density,
                actionTitle: lifeOSStore.planningRepository == nil ? nil : String(localized: "Try again"),
                action: lifeOSStore.planningRepository == nil ? nil : { Task { await lifeOSStore.load() } }
            )
        }
    }
}

/// The top card before the first load: no title to act on, so no button.
struct HomeHeroLoadingContent: View {
    let palette: DaypartPalette

    var body: some View {
        Text("Loading…")
            .lifeboardFont(.headline)
            .foregroundStyle(palette.color(for: .foregroundSecondary))
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
            .accessibilityIdentifier("home.hero")
    }
}

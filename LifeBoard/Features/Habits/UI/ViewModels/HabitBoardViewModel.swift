import Foundation

@MainActor
public final class HabitBoardViewModel: ObservableObject {
    @Published public private(set) var boardRows: [HabitBoardRowPresentation] = []
    /// The same habits up to today, whatever window the board is paged to. The
    /// Day lens logs today, so it never reads a past week.
    @Published private(set) var currentRows: [HabitBoardRowPresentation] = []
    @Published public private(set) var aggregateDays: [HabitBoardAggregateDay] = []
    @Published private(set) var weekScore = HabitBoardWeekScore.nothingDue
    @Published public private(set) var libraryRows: [HabitLibraryRow] = []
    /// Long-window rows (≈6 months) that back the Graph lens. Loaded lazily the
    /// first time Graph mode is opened so the default Day/Week lenses stay light.
    @Published public private(set) var graphRows: [HabitBoardRowPresentation] = []
    @Published public private(set) var isLoading = false
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var endingOn: Date
    @Published public private(set) var viewportColumnCount: Int
    @Published public private(set) var historySpan: Int

    private let getHabitLibraryUseCase: GetHabitLibraryUseCase
    private let getHabitHistoryUseCase: GetHabitHistoryUseCase
    private let resolveHabitOccurrenceUseCase: ResolveHabitOccurrenceUseCase?
    private let logHabitAmountUseCase: LogHabitAmountUseCase?
    private let resetHabitOccurrenceUseCase: ResetHabitOccurrenceUseCase?
    /// Today's logged amount per amount habit, for the Day lens rings.
    @Published public private(set) var todayAmounts: [UUID: Double] = [:]
    /// Habits being logged right now, so a second tap cannot double-log.
    @Published public private(set) var loggingHabitIDs: Set<UUID> = []
    /// Until then the board is loading, not empty.
    private(set) var hasLoadedOnce = false
    private var hasLoadedGraph = false
    private let graphSpan = 182
    private var latestHistoryByHabitID: [UUID: [HabitDayMark]] = [:]
    private var refreshGeneration = 0

    /// Library row backing a board/graph row, for group-by and scope resolution.
    public func libraryRow(for habitID: UUID) -> HabitLibraryRow? {
        libraryRows.first(where: { $0.habitID == habitID })
    }

    public init(
        getHabitLibraryUseCase: GetHabitLibraryUseCase,
        getHabitHistoryUseCase: GetHabitHistoryUseCase,
        resolveHabitOccurrenceUseCase: ResolveHabitOccurrenceUseCase? = nil,
        logHabitAmountUseCase: LogHabitAmountUseCase? = nil,
        resetHabitOccurrenceUseCase: ResetHabitOccurrenceUseCase? = nil,
        endingOn: Date = Date(),
        viewportColumnCount: Int = 7,
        historySpan: Int = 28
    ) {
        self.getHabitLibraryUseCase = getHabitLibraryUseCase
        self.getHabitHistoryUseCase = getHabitHistoryUseCase
        self.resolveHabitOccurrenceUseCase = resolveHabitOccurrenceUseCase
        self.logHabitAmountUseCase = logHabitAmountUseCase
        self.resetHabitOccurrenceUseCase = resetHabitOccurrenceUseCase
        self.endingOn = endingOn
        let resolvedViewport = max(1, viewportColumnCount)
        self.viewportColumnCount = resolvedViewport
        self.historySpan = max(historySpan, resolvedViewport)
    }

    /// Logging on the board. The board used to be view-only — every tap opened
    /// detail, and the only place to check a habit off was a Home row.
    public var canLogFromBoard: Bool { resolveHabitOccurrenceUseCase != nil }

    /// The action "done for today" means for this habit: complete a build habit,
    /// record a clean day for a quit habit.
    public func todayAction(for habitID: UUID) -> HabitOccurrenceAction {
        libraryRow(for: habitID)?.kind == .negative ? .abstained : .complete
    }

    @discardableResult
    public func logToday(habitID: UUID) async -> Bool {
        guard let resolveHabitOccurrenceUseCase, loggingHabitIDs.contains(habitID) == false else { return false }
        loggingHabitIDs.insert(habitID)
        defer { loggingHabitIDs.remove(habitID) }
        let action = todayAction(for: habitID)
        let result: Result<Void, Error> = await withCheckedContinuation { continuation in
            resolveHabitOccurrenceUseCase.execute(habitID: habitID, action: action, on: Date()) {
                continuation.resume(returning: $0)
            }
        }
        switch result {
        case .success:
            refresh()
            Self.postDailyCommitment(habitID: habitID)
            return true
        case .failure(let error):
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// A completion that persisted is a commitment; `FirstLightGate` decides
    /// whether it is the day's first. Resets and partial amounts never post.
    static func postDailyCommitment(habitID: UUID) {
        NotificationCenter.default.post(
            name: .lifeboardDailyCommitment,
            object: nil,
            userInfo: ["habitID": habitID.uuidString, FirstLightCommitment.sourceKey: FirstLightCommitment.Source.habit.rawValue]
        )
    }

    /// A slip on a quit habit, recorded for today. Lapse-only habits are clean
    /// by default and never asked for a daily tap; this is the one thing a
    /// person records. Undo is `resetToday`. Never posts a daily commitment.
    @discardableResult
    public func logLapse(habitID: UUID) async -> Bool {
        guard let resolveHabitOccurrenceUseCase, loggingHabitIDs.contains(habitID) == false else { return false }
        loggingHabitIDs.insert(habitID)
        defer { loggingHabitIDs.remove(habitID) }
        let result: Result<Void, Error> = await withCheckedContinuation { continuation in
            resolveHabitOccurrenceUseCase.execute(habitID: habitID, action: .lapsed, on: Date()) {
                continuation.resume(returning: $0)
            }
        }
        switch result {
        case .success:
            refresh()
            return true
        case .failure(let error):
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// How Home presents and logs a habit; the board rows carry neither kind
    /// nor tracking mode, so this reads the library row behind them.
    public func homeKind(for habitID: UUID) -> HomeHabitKind {
        HomeHabitKind.resolve(
            kind: libraryRow(for: habitID)?.kind ?? .positive,
            trackingMode: libraryRow(for: habitID)?.trackingMode ?? .dailyCheckIn,
            hasAmountTarget: amountTarget(for: habitID) != nil
        )
    }

    /// "2 of 3 this week" for a weekly or monthly goal.
    func periodProgress(for habitID: UUID) -> HomeHabitCopy.PeriodProgress? {
        guard let goal = HabitPeriodGoal(libraryRow(for: habitID)?.targetConfig) else { return nil }
        let marks = latestHistoryByHabitID[habitID] ?? libraryRow(for: habitID)?.last14Days ?? []
        let done = goal.daysDone(in: marks, on: Date(), calendar: calendar)
        return .init(text: goal.progressText(done: done), isMet: done >= goal.count)
    }

    /// Undo for a check-in: today goes back to not done.
    @discardableResult
    public func resetToday(habitID: UUID) async -> Bool {
        guard let resetHabitOccurrenceUseCase else { return false }
        let result: Result<Void, Error> = await withCheckedContinuation { continuation in
            resetHabitOccurrenceUseCase.execute(habitID: habitID, on: Date()) { continuation.resume(returning: $0) }
        }
        switch result {
        case .success:
            refresh()
            return true
        case .failure(let error):
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// The amount target a habit is logged against, if it has one.
    public func amountTarget(for habitID: UUID) -> HabitTarget? {
        guard let target = libraryRow(for: habitID)?.targetConfig?.effectiveTarget,
              HabitAmountRule.target(for: target) != nil else { return nil }
        return target
    }

    /// The small version of an amount habit, when it has one.
    public func smallAmount(for habitID: UUID) -> Double? {
        guard let config = libraryRow(for: habitID)?.targetConfig, config.minimumTarget != nil,
              let full = HabitAmountRule.target(for: config.effectiveTarget),
              let small = HabitAmountRule.countingAmount(for: config), small < full else { return nil }
        return small
    }

    /// Log part of an amount from the board. Returns once it is saved, so the
    /// ring only celebrates a completion that persisted.
    @discardableResult
    public func logAmount(habitID: UUID, change: HabitAmountChange) async -> Bool {
        guard let logHabitAmountUseCase else { return false }
        do {
            let receipt = try await logHabitAmountUseCase.execute(habitID: habitID, change: change)
            todayAmounts[habitID] = receipt.after
            if receipt.resolvedNow || receipt.unresolvedNow { refresh() }
            if receipt.resolvedNow { Self.postDailyCommitment(habitID: habitID) }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func loadTodayAmounts(for rows: [HabitLibraryRow]) {
        guard let logHabitAmountUseCase else { return }
        let amountHabitIDs = rows.compactMap { row -> UUID? in
            guard let target = row.targetConfig?.effectiveTarget, HabitAmountRule.target(for: target) != nil else { return nil }
            return row.habitID
        }
        Task { @MainActor [weak self] in
            var amounts: [UUID: Double] = [:]
            for habitID in amountHabitIDs {
                amounts[habitID] = await logHabitAmountUseCase.currentAmount(habitID: habitID)
            }
            self?.todayAmounts = amounts
        }
    }

    public func loadIfNeeded() {
        guard hasLoadedOnce == false else { return }
        refresh()
    }

    public func clearError() {
        errorMessage = nil
    }

    public func refresh() {
        hasLoadedOnce = true
        refreshGeneration += 1
        let generation = refreshGeneration
        isLoading = true
        errorMessage = nil
        hasLoadedGraph = false

        getHabitLibraryUseCase.execute(includeArchived: false) { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard generation == self.refreshGeneration else { return }
                switch result {
                case .failure(let error):
                    self.isLoading = false
                    self.errorMessage = error.localizedDescription
                case .success(let rows):
                    let activeRows = rows.filter { !$0.isArchived && !$0.isPaused }
                    self.libraryRows = activeRows
                    self.loadTodayAmounts(for: activeRows)
                    self.loadHistory(for: activeRows, generation: generation)
                }
            }
        }
    }

    public func moveWindow(byDays offset: Int) {
        endingOn = HabitBoardWindow.end(moving: endingOn, byDays: offset, now: Date(), calendar: calendar)
        refresh()
    }

    /// Whether a later window exists.
    var canMoveForward: Bool { window.daysBack > 0 }

    private var window: HabitBoardWindow { HabitBoardWindow(endingOn: endingOn, now: Date(), calendar: calendar) }

    private var calendar: Calendar { .habitWeek(weekStartsOn: WorkspacePreferencesStore.shared.load().weekStartsOn) }

    public func configureViewport(columnCount: Int, historySpan: Int) {
        let resolvedViewport = max(1, columnCount)
        let resolvedHistorySpan = max(historySpan, resolvedViewport)
        let changed = viewportColumnCount != resolvedViewport || self.historySpan != resolvedHistorySpan
        guard changed else { return }

        viewportColumnCount = resolvedViewport
        self.historySpan = resolvedHistorySpan

        guard hasLoadedOnce else { return }
        refresh()
    }

    public func row(for habitID: UUID) -> HabitLibraryRow? {
        libraryRows.first(where: { $0.habitID == habitID })
    }

    /// Lazily loads the ≈6-month window that backs the Graph lens. Safe to call
    /// repeatedly; it no-ops once loaded and re-arms after any `refresh()`.
    public func loadGraphIfNeeded() {
        guard hasLoadedGraph == false, libraryRows.isEmpty == false else { return }
        hasLoadedGraph = true
        let rows = libraryRows
        let generation = refreshGeneration
        let window = self.window
        let span = graphSpan

        getHabitHistoryUseCase.execute(
            habitIDs: rows.map(\.habitID),
            endingOn: window.today,
            dayCount: window.span(span)
        ) { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard generation == self.refreshGeneration else { return }
                switch result {
                case .failure:
                    // Leave graphRows empty so the view shows an honest "collecting" state.
                    self.hasLoadedGraph = false
                case .success(let windows):
                    let historyByHabitID = windows.reduce(into: [UUID: [HabitDayMark]]()) { partial, window in
                        partial[window.habitID] = window.marks
                    }
                    let calendar = self.calendar
                    self.graphRows = rows.map { row in
                        HabitBoardPresentationBuilder.row(
                            for: row, marks: historyByHabitID[row.habitID] ?? row.last14Days,
                            window: window, dayCount: span, calendar: calendar
                        )
                    }
                }
            }
        }
    }

    private func loadHistory(for rows: [HabitLibraryRow], generation: Int) {
        guard rows.isEmpty == false else {
            boardRows = []
            currentRows = []
            aggregateDays = []
            weekScore = .nothingDue
            isLoading = false
            return
        }

        getHabitHistoryUseCase.execute(
            habitIDs: rows.map(\.habitID),
            endingOn: window.today,
            // At least a month, so "of 12 this month" can see its first days.
            dayCount: window.span(max(historySpan, 31))
        ) { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard generation == self.refreshGeneration else { return }
                self.isLoading = false
                switch result {
                case .failure(let error):
                    self.errorMessage = error.localizedDescription
                    self.rebuildPresentations(using: [:])
                case .success(let windows):
                    let historyByHabitID = windows.reduce(into: [UUID: [HabitDayMark]]()) { partial, window in
                        partial[window.habitID] = window.marks
                    }
                    self.latestHistoryByHabitID = historyByHabitID
                    self.rebuildPresentations(using: historyByHabitID)
                }
            }
        }
    }

    private func rebuildPresentations(using historyByHabitID: [UUID: [HabitDayMark]]) {
        let calendar = self.calendar
        let window = self.window
        let today = HabitBoardWindow(endingOn: window.today, now: window.today, calendar: calendar)
        func rows(in window: HabitBoardWindow) -> [HabitBoardRowPresentation] {
            libraryRows.map { row in
                HabitBoardPresentationBuilder.row(
                    for: row, marks: historyByHabitID[row.habitID] ?? row.last14Days,
                    window: window, dayCount: max(historySpan, viewportColumnCount),
                    visibleCount: viewportColumnCount, calendar: calendar
                )
            }
            .sorted(by: HabitBoardPresentationBuilder.boardOrder)
        }

        boardRows = rows(in: window)
        currentRows = window == today ? boardRows : rows(in: today)
        aggregateDays = HabitBoardPresentationBuilder.aggregateDays(
            from: boardRows,
            dayCount: viewportColumnCount
        )
        let goals: [UUID: HabitPeriodGoal] = libraryRows.reduce(into: [:]) { $0[$1.habitID] = HabitPeriodGoal($1.targetConfig) }
        weekScore = HabitBoardPresentationBuilder.weekScore(rows: boardRows, goals: goals, today: window.today, calendar: calendar)
        if window.daysBack > 0, let first = aggregateDays.first?.date, let last = aggregateDays.last?.date {
            weekScore.title = HabitBoardRangeTitle.text(from: first, to: last, now: window.today, calendar: calendar, locale: .current)
        }
    }
}

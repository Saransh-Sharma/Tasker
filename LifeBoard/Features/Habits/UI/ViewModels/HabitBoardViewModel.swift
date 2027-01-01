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
    /// Paused habits ask for nothing today, so no lens lists them. They stay
    /// one fold away.
    @Published private(set) var pausedHabits: [PausedHabit] = []
    /// Grows with every history read, so the streaks are read again after it.
    @Published private(set) var historyVersion = 0
    /// How the streak rule judged each habit's days. Empty until read.
    private var streaks: [UUID: HabitStreakReading] = [:]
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
    /// What the last log saved, until it is undone or dismissed.
    @Published var logReceipt: HabitLogReceipt?
    /// Habits being logged right now, so a second tap cannot double-log.
    @Published public private(set) var loggingHabitIDs: Set<UUID> = []
    /// Until then the board is loading, not empty.
    private(set) var hasLoadedOnce = false
    private var hasLoadedGraph = false
    private let graphSpan = 182
    private var latestHistoryByHabitID: [UUID: [HabitDayMark]] = [:]
    private var refreshGeneration = 0
    /// Longest streak first when the board opens, then fixed: a log changes a
    /// streak, and rows must not move under the finger that made it.
    private var rowOrder: [UUID] = []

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
    public var canLogFromBoard: Bool { logger != nil }

    private var logger: HabitTodayLogger? {
        guard let resolveHabitOccurrenceUseCase, let resetHabitOccurrenceUseCase else { return nil }
        return HabitTodayLogger(
            library: getHabitLibraryUseCase, history: getHabitHistoryUseCase,
            resolve: resolveHabitOccurrenceUseCase, reset: resetHabitOccurrenceUseCase, amounts: logHabitAmountUseCase
        )
    }

    /// Logs from a ring, a menu or a typed amount. Returns once it is saved,
    /// with `logReceipt` saying what was saved.
    @discardableResult
    func log(habitID: UUID, change: HabitAmountChange) async -> Bool {
        await save(habitID) { logger, row in try await logger.log(row, change: change) }
    }

    /// A slip on a quit habit, recorded for today. Lapse-only habits are clean
    /// by default and never asked for a daily tap; this is the one thing a
    /// person records.
    @discardableResult
    func logSlip(habitID: UUID) async -> Bool {
        await save(habitID) { logger, row in try await logger.logSlip(row) }
    }

    /// Today becomes a day off: Track's swipe left.
    @discardableResult
    func skipToday(habitID: UUID) async -> Bool {
        await save(habitID) { logger, row in try await logger.skip(row) }
    }

    /// Puts the day back exactly as it was. A reversal that did not save says
    /// so and keeps Undo within reach.
    @discardableResult
    func undo(_ receipt: HabitLogReceipt) async -> Bool {
        let undone = await save(receipt.habitID) { logger, row in
            try await logger.restore(receipt.before, of: row)
            return nil
        }
        if undone {
            if let token = receipt.actionID { RetentionPilot.shared.undo(token) }
            logReceipt = nil
            todayAmounts[receipt.habitID] = receipt.before.amount
        } else {
            errorMessage = nil
            logReceipt = receipt.undoFailed
        }
        return undone
    }

    /// Takes a slip back from a menu, after its receipt may have gone.
    @discardableResult
    func clearToday(habitID: UUID) async -> Bool {
        let before = HabitLogSnapshot(day: Date(), state: .none, amount: 0)
        let cleared = await save(habitID) { logger, row in
            try await logger.restore(before, of: row)
            return nil
        }
        if cleared, logReceipt?.habitID == habitID { logReceipt = nil }
        return cleared
    }

    private func save(
        _ habitID: UUID,
        _ write: @MainActor (HabitTodayLogger, HabitLibraryRow) async throws -> HabitLogReceipt?
    ) async -> Bool {
        guard let logger, let row = libraryRow(for: habitID), loggingHabitIDs.contains(habitID) == false else { return false }
        loggingHabitIDs.insert(habitID)
        defer { loggingHabitIDs.remove(habitID) }
        do {
            let receipt = try await write(logger, row)
            if let receipt {
                receipt.recordManualCheckIn()
                logReceipt = receipt
                if amountTarget(for: habitID) != nil { todayAmounts[habitID] = receipt.amount }
            }
            refresh()
            if receipt?.countsNow == true { Self.postDailyCommitment(habitID: habitID) }
            return true
        } catch {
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

        getHabitLibraryUseCase.executeSplit { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard generation == self.refreshGeneration else { return }
                switch result {
                case .failure(let error):
                    self.isLoading = false
                    self.errorMessage = error.localizedDescription
                case .success(let library):
                    self.libraryRows = library.active
                    self.pausedHabits = library.paused
                    self.loadTodayAmounts(for: library.active)
                    self.loadHistory(for: library.active, generation: generation)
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
                        ).reading(self.streaks[row.habitID], today: window.today, calendar: calendar)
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
                    self.historyVersion += 1
                    self.rebuildPresentations(using: historyByHabitID)
                }
            }
        }
    }

    /// The board, habit detail and "How streaks work" show the same days: a gap
    /// nobody was asked about is a day off on all three, not a cover used.
    func readStreaks(with reader: HabitRunReader?) async {
        guard let reader, latestHistoryByHabitID.isEmpty == false,
              let read = try? await reader.readings(for: Array(latestHistoryByHabitID.keys)),
              Task.isCancelled == false, read != streaks else { return }
        streaks = read
        rebuildPresentations(using: latestHistoryByHabitID)
        let today = window.today
        graphRows = graphRows.map { $0.reading(read[$0.habitID], today: today, calendar: calendar) }
    }

    private func rebuildPresentations(using historyByHabitID: [UUID: [HabitDayMark]]) {
        let calendar = self.calendar
        let window = self.window
        let today = HabitBoardWindow(endingOn: window.today, now: window.today, calendar: calendar)
        let ranked = libraryRows.sorted(by: HabitBoardPresentationBuilder.boardOrder).map(\.habitID)
        rowOrder = HomeHabitsTodayOrder.merged(rowOrder, with: ranked)
        let rowOrder = self.rowOrder
        func rows(in window: HabitBoardWindow) -> [HabitBoardRowPresentation] {
            HomeHabitsTodayOrder.stable(libraryRows.map { row in
                HabitBoardPresentationBuilder.row(
                    for: row, marks: historyByHabitID[row.habitID] ?? row.last14Days,
                    window: window, dayCount: max(historySpan, viewportColumnCount),
                    visibleCount: viewportColumnCount, calendar: calendar
                ).reading(streaks[row.habitID], today: window.today, calendar: calendar)
            }, order: rowOrder)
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

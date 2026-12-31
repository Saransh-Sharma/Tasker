import Foundation
import LifeBoardDomain

extension StoredWeeklyFlowRepository.Sources {
    /// The app's own readers for the lines of the week.
    static func live(
        habitLibrary: GetHabitLibraryUseCase,
        habitHistory: GetHabitHistoryUseCase,
        focus: any FocusExecutionCoordinator,
        moods: any PhaseIIRepository,
        gamification: GamificationService?,
        calendar: Calendar = .current
    ) -> Self {
        Self(
            habits: { week in
                await habits(in: week, library: habitLibrary, history: habitHistory, calendar: calendar)
            },
            focus: { week in
                let sessions = (try? await focus.sessions(since: week.start)) ?? []
                return sessions.compactMap { session in
                    guard let ended = session.endedAt,
                          session.startedAt >= week.start, session.startedAt < week.end else { return nil }
                    return .init(id: session.id, at: session.startedAt, duration: session.focusedDuration(at: ended))
                }
            },
            moods: { week in
                let checkIns = (try? await moods.fetchMoodCheckIns(from: week.start, to: week.end)) ?? []
                return checkIns
                    .filter { $0.createdAt >= week.start && $0.createdAt < week.end }
                    .map { .init(id: $0.id, day: $0.createdAt, mood: $0.mood) }
            },
            reviewSaved: { weekStart, putAside in
                let categories: [XPActionCategory] = putAside > 0 ? [.weeklyReview, .weeklyCarryCleanup] : [.weeklyReview]
                for category in categories {
                    gamification?.recordEvent(context: XPEventContext(
                        category: category,
                        source: .manual,
                        completedAt: Date(),
                        fromDay: XPCalculationService.periodKey(for: weekStart)
                    )) { _ in }
                }
            },
            noteSaved: { note in
                gamification?.recordEvent(context: XPEventContext(
                    category: .reflectionCapture,
                    source: .manual,
                    taskID: note.linkedTaskID,
                    habitID: note.linkedHabitID,
                    completedAt: Date()
                )) { _ in }
            }
        )
    }

    private static func habits(
        in week: DateInterval,
        library: GetHabitLibraryUseCase,
        history: GetHabitHistoryUseCase,
        calendar: Calendar
    ) async -> [WeeklyRecords.Habit] {
        let rows: [HabitLibraryRow] = (try? await withCheckedThrowingContinuation { continuation in
            library.execute(includeArchived: false) { continuation.resume(with: $0) }
        }) ?? []
        guard rows.isEmpty == false,
              let lastDay = calendar.date(byAdding: .day, value: -1, to: week.end) else { return [] }
        let windows: [HabitHistoryWindow] = (try? await withCheckedThrowingContinuation { continuation in
            history.execute(habitIDs: rows.map(\.habitID), endingOn: lastDay, dayCount: 7) {
                continuation.resume(with: $0)
            }
        }) ?? []
        let daysDone = Dictionary(
            windows.map { window in
                (window.habitID, window.marks.filter {
                    $0.state == .success && $0.date >= week.start && $0.date < week.end
                }.count)
            },
            uniquingKeysWith: max
        )
        return rows.compactMap { row in
            guard let days = daysDone[row.habitID], days > 0 else { return nil }
            return .init(id: row.habitID, title: row.title, daysDone: days)
        }
    }
}

extension StoredWeeklyFlowRepository {
    /// The app's own stores. The shell calls this once, for `\.weeklyFlow`.
    init(
        coordinator: UseCaseCoordinator,
        planning: CoreDataPlanningRepository,
        moods: any PhaseIIRepository,
        friction: (any FrictionFindingRepositoryProtocol)?
    ) {
        self.init(
            plans: coordinator.weeklyPlanRepository,
            outcomes: coordinator.weeklyOutcomeRepository,
            reviews: coordinator.weeklyReviewRepository,
            completeReview: coordinator.completeWeeklyReview,
            drafts: coordinator.weeklyReviewDraftStore,
            tasks: coordinator.taskDefinitionRepository,
            planning: planning,
            moves: planning.moveTasks,
            notes: coordinator.reflectionNoteRepository,
            friction: friction,
            sources: .live(
                habitLibrary: coordinator.getHabitLibrary,
                habitHistory: coordinator.getHabitHistory,
                focus: planning,
                moods: moods,
                gamification: coordinator.gamificationEngine
            )
        )
    }
}

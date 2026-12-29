import Foundation
import XCTest
@testable import LifeBoard

/// Serves habits and their logged days, cut to the window that was asked for,
/// as the store does.
final class HabitBoardHistoryStub: HabitRuntimeReadRepositoryProtocol {
    private let rows: [HabitLibraryRow]
    private let marks: [UUID: [HabitDayMark]]
    private let agenda: [HabitOccurrenceSummary]

    init(rows: [HabitLibraryRow] = [], marks: [UUID: [HabitDayMark]] = [:], agenda: [HabitOccurrenceSummary] = []) {
        self.rows = rows
        self.marks = marks
        self.agenda = agenda
    }

    @MainActor
    func makeViewModel(endingOn: Date = Date()) -> HabitBoardViewModel {
        HabitBoardViewModel(
            getHabitLibraryUseCase: GetHabitLibraryUseCase(readRepository: self),
            getHabitHistoryUseCase: GetHabitHistoryUseCase(readRepository: self),
            endingOn: endingOn
        )
    }

    func fetchAgendaHabits(for date: Date, completion: @escaping @Sendable (Result<[HabitOccurrenceSummary], Error>) -> Void) {
        completion(.success(agenda))
    }

    func fetchHistory(
        habitIDs: [UUID],
        endingOn date: Date,
        dayCount: Int,
        completion: @escaping @Sendable (Result<[HabitHistoryWindow], Error>) -> Void
    ) {
        let calendar = Calendar.current
        let end = calendar.startOfDay(for: date)
        let start = calendar.date(byAdding: .day, value: -(dayCount - 1), to: end) ?? end
        completion(.success(habitIDs.map { habitID in
            HabitHistoryWindow(habitID: habitID, marks: (marks[habitID] ?? []).filter { $0.date >= start && $0.date <= end })
        }))
    }

    func fetchSignals(start: Date, end: Date, completion: @escaping @Sendable (Result<[HabitOccurrenceSummary], Error>) -> Void) {
        completion(.success([]))
    }

    func fetchHabitLibrary(includeArchived: Bool, completion: @escaping @Sendable (Result<[HabitLibraryRow], Error>) -> Void) {
        completion(.success(rows))
    }
}

extension XCTestCase {
    /// Lets the view model's main-actor tasks run until `condition` holds.
    @MainActor
    func waitForHabitBoard(timeout: TimeInterval = 2, file: StaticString = #filePath, line: UInt = #line, until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while condition() == false && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertTrue(condition(), "Timed out waiting for the habit board", file: file, line: line)
    }
}

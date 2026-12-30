import Combine
import Foundation
import LifeBoardDomain

@MainActor
public final class HabitLibraryViewModel: ObservableObject {
    @Published public private(set) var rows: [HabitLibraryRow] = []
    /// The paused ones among `rows`, and when each is back.
    @Published private(set) var pauses: [UUID: HabitPauseState] = [:]
    @Published public private(set) var isLoading = false
    @Published public private(set) var errorMessage: String?

    private let getHabitLibraryUseCase: GetHabitLibraryUseCase
    private var hasLoadedOnce = false

    public init(getHabitLibraryUseCase: GetHabitLibraryUseCase) {
        self.getHabitLibraryUseCase = getHabitLibraryUseCase
    }

    public var activeRows: [HabitLibraryRow] {
        rows.filter { !$0.isArchived && pauses[$0.habitID] == nil }
    }

    public var pausedRows: [HabitLibraryRow] {
        rows.filter { !$0.isArchived && pauses[$0.habitID] != nil }
    }

    public var archivedRows: [HabitLibraryRow] {
        rows.filter(\.isArchived)
    }

    public func loadIfNeeded() {
        guard hasLoadedOnce == false else { return }
        hasLoadedOnce = true
        refresh()
    }

    public func refresh() {
        isLoading = true
        errorMessage = nil
        getHabitLibraryUseCase.executeSplit(includeArchived: true) { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isLoading = false
                switch result {
                case .success(let library):
                    self.pauses = Dictionary(library.paused.map { ($0.id, $0.state) }) { first, _ in first }
                    self.rows = library.active + library.paused.map(\.row) + library.archived
                case .failure(let error):
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    public func clearError() {
        errorMessage = nil
    }
}

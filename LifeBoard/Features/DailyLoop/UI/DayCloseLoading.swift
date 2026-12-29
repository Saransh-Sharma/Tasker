import SwiftUI

/// Loads the day with the shell's move use case in hand, so what Close the day
/// and Start the day decide also settles deadlines and time blocks.
struct DayCloseLoading: ViewModifier {
    let store: DayCloseStore
    @Environment(\.moveTasks) private var moves

    func body(content: Content) -> some View {
        content.task {
            store.moveTasks = moves?.useCase
            await store.load()
        }
    }
}

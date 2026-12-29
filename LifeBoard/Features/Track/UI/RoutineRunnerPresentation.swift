import SwiftUI

/// Whether the routine library has its runner open.
///
/// The library opens the runner only when asked, but the run decides how long
/// it stays: once the run ends there is nothing to present. The flag used to
/// stand alone, which left an empty cover on screen.
struct RoutineRunnerPresentation: Equatable {
    private var isOpen = false

    mutating func open() { isOpen = true }
    mutating func close() { isOpen = false }

    @MainActor
    func run(in store: TrackFoundationStore) -> RoutineRun? {
        isOpen ? store.presentedRoutineRun : nil
    }
}

struct RoutineLibraryRunnerCover: ViewModifier {
    let store: TrackFoundationStore
    @Binding var presentation: RoutineRunnerPresentation
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .lifeboardCover(isPresented: Binding(
                get: { presentation.run(in: store) != nil },
                set: { if $0 == false { presentation.close() } }
            )) {
                if let run = presentation.run(in: store) {
                    RoutineRunner(
                        run: run,
                        advance: { response, skip in
                            Task { await store.advanceRoutine(response: response, skip: skip) }
                        },
                        pause: { Task { await store.pauseRoutine() } },
                        resume: { Task { await store.resumeRoutine() } },
                        minimize: { Task { await store.minimizeRoutine() } },
                        abandon: { Task { await store.abandonRoutine() } }
                    )
                    .interactiveDismissDisabled()
                }
            }
            .onChange(of: store.presentedRoutineRun?.id) { _, id in
                if id == nil { presentation.close() }
            }
            // The Live Activity can end the run while the library is open.
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await store.load() } }
            }
            .onReceive(NotificationCenter.default.publisher(for: .foundationDomainMaintenanceCommitted)) { _ in
                Task { await store.load() }
            }
    }
}

/// "Routine done · 12 min" or "Routine ended", where the runner was opened.
struct RoutineFinishReceiptBar: View {
    let store: TrackFoundationStore

    var body: some View {
        if let finish = store.routineFinishReceipt {
            ReceiptBar(finish, onDismiss: { store.clearRoutineFinishReceipt() })
                .accessibilityIdentifier("track.routine.finishReceipt")
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

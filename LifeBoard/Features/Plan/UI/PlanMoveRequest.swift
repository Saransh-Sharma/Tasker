import SwiftUI

/// Opens the shared Move sheet for Plan's rows. The sheet is hosted at Plan's
/// root: a moved row leaves its list, and would take its own sheet along.
struct PlanMoveRequest {
    let present: @MainActor (_ taskIDs: [UUID], _ onMoved: @escaping @MainActor () -> Void) -> Void

    @MainActor func open(_ taskIDs: [UUID], onMoved: @escaping @MainActor () -> Void = {}) {
        guard taskIDs.isEmpty == false else { return }
        Haptic.pick.play()
        present(taskIDs, onMoved)
    }
}

extension EnvironmentValues {
    @Entry var planRequestMove: PlanMoveRequest? = nil
}

private struct PlanMoveSheetHost: ViewModifier {
    let store: PlanStore
    @Environment(\.moveTasks) private var moveTasks
    @State private var taskIDs: [UUID] = []
    @State private var onMoved: @MainActor () -> Void = {}
    @State private var isPresented = false

    func body(content: Content) -> some View {
        content
            // Absent where the shell has not wired moving, which hides "Move…".
            .environment(\.planRequestMove, request)
            .moveSheet(taskIDs: taskIDs, isPresented: $isPresented) { result in
                store.adoptMove(result)
                onMoved()
            }
    }

    private var request: PlanMoveRequest? {
        guard moveTasks != nil else { return nil }
        return PlanMoveRequest { ids, completion in
            taskIDs = ids
            onMoved = completion
            isPresented = true
        }
    }
}

/// The one way a row in Plan offers to move its task: every menu opens the same
/// list.
struct PlanMoveButton: View {
    let taskIDs: [UUID]
    var onMoved: @MainActor () -> Void = {}
    @Environment(\.planRequestMove) private var requestMove

    var body: some View {
        if let requestMove {
            Button("Move…", systemImage: "arrow.right.circle") {
                requestMove.open(taskIDs, onMoved: onMoved)
            }
            .accessibilityIdentifier("plan.move")
        }
    }
}

extension View {
    func planMoveSheet(store: PlanStore) -> some View {
        modifier(PlanMoveSheetHost(store: store))
    }
}

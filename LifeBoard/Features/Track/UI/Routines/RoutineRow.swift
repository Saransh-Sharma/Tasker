import SwiftUI

/// One routine in a list. The row opens its page and the play button starts
/// it, as two separate targets.
struct RoutineRow: View {
    let store: TrackFoundationStore
    let routine: RoutineDefinition
    let open: () -> Void
    var didStart: () -> Void = {}

    var body: some View {
        HStack(spacing: 8) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(routine.title)
                        .font(.lifeboard(.headline))
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    Text(routine.factLine)
                        .font(.lifeboard(.caption1))
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("track.routine.\(routine.id.uuidString)")

            Button(action: start) {
                Image(systemName: "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color(SemanticColorTokens.foundationApricotInk))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // One run at a time; the Resume row holds the open one.
            .disabled(store.activeRoutineRun != nil)
            .accessibilityLabel("Start \(routine.title)")
            .accessibilityIdentifier("track.routine.start.\(routine.id.uuidString)")
        }
        .trackClayCard()
    }

    private func start() {
        Task {
            await store.chooseRoutineStart(routine)
            if store.presentedRoutineRun != nil { didStart() }
        }
    }
}

/// "Full, 24 min" or "Short, 9 min", asked only for a routine with a short
/// version. Goes on every screen that starts routines.
struct RoutineStartChoice: ViewModifier {
    let store: TrackFoundationStore
    var didStart: () -> Void = {}

    func body(content: Content) -> some View {
        content.confirmationDialog(
            store.routineToStart?.title ?? "",
            isPresented: Binding(
                get: { store.routineToStart != nil },
                set: { if $0 == false { store.routineToStart = nil } }
            ),
            titleVisibility: .visible,
            presenting: store.routineToStart
        ) { routine in
            ForEach(RoutineLength.allCases, id: \.self) { length in
                Button(Self.title(length, of: routine)) { start(routine, length) }
                    .accessibilityIdentifier("track.routine.start.\(length == .full ? "full" : "short")")
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    static func title(_ length: RoutineLength, of routine: RoutineDefinition) -> String {
        let text = routine.limited(to: length).lengthText
        return switch length {
        case .full: String(localized: "Full, \(text)")
        case .short: String(localized: "Short, \(text)")
        }
    }

    private func start(_ routine: RoutineDefinition, _ length: RoutineLength) {
        Task {
            await store.startRoutine(routine, length: length)
            if store.presentedRoutineRun != nil { didStart() }
        }
    }
}

/// Brings back a routine the person minimized. The run is paused, so the
/// banner is the only standing reminder that it is still open.
struct TrackRoutineResumeBanner: View {
    let run: RoutineRun
    let onResume: () -> Void

    var body: some View {
        Button(action: onResume) {
            HStack(spacing: 12) {
                Image(systemName: "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color(SemanticColorTokens.foundationApricotInk))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Resume routine").font(.lifeboard(.headline))
                    Text(run.versionSnapshot.title)
                        .font(.lifeboard(.caption1))
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
                Spacer()
                Image(systemName: "chevron.right")
            }
            .trackClayCard()
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityIdentifier("track.routine.resume")
    }
}

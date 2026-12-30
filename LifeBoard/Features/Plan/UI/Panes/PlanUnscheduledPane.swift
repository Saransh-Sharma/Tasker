import SwiftUI

/// Work without a time, as the drawer under the canvas and the pane beside it
/// both list it: each row drags onto the canvas or takes the next gap.
struct PlanUnscheduledRows<Row: View>: View {
    let anytime: [PlanningTaskSummary]
    let unscheduled: [PlanningTaskSummary]
    let placement: (PlanningTaskSummary) -> TaskFreeWindowCandidate?
    let onPlace: (TaskFreeWindowCandidate) -> Void
    @ViewBuilder let row: (PlanningTaskSummary) -> Row

    var body: some View {
        // Group titles only earn their place when there are two groups; with
        // one, what holds these rows already says what they are.
        let showsTitles = anytime.isEmpty == false && unscheduled.isEmpty == false
        LazyVStack(alignment: .leading, spacing: 12) {
            if showsTitles { PlanSectionHeader("Anytime today", systemImage: "sun.max") }
            ForEach(anytime) { task in row(task) }
            if showsTitles { PlanSectionHeader("Unscheduled", systemImage: "tray") }
            ForEach(unscheduled) { task in
                VStack(alignment: .trailing, spacing: 4) {
                    row(task)
                    if let candidate = placement(task) { placeButton(task, candidate) }
                }
            }
        }
    }

    private func placeButton(_ task: PlanningTaskSummary, _ candidate: TaskFreeWindowCandidate) -> some View {
        Button("Place at \(PlanSectionCopy.time(candidate.window.startAt))") {
            onPlace(candidate)
        }
        .buttonStyle(.lifeBoardChip)
        .accessibilityHint("Schedules it at that time")
        .accessibilityIdentifier("plan.day.unscheduled.place.\(task.id.uuidString)")
    }
}

/// The unscheduled list beside the day, in place of the drawer.
struct PlanUnscheduledPane<Row: View>: View {
    let anytime: [PlanningTaskSummary]
    let unscheduled: [PlanningTaskSummary]
    let selection: PlanPaneSelection
    @FocusState.Binding var focusedTaskID: UUID?
    let placement: (PlanningTaskSummary) -> TaskFreeWindowCandidate?
    let onPlace: (TaskFreeWindowCandidate) -> Void
    @ViewBuilder let row: (PlanningTaskSummary) -> Row
    @AccessibilityFocusState private var voiceOverTarget: Target?

    private enum Target: Hashable {
        case heading
        case task(UUID)
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    PlanSectionHeader("Unscheduled", systemImage: "tray", count: unscheduled.isEmpty ? nil : unscheduled.count)
                        .accessibilityFocused($voiceOverTarget, equals: .heading)
                    if anytime.isEmpty, unscheduled.isEmpty {
                        PlanEmptyCard(title: String(localized: "Nothing unscheduled"), detail: nil, symbol: "tray")
                    } else {
                        PlanUnscheduledRows(
                            anytime: anytime,
                            unscheduled: unscheduled,
                            placement: placement,
                            onPlace: onPlace,
                            row: { focusableRow($0) }
                        )
                    }
                }
                .padding(16)
            }
            .task { await takeFocusBack(reader) }
        }
        .planPane(String(localized: "Unscheduled"), identifier: "plan.pane.unscheduled")
    }

    private func focusableRow(_ task: PlanningTaskSummary) -> some View {
        row(task)
            .focusable()
            .focused($focusedTaskID, equals: task.id)
            .accessibilityFocused($voiceOverTarget, equals: .task(task.id))
    }

    /// Closing the editor returns to the row it was opened from, or to the
    /// list's title when that task sits on the canvas.
    private func takeFocusBack(_ reader: ScrollViewProxy) async {
        guard let id = selection.takeReturnTaskID() else { return }
        guard (anytime + unscheduled).contains(where: { $0.id == id }) else {
            voiceOverTarget = .heading
            return
        }
        reader.scrollTo(id, anchor: .center)
        // The row has to be laid out before it can take focus.
        await Task.yield()
        focusedTaskID = id
        voiceOverTarget = .task(id)
    }
}

extension View {
    /// A named part of Plan's screen at the side pane's width.
    func planPane(_ name: String, identifier: String) -> some View {
        frame(width: PlanPaneLayout.sideWidth)
            .frame(maxHeight: .infinity, alignment: .top)
            .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
            .padding(.bottom, 8)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(name)
            .accessibilityIdentifier(identifier)
    }
}

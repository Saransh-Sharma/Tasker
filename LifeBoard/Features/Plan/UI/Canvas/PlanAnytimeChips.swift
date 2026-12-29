import SwiftUI

/// Today's work with a day but no time, in one row above the canvas. Three
/// chips, then "+4" for the rest, which open in the unscheduled list. Hold and
/// drag a chip onto the canvas to give it a time.
struct PlanAnytimeChips: View {
    static let limit = 3

    let tasks: [PlanningTaskSummary]
    let onOpenTask: (UUID) -> Void
    let onShowRest: () -> Void

    @Environment(PlanCanvasDrag.self) private var drag: PlanCanvasDrag?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the row shows, and what "+4" stands for.
    static func split(_ tasks: [PlanningTaskSummary]) -> (shown: [PlanningTaskSummary], rest: [PlanningTaskSummary]) {
        (Array(tasks.prefix(limit)), Array(tasks.dropFirst(limit)))
    }

    var body: some View {
        let parts = Self.split(tasks)
        HStack(spacing: 8) {
            Text("Anytime")
                .lifeboardFont(.caption1)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(parts.shown) { chip($0) }
                }
                .animation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion), value: parts.shown.map(\.id))
            }
            if parts.rest.isEmpty == false { restButton(parts.rest.count) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan.day.anytime")
    }

    private func chip(_ task: PlanningTaskSummary) -> some View {
        Button(task.title) {
            Haptic.pick.play()
            onOpenTask(task.id)
        }
        .buttonStyle(.lifeBoardChip)
        .lineLimit(1)
        .onDrag { PlanCanvasDrag.provider(for: task, in: drag) }
        .accessibilityHint("Opens the task")
        // Work kept for today arrives rather than appearing.
        .transition(.scale(scale: 0.92).combined(with: .opacity))
        .accessibilityIdentifier("plan.day.anytime.\(task.id.uuidString)")
    }

    private func restButton(_ count: Int) -> some View {
        Button {
            Haptic.pick.play()
            onShowRest()
        } label: {
            Text(verbatim: "+\(count)").monospacedDigit()
        }
        .buttonStyle(.lifeBoardChip)
        .accessibilityLabel("\(count) more anytime")
        .accessibilityHint("Shows unscheduled tasks")
        .accessibilityIdentifier("plan.day.anytime.more")
    }
}

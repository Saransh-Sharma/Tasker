import SwiftUI

/// Today's work with a day but no time, in one row above the canvas. As
/// many whole chips as fit, three at most, then "+4" for the rest, which open in
/// the unscheduled list. Hold and drag a chip onto the canvas to give it a time.
struct PlanAnytimeChips: View {
    static let limit = 3

    let tasks: [PlanningTaskSummary]
    let onOpenTask: (UUID) -> Void
    let onShowRest: () -> Void

    @Environment(PlanCanvasDrag.self) private var drag: PlanCanvasDrag?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the row shows, and what "+4" stands for.
    static func split(
        _ tasks: [PlanningTaskSummary],
        showing count: Int = limit
    ) -> (shown: [PlanningTaskSummary], rest: [PlanningTaskSummary]) {
        (Array(tasks.prefix(count)), Array(tasks.dropFirst(count)))
    }

    /// How many chips to try, most first. One always shows: alone it shortens
    /// its title rather than lose its edge.
    static func chipCounts(for total: Int) -> [Int] {
        Array((0..<min(limit, total)).map { $0 + 1 }.reversed())
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onShowRest) {
                Label("Anytime", systemImage: "chevron.down")
                    .labelStyle(.titleAndIcon)
                    .frame(minHeight: 44)
            }
                .buttonStyle(.plain)
                .accessibilityHint("Shows unscheduled tasks")
                .accessibilityIdentifier("plan.day.unscheduled.handle")
                .lifeboardFont(.caption1)
                .nightSkyAwareForeground(Color(SemanticColorTokens.inkPrimary))
                .fixedSize()
            // Drops whole chips. A scrolling row sliced the last one mid-word.
            ViewThatFits(in: .horizontal) {
                ForEach(Self.chipCounts(for: tasks.count), id: \.self) { row(showing: $0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion), value: tasks.map(\.id))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan.day.anytime")
    }

    private func row(showing count: Int) -> some View {
        let parts = Self.split(tasks, showing: count)
        return HStack(spacing: 8) {
            ForEach(parts.shown) { chip($0) }
            if parts.rest.isEmpty == false { restButton(parts.rest.count).fixedSize() }
        }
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

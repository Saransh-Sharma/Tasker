import SwiftUI

/// Where finished focus is drawn and what it says. Pure, so it is tested
/// without rendering.
enum PlanPastFocusLayout {
    /// The strip it takes beside cards at the same time.
    static let stripWidth: CGFloat = 72
    static let gap: CGFloat = 8

    static func cardWidth(beside fullWidth: CGFloat) -> CGFloat { max(1, fullWidth - stripWidth - gap) }

    /// Shared height, not a shared edge.
    static func overlaps(_ span: ClosedRange<CGFloat>, _ others: [ClosedRange<CGFloat>]) -> Bool {
        others.contains { $0.lowerBound < span.upperBound && $0.upperBound > span.lowerBound }
    }

    /// A short session is drawn tall enough to read, but never into the next one.
    static func frames(tops: [CGFloat], heights: [CGFloat], gap: CGFloat) -> [ClosedRange<CGFloat>] {
        zip(tops, heights).enumerated().map { index, value in
            let (top, height) = value
            let next = index + 1 < tops.count ? tops[index + 1] - gap - top : height
            return top...(top + max(12, min(height, next)))
        }
    }

    /// "Focused 30 min on Write spec, 2:10 PM"
    static func spokenLabel(_ block: FocusTimelineBlock) -> String {
        let time = block.startAt.formatted(date: .omitted, time: .shortened)
        guard block.title != String(localized: "Focus") else {
            return String(localized: "Focused \(block.lengthText), \(time)")
        }
        return String(localized: "Focused \(block.lengthText) on \(block.title), \(time)")
    }

    /// "Focus · Write spec · 30 min", after its time in the agenda.
    static func rowText(_ block: FocusTimelineBlock) -> String {
        let name = String(localized: "Focus")
        return [name, block.title == name ? nil : block.title, block.lengthText]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    /// The agenda sorts by start, so a session that began the night before is
    /// listed on its own day only.
    static func started(
        on day: PlanningDay,
        _ blocks: [FocusTimelineBlock],
        calendar: Calendar = .current
    ) -> [FocusTimelineBlock] {
        guard let start = day.startDate(calendar: calendar) else { return [] }
        return blocks.filter { $0.startAt >= start }
    }
}

extension PlanDayTimeCanvas {
    /// Each session cut to this day: one that ran past midnight is on both.
    var pastFocusSpans: [DateInterval] {
        guard let start = snapshot.day.startDate(),
              let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return [] }
        // A minute short of midnight, which would read as hour 0.
        let last = end.addingTimeInterval(-60)
        return pastFocus.map { block in
            let from = min(max(block.startAt, start), last)
            return DateInterval(start: from, end: max(from, min(block.endAt, last)))
        }
    }

    var pastFocusFrames: [ClosedRange<CGFloat>] {
        let spans = pastFocusSpans
        return PlanPastFocusLayout.frames(
            tops: spans.map { yPosition($0.start) },
            heights: spans.map { blockHeight(from: $0.start, to: $0.end) },
            gap: cardGap
        )
    }

    func pastFocusLayer(width: CGFloat) -> some View {
        let cards = drawnCards
        let fullWidth = max(1, width - rulerWidth - 18)
        let drawn = Array(zip(pastFocus, pastFocusFrames))
        return ForEach(drawn, id: \.0.id) { block, frame in
            let isStrip = PlanPastFocusLayout.overlaps(frame, cards)
            let cardWidth = isStrip ? min(fullWidth, PlanPastFocusLayout.stripWidth) : fullWidth
            PlanCanvasPastFocusCard(
                block: block,
                size: CGSize(width: cardWidth, height: frame.upperBound - frame.lowerBound),
                isStrip: isStrip,
                onOpenTask: onOpenTask
            )
            .offset(x: rulerWidth + 6 + fullWidth - cardWidth, y: frame.lowerBound)
        }
    }
}

/// Time already spent: no grips, no menu and no drag. It opens its task.
struct PlanCanvasPastFocusCard: View {
    let block: FocusTimelineBlock
    let size: CGSize
    let isStrip: Bool
    let onOpenTask: (UUID) -> Void

    var body: some View {
        if let taskID = block.taskID {
            Button { onOpenTask(taskID) } label: { face.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityLabel(PlanPastFocusLayout.spokenLabel(block))
                .accessibilityHint("Opens the task")
                .accessibilityIdentifier(identifier)
        } else {
            face
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(PlanPastFocusLayout.spokenLabel(block))
                .accessibilityIdentifier(identifier)
        }
    }

    private var identifier: String { "plan.canvas.focus.\(block.id.uuidString)" }

    private var face: some View {
        HStack(spacing: 4) {
            if isStrip == false {
                Image(systemName: "timer")
                Text(block.title)
            }
            Text(block.lengthText).monospacedDigit()
        }
        .lifeboardFont(.caption2)
        .lineLimit(1)
        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
        .padding(.horizontal, isStrip ? 4 : 8)
        .padding(.top, 4)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(Color(SemanticColorTokens.foundationSurfaceRecessed), in: shape)
        .clipShape(shape)
        .overlay { shape.stroke(Color(SemanticColorTokens.foundationHairline), lineWidth: 1) }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.field, style: .continuous) }
}

/// The same session in the agenda: a quiet row, not a card.
struct PlanAgendaFocusRow: View {
    let block: FocusTimelineBlock
    let onOpenTask: (UUID) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if let taskID = block.taskID {
            Button { onOpenTask(taskID) } label: { face.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(PlanPastFocusLayout.spokenLabel(block))
                .accessibilityHint("Opens the task")
                .accessibilityIdentifier(identifier)
        } else {
            face
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(PlanPastFocusLayout.spokenLabel(block))
                .accessibilityIdentifier(identifier)
        }
    }

    private var identifier: String { "plan.agenda.focus.\(block.id.uuidString)" }

    private var face: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout {
            Text(block.startAt.formatted(date: .omitted, time: .shortened)).monospacedDigit()
            Text(PlanPastFocusLayout.rowText(block)).multilineTextAlignment(.leading)
        }
        .lifeboardFont(.support)
        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
}

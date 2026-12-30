import SwiftUI
import UIKit

/// A time block on the day canvas: tap opens its task, hold and drag moves it,
/// the grips resize it, and "…" does all of that without a gesture.
struct PlanCanvasBlock: View {
    let block: InternalTimeBlock
    let width: CGFloat
    let height: CGFloat
    let hourHeight: CGFloat
    let hasConflict: Bool
    let conflictAt: (Int) -> Bool
    let minuteBounds: ClosedRange<Int>
    let boundaryDates: [Date]
    let move: @MainActor (Int) async -> Void
    let resize: (Int) -> Void
    let resizeEdges: @MainActor (Int, Int) async -> Void
    let split: () -> Void
    let delete: () -> Void
    let focus: () -> Void
    /// Opens the block's task; `nil` for a block that has none.
    let openTask: (() -> Void)?

    /// Where a drag or a change being saved has put the block. It stays until
    /// the store has published, or the old time showed under the new receipt.
    @State private var edit: PlanBlockEdit?
    @GestureState private var topResizeMinutes: Int = 0
    @GestureState private var bottomResizeMinutes: Int = 0
    /// The last slot the drag ticked for, so the haptic fires once per crossing
    /// rather than on every touch sample.
    @State private var lastDetent: Int = 0
    @State private var touch = PlanBlockTouch()

    private func snapped(_ translation: CGFloat) -> Int {
        let minutes = PlanBlockSnapResolver.snappedMinutes(
            translation: translation,
            hourHeight: hourHeight,
            bounds: minuteBounds
        )
        return PlanCanvasDropResolver.minutesNotBeforeNow(minutes, from: block.startAt, now: Date())
    }

    /// A lane is this narrow as soon as anything overlaps, since two lanes split
    /// the canvas. At that width the chrome costs more than it says: the accent
    /// bar and the inline conflict triangle squeeze the title down to "Foc…"
    /// beside a menu button that keeps its full width. Conflict still reads from the card's
    /// tint and border and from the count in the canvas header, so the
    /// decoration goes and the name stays.
    private var isCompact: Bool { width < 140 }

    /// How far each edge is drawn from where the store has it, in minutes.
    private var shift: (start: Int, end: Int) {
        if let edit, edit.applies(to: block) { return (edit.startMinutes, edit.endMinutes) }
        return (topResizeMinutes, bottomResizeMinutes)
    }

    private var shiftHeight: CGFloat { CGFloat(shift.start) / 60 * hourHeight }

    var body: some View {
        interactiveCard
            .accessibilityElement(children: .combine)
            .accessibilityLabel(spokenLabel)
            .accessibilityAdjustableAction { direction in nudge(direction == .increment ? 15 : -15) }
            .accessibilityAction(named: "5 min earlier") { nudge(-5) }
            .accessibilityAction(named: "5 min later") { nudge(5) }
            .accessibilityAction(named: "Add 15 min") { resize(15) }
            .accessibilityAction(named: "Remove 15 min") { resize(-15) }
            .accessibilityAction(named: "Start focus", focus)
            .accessibilityActions {
                if let openTask { Button("Open task", action: openTask) }
            }
            .accessibilityIdentifier("plan.canvas.block.\(block.id.uuidString)")
    }

    /// The card with its gestures, grips and menu. Split from `body` so the
    /// compiler can type-check each half.
    private var interactiveCard: some View {
        card
            .offset(y: shiftHeight)
            .contentShape(Rectangle())
            .onTapGesture(perform: tap)
            // Press and hold before moving, the way the system calendar does.
            // Until the hold is recognized the touch belongs to the canvas, so a
            // swipe that starts on a block scrolls the day.
            .gesture(PlanBlockHoldGesture(began: holdBegan, moved: holdMoved, ended: holdEnded))
            .overlay(alignment: .top) { if showsGrips { topGrip } }
            .overlay(alignment: .bottom) { if showsGrips { bottomGrip } }
            // Over the gestures, not inside them: within the block's own tap,
            // "…" opened the task instead of its menu.
            .overlay(alignment: .topTrailing) { menu.offset(y: shiftHeight) }
    }

    private var spokenLabel: String {
        let start = block.startAt.formatted(date: .omitted, time: .shortened)
        let end = block.endAt.formatted(date: .omitted, time: .shortened)
        let overlap = hasConflict ? ", overlaps another block" : ""
        return "\(block.title), \(start) to \(end)\(overlap)"
    }

    private var card: some View {
        HStack(alignment: .top, spacing: isCompact ? 4 : 7) {
            if isCompact == false {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color(SemanticColorTokens.foundationApricotAccent))
                    .frame(width: 5)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(block.title).lineLimit(1)
                    if showsConflict, isCompact == false {
                        Image(systemName: "exclamationmark.triangle.fill")
                    }
                }
                .font(.caption.weight(.semibold))
                // While dragging, the row reads out the slot it would land in,
                // so the commitment is legible before the finger lifts.
                Text("\(candidateStart.formatted(date: .omitted, time: .shortened))–\(candidateEnd.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2).lineLimit(1)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
        .padding(.leading, isCompact ? 4 : 8)
        // The menu's place; it is laid over the card.
        .padding(.trailing, Self.menuWidth)
        .frame(
            width: width,
            height: max(16, height + CGFloat(shift.end - shift.start) / 60 * hourHeight),
            alignment: .topLeading
        )
        // The tint lies on the card, so its ink never meets the scenery.
        .background(
            Color(SemanticColorTokens.foundationApricotAccent).opacity(showsConflict ? 0.34 : 0),
            in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
        )
        .background(
            Color(SemanticColorTokens.foundationSurfaceSelected),
            in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                .stroke(
                    Color(SemanticColorTokens.foundationApricotAccent)
                        .opacity(isShifted ? 0.9 : 0.48),
                    lineWidth: isShifted ? 2 : 1
                )
        }
    }

    private static let menuWidth: CGFloat = 44

    private var menu: some View {
        Menu {
            if let openTask { Button("Open task", systemImage: "arrow.up.forward", action: openTask) }
            Button("Start focus", systemImage: "timer", action: focus)
            // The drag snaps to five minutes for small corrections, so the
            // menu has to offer the same granularity or the pointer and
            // keyboard paths cannot reach every slot the finger can.
            Button("5 min earlier", systemImage: "arrow.up") { nudge(-5) }
            Button("5 min later", systemImage: "arrow.down") { nudge(5) }
            Button("15 min earlier", systemImage: "arrow.up.to.line") { nudge(-15) }
            Button("15 min later", systemImage: "arrow.down.to.line") { nudge(15) }
            Button("Add 15 min", systemImage: "plus") { resize(15) }
            Button("Remove 15 min", systemImage: "minus") { resize(-15) }
            Button("Split", systemImage: "rectangle.split.2x1", action: split)
            Button("Remove", systemImage: "trash", role: .destructive, action: delete)
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                // As tall as the block allows: past its edge the target
                // would cover the block below.
                .frame(width: Self.menuWidth, height: min(44, max(30, height)))
                .contentShape(Rectangle())
        }
        .hoverEffect(.highlight)
        .accessibilityIdentifier("plan.canvas.blockMenu.\(block.id.uuidString)")
    }

    // MARK: - Tap, hold and drag

    private func tap() {
        // A release that was never reported leaves the block where it was dragged.
        if touch.isHolding { edit = nil }
        guard touch.takesTap(at: Date()) else { return }
        openTask?()
    }

    private func holdBegan() {
        touch.held()
        lastDetent = 0
        // The hold registered: say so, or the block feels dead until the finger
        // has already moved.
        Haptic.settle.play()
    }

    private func holdMoved(_ travel: CGFloat) {
        let minutes = snapped(travel)
        guard minutes != lastDetent else { return }
        lastDetent = minutes
        edit = PlanBlockEdit(block, startMinutes: minutes, endMinutes: minutes)
        Haptic.pick.play()
    }

    /// `nil` when the system took the touch away: the block goes back.
    private func holdEnded(_ travel: CGFloat?) {
        touch.released(at: Date())
        lastDetent = 0
        guard let travel else {
            edit = nil
            return
        }
        let minutes = snapped(travel)
        // The lift is a settle; the commit haptic follows the write from
        // `PlanStore`, so a move that fails does not feel like one that landed.
        if minutes != 0 || abs(travel) > 8 { Haptic.settle.play() }
        guard minutes != 0 else {
            edit = nil
            return
        }
        nudge(minutes)
    }

    private func nudge(_ minutes: Int) {
        hold(PlanBlockEdit(block, startMinutes: minutes, endMinutes: minutes)) { await move(minutes) }
    }

    private func resizeBy(start: Int, end: Int) {
        hold(PlanBlockEdit(block, startMinutes: start, endMinutes: end)) { await resizeEdges(start, end) }
    }

    /// Draws `next` until `write` returns, by when the store shows either the
    /// new time or, after an error, the old one.
    private func hold(_ next: PlanBlockEdit, while write: @escaping @MainActor () async -> Void) {
        edit = next
        Task { @MainActor in
            await write()
            if edit == next { edit = nil }
        }
    }

    // MARK: - Resizing

    private var topGrip: some View {
        resizeHandle(
            label: "Resize start",
            blockHeight: height,
            edge: .top,
            identifier: "plan.canvas.block.\(block.id.uuidString).resizeStart"
        )
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($topResizeMinutes) { value, state, _ in
                    state = topDelta(value)
                }
                .onEnded { value in
                    let delta = topDelta(value)
                    guard delta != 0 else { return openIfTapped(value) }
                    Haptic.settle.play()
                    resizeBy(start: delta, end: 0)
                }
        )
    }

    private var bottomGrip: some View {
        resizeHandle(
            label: "Resize end",
            blockHeight: height,
            edge: .bottom,
            identifier: "plan.canvas.block.\(block.id.uuidString).resizeEnd"
        )
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($bottomResizeMinutes) { value, state, _ in
                    state = bottomDelta(value)
                }
                .onEnded { value in
                    let delta = bottomDelta(value)
                    guard delta != 0 else { return openIfTapped(value) }
                    Haptic.settle.play()
                    resizeBy(start: 0, end: delta)
                }
        )
    }

    private func topDelta(_ value: DragGesture.Value) -> Int {
        resizeSnap(
            value.translation.height,
            bounds: -1_440...max(0, Int(block.duration / 60) - 15),
            movingEdgeAt: block.startAt
        )
    }

    private func bottomDelta(_ value: DragGesture.Value) -> Int {
        resizeSnap(
            value.translation.height,
            bounds: min(0, 15 - Int(block.duration / 60))...1_440,
            movingEdgeAt: block.endAt
        )
    }

    /// A shorter block has no room for grips beside its title; "Add 15 min" and
    /// "Remove 15 min" in the menu resize it.
    private var showsGrips: Bool { PlanBlockTouch.showsGrips(height: height) }

    /// A touch that never moved on a grip is a tap on the block.
    private func openIfTapped(_ value: DragGesture.Value) {
        guard hypot(value.translation.width, value.translation.height) < 8 else { return }
        openTask?()
    }

    private func resizeSnap(
        _ translation: CGFloat,
        bounds: ClosedRange<Int>,
        movingEdgeAt: Date
    ) -> Int {
        PlanBlockSnapResolver.boundaryAwareSnappedMinutes(
            translation: translation,
            hourHeight: hourHeight,
            movingEdgeAt: movingEdgeAt,
            boundaries: boundaryDates,
            bounds: bounds
        )
    }

    /// A resize grip whose hit area never swallows the block.
    ///
    /// Each handle was a full-width, 44-point overlay. On a block under 88
    /// points (anything shorter than about 80 minutes) the two covered the
    /// whole block, so press-and-drag resized instead of moving, and the top
    /// one sat on the "…" menu, which could not be tapped. The grip now takes
    /// at most a quarter of the block's height and stops short of the menu.
    private func resizeHandle(label: String, blockHeight: CGFloat, edge: Alignment, identifier: String) -> some View {
        Capsule()
            .fill(Color(SemanticColorTokens.foundationApricotAccent))
            .frame(width: 30, height: 4)
            .frame(maxWidth: .infinity)
            // On the edge itself, clear of the title.
            .frame(height: min(44, max(12, blockHeight / 4)), alignment: edge)
            .contentShape(Rectangle())
            .padding(.trailing, 44)
            .accessibilityLabel(label)
            .accessibilityHint("Drag to resize")
            .accessibilityIdentifier(identifier)
    }

    private var isShifted: Bool { shift.start != 0 || shift.end != 0 }

    private var candidateStart: Date { block.startAt.addingTimeInterval(TimeInterval(shift.start * 60)) }
    private var candidateEnd: Date { block.endAt.addingTimeInterval(TimeInterval(shift.end * 60)) }

    /// While it is being moved the block reports the slot it would land in, not
    /// the one it left: otherwise dragging *out* of a clash keeps showing the
    /// warning and dragging *into* one shows nothing until the drop.
    private var showsConflict: Bool {
        shift.start == shift.end && isShifted ? conflictAt(shift.start) : hasConflict
    }
}

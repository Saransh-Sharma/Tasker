import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PlanDayTimeCanvas: View {
    let snapshot: PlanDaySnapshot
    let taskForID: (UUID) -> PlanningTaskSummary?
    let createBlock: (String, Date, TimeInterval, UUID?) -> Void
    /// From the open-time sheet, which stays up until this says it was saved.
    let addBlock: @MainActor (String, Date, TimeInterval, UUID?) async -> Bool
    /// Returns once the store shows the result, so the block can hold the place it
    /// was dropped at until then.
    let moveBlock: @MainActor (InternalTimeBlock, Int) async -> Void
    let resizeBlock: (InternalTimeBlock, Int) -> Void
    let resizeBlockEdges: @MainActor (InternalTimeBlock, Int, Int) async -> Void
    let splitBlock: (InternalTimeBlock) -> Void
    let deleteBlock: (InternalTimeBlock) -> Void
    let startFocus: (InternalTimeBlock) -> Void
    var onOpenTask: (UUID) -> Void = { _ in }
    var changeDay: (Int) -> Void = { _ in }
    /// Finished focus on this day. Past, so it is drawn and nothing else: it
    /// books no time and overlaps nothing.
    var pastFocus: [FocusTimelineBlock] = []
    @State var landingY: CGFloat?
    @State private var daySwipeOffset: CGFloat = 0
    /// The canvas's own width. The swipe threshold is a fraction of it; the
    /// screen's width was wrong in Split View, Stage Manager and on the Mac.
    @State private var canvasWidth: CGFloat = 390
    @State private var lastSnappedLandingMinute: Int?
    @State private var landingTrigger = 0
    @State private var landingCenter: UnitPoint = .center
    /// The hour height on screen; the stored one is where it settles.
    @State var liveHourHeight: CGFloat?
    @AppStorage(PlanCanvasScale.defaultsName) var storedHourHeight = Double(PlanCanvasScale.standard)
    @State var zoomStart: PlanCanvasZoomStart?
    @GestureState var isPinching = false
    @State var scrollPosition = ScrollPosition()
    @State var viewport = PlanCanvasViewport()
    @State var openTime: PlanOpenTimeDraft?
    @Environment(PlanCanvasDrag.self) var drag: PlanCanvasDrag?
    @Environment(\.planProposalPreview) var proposalPreview
    /// The ruler's text line, which grows with the text size.
    @ScaledMetric(relativeTo: .caption2) var rulerRowHeight: CGFloat = 16
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var displayCommitments: [PlanningFixedCommitment] {
        let linked = Set(snapshot.blocks.compactMap(\.taskID))
        return snapshot.commitmentsWithoutBlocks + snapshot.plannedTasks.compactMap { task in
            guard !linked.contains(task.id), let start = task.scheduledStartAt else { return nil }
            return PlanningFixedCommitment(id: PlanningFixedCommitment.taskIDPrefix + task.id.uuidString, title: task.title,
                startAt: start, endAt: task.scheduledEndAt ?? start.addingTimeInterval(task.estimatedDuration ?? 30 * 60), source: .internalBlock)
        }
    }

    let rulerWidth: CGFloat = 48
    let shortestCardHeight: CGFloat = 30
    let cardGap: CGFloat = 3

    var body: some View {
        ScrollViewReader { reader in
            VStack(alignment: .leading, spacing: 0) {
                // The day is named and stepped by `PlanOrientationBar`; the
                // canvas only speaks up when something on it overlaps.
                overlapsMenu(reader)
                zoomable(dayScroll)
                    // The time grid extends beyond the scroll viewport. Keep its
                    // drop and open-time targets out of the decision row above it.
                    .contentShape(Rectangle())
                    .clipped()
                    .overlay(alignment: .topLeading) { zoomControl }
                    .task(id: snapshot.day) {
                        // Glide rather than jump, and leave "now" in the upper third
                        // so the next few hours are what fills the screen.
                        await Task.yield()
                        withAnimation(MotionProfile.route.animation(reduceMotion: reduceMotion)) {
                            reader.scrollTo("canvas.initial", anchor: PlanCanvasGeometry.initialAnchor(isToday: isToday))
                        }
                    }
                    .onChange(of: proposalSpans.map(\.start).min()) { _, first in
                        guard first != nil else { return }
                        Task {
                            await Task.yield()
                            withAnimation(MotionProfile.route.animation(reduceMotion: reduceMotion)) {
                                reader.scrollTo("canvas.initial", anchor: PlanCanvasGeometry.initialAnchor(isToday: true))
                            }
                        }
                    }
                    .simultaneousGesture(daySwipe)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { canvasWidth = $0 }
            }
        }
        .frame(maxHeight: .infinity)
        .sheet(item: $openTime) { openTimeSheet($0) }
    }

    private var dayScroll: some View {
        ScrollView {
            ZStack(alignment: .top) {
                // Laid out at its y, not `.offset` to it: `scrollTo` reads the
                // layout frame, so an offset marker always scrolled to the top.
                VStack(spacing: 0) {
                    Color.clear.frame(height: initialScrollY)
                    Color.clear.frame(height: 1).id("canvas.initial")
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                // Room for the first hour's label, centered on its line. Part of
                // the content, so a scroll offset and a time convert directly.
                timeline.padding(.top, PlanCanvasScale.topInset)
            }
        }
        // The root already stops above the composer and dock; this
        // just keeps the last hour line off the drawer's edge.
        .contentMargins(.bottom, PlanCanvasScale.bottomInset, for: .scrollContent)
        .offset(x: daySwipeOffset)
        .opacity(1 - min(0.4, abs(daySwipeOffset) / 400))
    }

    private var timeline: some View {
        GeometryReader { proxy in
            timelineLayers(width: proxy.size.width)
                .frame(width: proxy.size.width, height: timelineHeight, alignment: .topLeading)
                .contentShape(Rectangle())
                // A task lands at the minute it was dropped (snapped to 15), not
                // only on an open window — busy time is allowed, and the lane
                // resolver draws the overlap honestly.
                .onDrop(of: [UTType.text], delegate: PlanCanvasDropDelegate(update: dragMoved, perform: dropped))
                .lifeboardTaskLandingCaustic(trigger: landingTrigger, center: landingCenter)
        }
        .frame(height: timelineHeight)
        .accessibilityIdentifier("plan.day.canvas")
    }

    private func timelineLayers(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            nonworkingLayer(width: width)
            overloadLayer(width: width)
            rulerLayer(width: width)
            overlapAnchors
            freeWindowLayer(width: width)
            pastFocusLayer(width: width)
            clusterLayer(width: width)
            PlanProposalGhostLayer(
                width: width, rulerWidth: rulerWidth, cards: drawnCards,
                yPosition: { yPosition($0) }, blockHeight: { blockHeight(from: $0, to: $1) }
            )
            dropGhostLayer(width: width)
            if isToday { nowLineLayer(width: width) }
        }
    }

    private func dragMoved(to y: CGFloat?) {
        landingY = y
        // One tick per quarter hour crossed, not per point moved.
        let minute = y.map { Int(dropStart(forY: $0).timeIntervalSince(timelineStart) / 60) }
        if let minute, minute != lastSnappedLandingMinute { Haptic.pick.play() }
        lastSnappedLandingMinute = minute
    }

    /// The drop settles here; `commit` follows from the owner once it is saved.
    private func dropped(_ id: UUID, at y: CGFloat) {
        drag?.end()
        guard let task = taskForID(id), task.dependenciesReady else { return }
        let start = dropStart(forY: y)
        createBlock(task.title, start, PlanCanvasDrag.duration(of: task), id)
        landingCenter = UnitPoint(x: 0.6, y: min(1, max(0, yPosition(start) / max(1, timelineHeight))))
        landingTrigger &+= 1
        Haptic.settle.play()
    }

    /// Swipe anywhere on the canvas to change day. It only claims clearly
    /// sideways movement, so vertical scrolling and block drags (which travel
    /// in time, vertically) are left alone.
    private var daySwipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onChanged { value in
                guard landingY == nil, isPinching == false,
                      PlanDaySwipe.isHorizontal(value.translation) else { return }
                daySwipeOffset = RubberBand.offset(value.translation.width, limit: 72)
            }
            .onEnded { value in
                let delta = landingY == nil && isPinching == false && viewport.justPinched() == false
                    ? PlanDaySwipe.dayDelta(
                        translation: value.translation,
                        predictedEndTranslation: value.predictedEndTranslation,
                        width: canvasWidth
                    )
                    : 0
                if delta != 0 {
                    Haptic.threshold.play()
                    changeDay(delta)
                }
                withAnimation(InteractionMotion.dragRelease(reduceMotion: reduceMotion)) {
                    daySwipeOffset = 0
                }
            }
    }

    private var initialScrollY: CGFloat {
        let opening = proposalSpans.map(\.start).min()
            ?? (isToday ? todaysOpening : snapshot.workingIntervals.first?.start ?? timelineStart)
        // Never past the last hour line: the marker is content, and one below
        // the day scrolled the canvas to empty space.
        return min(yPosition(opening), timelineHeight)
    }

    private var todaysOpening: Date {
        let items = columnItems.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) } + pastFocusSpans
        let drawn = DateInterval(start: timelineStart, duration: TimeInterval(hourSpan) * 3_600)
        return PlanCanvasGeometry.openingTime(
            now: Date(),
            items: items,
            openTime: snapshot.freeWindows.map { DateInterval(start: $0.startAt, end: max($0.startAt, $0.endAt)) },
            within: drawn,
            hourHeight: hourHeight
        )
    }

    /// The hours a previewed proposal needs drawn.
    private var proposalSpans: [DateInterval] { proposalPreview?.spans ?? [] }

    private func nonworkingLayer(width: CGFloat) -> some View {
        let span = DateInterval(start: timelineStart, duration: TimeInterval(hourSpan) * 3_600)
        let gaps = PlanCanvasGeometry.nonworkingIntervals(within: span, working: snapshot.workingIntervals)
        return ForEach(gaps, id: \.start) { gap in
            Rectangle().fill(Color(SemanticColorTokens.foundationSurfaceRecessed).opacity(0.65))
                .frame(width: max(1, width - rulerWidth), height: CGFloat(gap.duration / 3_600) * hourHeight)
                .offset(x: rulerWidth, y: yPosition(gap.start))
                .allowsHitTesting(false)
        }
    }

    /// The planned time that does not fit the working window, drawn where it
    /// would spill: a soft band past the end of the day, in the same attention
    /// colour as the orientation bar's "over" reading, with the same words.
    @ViewBuilder
    private func overloadLayer(width: CGFloat) -> some View {
        if let band = overloadBand {
            let height = CGFloat(band.duration / 3_600) * hourHeight
            ZStack(alignment: .topLeading) {
                Rectangle()
                    // 0.16, not the free windows' 0.12: the band sits on the
                    // recessed non-working shade and at 0.10 it vanished into it.
                    .fill(Color(SemanticColorTokens.foundationApricotAccent).opacity(0.16))
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 0.5))
                    path.addLine(to: CGPoint(x: max(1, width - rulerWidth), y: 0.5))
                }
                .stroke(Color(SemanticColorTokens.foundationApricotInk).opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                Text(PlanCapacityCopy.openLabel(snapshot.capacity))
                    .lifeboardFont(.caption2)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    .padding(.horizontal, 8)
                    .padding(.top, 4)
            }
            .frame(width: max(1, width - rulerWidth), height: max(12, height), alignment: .topLeading)
            .offset(x: rulerWidth, y: yPosition(band.start))
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(PlanCapacityCopy.overloadAccessibilityLabel(snapshot.capacity))
            .accessibilityIdentifier("plan.canvas.overload")
        }
    }

    private var overloadBand: DateInterval? {
        PlanCanvasGeometry.overloadBand(
            working: snapshot.workingIntervals,
            overload: snapshot.capacity.overloadDuration,
            midnight: Calendar.current.date(byAdding: .day, value: 1, to: dayStart) ?? .distantFuture
        )
    }

    private var dayStart: Date { snapshot.day.startDate() ?? Calendar.current.startOfDay(for: Date()) }

    var timelineStart: Date {
        Calendar.current.date(bySettingHour: startHour, minute: 0, second: 0, of: dayStart) ?? dayStart
    }

    /// Where a drop at `y` lands; the ghost shows the same time.
    func dropStart(forY y: CGFloat) -> Date {
        PlanCanvasDropResolver.notBeforeNow(
            PlanCanvasDropResolver.start(forY: y, timelineStart: timelineStart, hourHeight: hourHeight),
            now: Date()
        )
    }

    var isToday: Bool {
        snapshot.day.startDate().map { Calendar.current.isDateInToday($0) } ?? false
    }

    /// Today's canvas always reaches the present, so "now" is on it.
    private var nowAnchor: [Date] { isToday ? [Date()] : [] }

    var startHour: Int { drawnHours.lowerBound }

    private var drawnHours: ClosedRange<Int> {
        let starts = displayCommitments.map(\.startAt) + snapshot.blocks.map(\.startAt) + snapshot.freeWindows.map(\.startAt) + snapshot.workingIntervals.map(\.start) + nowAnchor
            + pastFocusSpans.map(\.start) + proposalSpans.map(\.start)
        let ends = displayCommitments.map(\.endAt) + snapshot.blocks.map(\.endAt) + snapshot.freeWindows.map(\.endAt) + snapshot.workingIntervals.map(\.end) + nowAnchor
            + [overloadBand?.end].compactMap { $0 } + pastFocusSpans.map(\.end) + proposalSpans.map(\.end)
        return PlanCanvasGeometry.hourRange(starts: starts, ends: ends, day: dayStart)
    }

    var hourSpan: Int { drawnHours.count - 1 }
    var timelineHeight: CGFloat { CGFloat(hourSpan) * hourHeight + 1 }

    /// How far a block may travel, in minutes, before it would leave the drawn
    /// day. The drag rubber-bands past these rather than stopping dead, so the
    /// edge of the canvas is felt instead of just refusing to move.
    func minuteBounds(for block: InternalTimeBlock) -> ClosedRange<Int> {
        let timelineEnd = timelineStart.addingTimeInterval(TimeInterval(hourSpan) * 3_600)
        let earliest = Int(timelineStart.timeIntervalSince(block.startAt) / 60)
        let latest = Int(timelineEnd.timeIntervalSince(block.endAt) / 60)
        guard earliest <= latest else { return 0...0 }
        return earliest...latest
    }

    /// Positioned by wall-clock hour and minute, as the ruler is labelled.
    func yPosition(_ date: Date) -> CGFloat {
        max(0, CGFloat(PlanCanvasGeometry.wallClockHours(from: timelineStart, to: date)) * hourHeight)
    }

    func blockHeight(from start: Date, to end: Date) -> CGFloat {
        let hours = PlanCanvasGeometry.wallClockHours(from: start, to: end)
        return max(shortestCardHeight, CGFloat(max(0, hours)) * hourHeight - cardGap)
    }

    func conflicts(start: Date, end: Date, excludingCommitmentID: String?, excludingBlockID: UUID?) -> Bool {
        let overlapsCommitment = displayCommitments.contains { value in
            value.id != excludingCommitmentID && value.startAt < end && value.endAt > start
        }
        let overlapsBlock = snapshot.blocks.contains { value in
            value.id != excludingBlockID && value.startAt < end && value.endAt > start
        }
        return overlapsCommitment || overlapsBlock
    }
}

/// A horizontally pannable band of overlapping lanes.
///
/// This does by hand what a `ScrollView(.horizontal)` should have done. Nested
/// inside the canvas — a `GeometryReader` holding a `ZStack` of `.offset` layers,
/// itself inside the page's vertical scroll — the scroll view never received a
/// pan: it sized itself to its content and the lanes past the edge were simply
/// clipped, unreachable. Owning the offset makes the behaviour explicit and
/// testable instead of dependent on how SwiftUI arbitrates nested scrolling.
///
/// The gesture is attached simultaneously so a vertical drag still scrolls the
/// page underneath; only the horizontal component is consumed here.
/// One VoiceOver action per repair the deck offers.
///
/// Written as a modifier because `accessibilityAction` cannot be applied in a
/// loop over a variable-length list; each direction needs its own named action
/// so a flick and a rotor selection reach exactly the same set of repairs.
struct PlanClusterStrip<Content: View>: View {
    let contentWidth: CGFloat
    let laneCount: Int
    let laneWidth: CGFloat
    let spacing: CGFloat
    let height: CGFloat
    @ViewBuilder var content: Content

    @State private var committed: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var live: CGFloat = 0

    private var totalWidth: CGFloat {
        PlanTimelineLaneResolver.stripWidth(
            laneCount: laneCount, laneWidth: laneWidth, spacing: spacing
        )
    }

    private func clamp(_ value: CGFloat) -> CGFloat {
        PlanTimelineLaneResolver.clampedStripOffset(
            value, contentWidth: contentWidth, stripWidth: totalWidth
        )
    }

    var body: some View {
        content
            .frame(width: totalWidth, alignment: .topLeading)
            .offset(x: clamp(committed + live))
            .frame(width: contentWidth, height: height, alignment: .topLeading)
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 10)
                    .updating($live) { value, state, _ in
                        // Vertical intent belongs to the page, not the strip.
                        guard abs(value.translation.width) > abs(value.translation.height) else { return }
                        state = value.translation.width
                    }
                    .onEnded { value in
                        guard abs(value.translation.width) > abs(value.translation.height) else { return }
                        committed = clamp(committed + value.translation.width)
                    }
            )
            .animation(MotionProfile.directManipulation.animation(reduceMotion: reduceMotion), value: committed)
    }
}

private struct PlanCanvasDropDelegate: DropDelegate {
    let update: (CGFloat?) -> Void
    let perform: (UUID, CGFloat) -> Void
    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info.location.y)
        return DropProposal(operation: .copy)
    }
    func dropExited(info: DropInfo) { update(nil) }
    func performDrop(info: DropInfo) -> Bool {
        guard let provider = info.itemProviders(for: [UTType.text]).first else { return false }
        let y = info.location.y
        update(nil)
        _ = provider.loadObject(ofClass: String.self) { value, _ in
            guard let value, let id = UUID(uuidString: value) else { return }
            Task { @MainActor in perform(id, y) }
        }
        return true
    }
}

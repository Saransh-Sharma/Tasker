import SwiftUI

extension PlanDayTimeCanvas {
    /// Hour labels and lines, each centered on its hour.
    ///
    /// Lines are ink, not the card hairline: that cream line is made for paper
    /// and disappears over water.
    func hourGrid(width: CGFloat, nowY: CGFloat?) -> some View {
        ForEach(0...hourSpan, id: \.self) { offset in
            let y = CGFloat(offset) * hourHeight
            HStack(spacing: 8) {
                // Ruler text is exposed to the lake, unlike block labels.
                Text(PlanCanvasGeometry.hourLabel(startHour + offset))
                    .font(.caption.monospacedDigit().weight(.medium))
                    .nightSkyAwareForeground(Color(SemanticColorTokens.inkPrimary))
                    .fixedSize()
                    .padding(.vertical, 4)
                    .background(Color.lifeboard(.bgCanvas))
                    .boundedToScrollPort(requiresWholeLine: true)
                    .frame(width: rulerWidth - 8, alignment: .trailing)
                    .offset(y: PlanCanvasGeometry.hourLabelShift(labelY: y, nowY: nowY, clearance: rulerRowHeight + 4))
                Rectangle()
                    .nightSkyAwareForeground(Color(SemanticColorTokens.inkPrimary))
                    .opacity(offset % 2 == 0 ? 0.36 : 0.24)
                    .frame(width: max(0, width - rulerWidth), height: 1)
            }
            .frame(height: rulerRowHeight)
            .offset(y: y - rulerRowHeight / 2)
        }
    }

    /// Today's labels step aside for the now pill, minute by minute.
    @ViewBuilder
    func rulerLayer(width: CGFloat) -> some View {
        if isToday {
            TimelineView(.everyMinute) { context in
                ZStack(alignment: .topLeading) {
                    hourGrid(width: width, nowY: yPosition(context.date))
                }
            }
        } else {
            hourGrid(width: width, nowY: nil)
        }
    }

    /// Names what overlaps. The count alone was an alarm over a canvas that
    /// often showed no overlap at all; each name scrolls to its pair.
    @ViewBuilder
    func overlapsMenu(_ reader: ScrollViewProxy) -> some View {
        let overlaps = PlanCanvasColumns.overlaps(in: columnItems)
        if let first = overlaps.first {
            Menu {
                ForEach(overlaps) { overlap in
                    Button {
                        Haptic.pick.play()
                        withAnimation(MotionProfile.route.animation(reduceMotion: reduceMotion)) {
                            reader.scrollTo(overlap.id, anchor: PlanCanvasGeometry.initialAnchor(isToday: true))
                        }
                    } label: {
                        Text(overlap.names)
                        Text(overlap.start.formatted(date: .omitted, time: .shortened))
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.stack").accessibilityHidden(true)
                    Text(overlaps.count == 1
                        ? String(localized: "Overlap: \(first.names)")
                        : String(localized: "\(overlaps.count) overlaps"))
                        .lineLimit(1)
                    Image(systemName: "chevron.down").accessibilityHidden(true)
                }
                .lifeboardFont(.caption1)
                .nightSkyAwareForeground(Color(SemanticColorTokens.inkPrimary))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("plan.canvas.overlaps")
        }
    }

    /// Laid out at their y rather than offset to it, like "canvas.initial".
    var overlapAnchors: some View {
        ForEach(PlanCanvasColumns.overlaps(in: columnItems)) { overlap in
            VStack(spacing: 0) {
                Color.clear.frame(height: yPosition(overlap.start))
                Color.clear.frame(height: 1).id(overlap.id)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

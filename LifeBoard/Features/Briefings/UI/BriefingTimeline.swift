import SwiftUI

/// The timeline lives beside the scroller. Its 60-point strip handles the
/// scrub, leaving the whole reading column to ordinary vertical scrolling.
struct BriefingTimeline: View {
    let day: BriefingDay
    let open: () -> Void
    @State private var hover: CGFloat?
    @State private var keyboardIndex: Int?
    @GestureState private var drag: CGPoint?
    @State private var size: CGSize = .zero
    @State private var previewHeight: CGFloat = 0
    @FocusState private var focused: Bool

    private var range: DateInterval {
        let bounds = day.calendar.dateInterval(of: .day, for: day.now)
        let first = (day.working.map(\.start) + day.busy.map(\.startAt)).min() ?? day.now
        let last = (day.working.map(\.end) + day.busy.map(\.endAt)).max() ?? day.now
        return DateInterval(start: max(first, bounds?.start ?? first), end: min(last, bounds?.end ?? last))
    }

    private var labels: BriefingLabels { BriefingLabels(calendar: day.calendar, reference: day.now) }
    private var inset: CGFloat { 12 }
    private var height: CGFloat { max(1, size.height - inset * 2) }

    private func y(_ value: Date) -> CGFloat {
        let ratio = value.timeIntervalSince(range.start) / max(1, range.duration)
        return inset + height * min(1, max(0, ratio))
    }

    private var finger: CGFloat? {
        if let drag {
            guard drag.x >= 0, drag.x < size.width, drag.y >= 0, drag.y <= size.height else { return nil }
            return drag.y
        }
        if let index = keyboardIndex, day.busy.indices.contains(index) { return y(day.busy[index].startAt) }
        return hover
    }

    private var preview: String? {
        guard let finger else { return nil }
        let moment = range.start.addingTimeInterval(range.duration * Double((finger - inset) / height))
        var matching = day.busy.filter { $0.startAt <= moment && $0.endAt > moment }
        if matching.isEmpty, let nearest = day.busy.min(by: { distance($0, to: finger) < distance($1, to: finger) }) {
            matching = [nearest]
        }
        if matching.count > 2 { return String(localized: "\(matching.count) events overlap") }
        return matching.map { "\($0.title)\n\(labels.span($0.startAt, $0.endAt))" }.joined(separator: "\n")
    }

    private func distance(_ event: CalendarCommitment, to point: CGFloat) -> CGFloat {
        min(abs(y(event.startAt) - point), abs(y(event.endAt) - point))
    }

    var body: some View {
        VStack(spacing: 4) {
            Button(action: open) {
                HStack(spacing: 4) {
                    Image(systemName: "calendar")
                    Text("\(day.busy.count)")
                }
                .lifeboardFont(.support)
                .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            marks
        }
        .frame(width: 60)
        .foregroundStyle(Color.lifeboard(.accentPrimary))
        .background {
            BriefingShore()
                .fill(LinearGradient(
                    stops: [
                        .init(color: Color.lifeboard(.bgCanvas), location: 0),
                        .init(color: Color.lifeboard(.accentWash), location: 0.12),
                        .init(color: Color.lifeboard(.bgCanvas), location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                ))
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Calendar · \(day.busy.count) events"))
        .accessibilityValue(Text(preview ?? ""))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .accessibilityAction(named: Text("Open events"), open)
        .accessibilityAction(named: Text("Previous event")) { step(-1) }
        .accessibilityAction(named: Text("Next event")) { step(1) }
        .accessibilityIdentifier("briefing.timeline")
    }

    private var marks: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.lifeboard(.borderStrong)).frame(width: 2, height: height).offset(x: 17, y: inset)
            ticks
            ForEach(day.busy, id: \.self) { event in
                let overlaps = day.busy.contains {
                    ($0.startAt < event.startAt || ($0.startAt == event.startAt && $0.id < event.id))
                        && $0.endAt > event.startAt
                }
                Capsule()
                    .fill(Color.lifeboard(overlaps ? .accentSecondary : .accentPrimary))
                    .frame(width: overlaps ? 6 : 12, height: max(4, y(event.endAt) - y(event.startAt)))
                    .offset(x: overlaps ? 22 : 12, y: min(inset + height - 4, y(event.startAt)))
            }
            if range.contains(day.now) {
                Circle().fill(Color.lifeboard(.statusWarning))
                    .frame(width: 10, height: 10).offset(x: 13, y: y(day.now) - 5)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .contentShape(Rectangle())
        .gesture(scrub)
        .onContinuousHover { phase in
            switch phase {
            case .active(let point): hover = point.y; keyboardIndex = nil
            case .ended: hover = nil
            }
        }
        .focusable()
        .focused($focused)
        .onKeyPress(.upArrow) { step(-1); return .handled }
        .onKeyPress(.downArrow) { step(1); return .handled }
        .onKeyPress(.return) { open(); return .handled }
        .onKeyPress(.escape) { clear(); return .handled }
        .onChange(of: focused) { _, value in if !value { clear() } }
        .overlay(alignment: .topLeading) { popover }
    }

    private var ticks: some View {
        let maximum = max(1, min(6, Int(height / 52)))
        let stride = max(1, Int((range.duration / 3_600 / Double(maximum)).rounded(.up)))
        let hour = day.calendar.dateInterval(of: .hour, for: range.start)?.start ?? range.start
        let first = hour < range.start ? hour.addingTimeInterval(3_600) : hour
        let times = (0...maximum).map { first.addingTimeInterval(Double($0 * stride) * 3_600) }.filter { $0 <= range.end }
        return ForEach(times, id: \.self) { tick in
            Text(tick.formatted(labels.style.hour(.defaultDigits(amPM: .narrow))))
                .lifeboardFont(.caption2)
                .monospacedDigit()
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .offset(x: 32, y: y(tick) - 8)
        }
    }

    private var scrub: some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($drag) { value, point, _ in point = value.location }
            .onChanged { _ in clear() }
            .onEnded { _ in clear() }
            .exclusively(before: TapGesture().onEnded { open() })
    }

    @ViewBuilder
    private var popover: some View {
        if let preview, let finger {
            Text(preview)
                .lifeboardFont(.support)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(width: 216, alignment: .leading)
                .background(Color.lifeboard(.bgElevated), in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.lifeboard(.borderStrong)))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { previewHeight = $0 }
                .offset(x: 60, y: max(0, min(finger - previewHeight / 2, size.height - previewHeight)))
                .allowsHitTesting(false)
        }
    }

    private func clear() {
        keyboardIndex = nil
        hover = nil
    }

    private func step(_ by: Int) {
        guard !day.busy.isEmpty else { return }
        let initial = by > 0 ? -1 : day.busy.count
        keyboardIndex = min(day.busy.count - 1, max(0, (keyboardIndex ?? initial) + by))
    }
}

/// The header’s shoreline tapers into the schedule. It is entirely decorative
/// and uses semantic paper and accent tones in both appearances.
private struct BriefingShore: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        return Path { path in
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: w, y: 0))
            path.addCurve(
                to: CGPoint(x: w * 0.84, y: h * 0.31),
                control1: CGPoint(x: w * 0.68, y: h * 0.08),
                control2: CGPoint(x: w * 1.08, y: h * 0.19)
            )
            path.addCurve(
                to: CGPoint(x: 0, y: h),
                control1: CGPoint(x: w * 0.42, y: h * 0.54),
                control2: CGPoint(x: w * 0.91, y: h * 0.75)
            )
            path.closeSubpath()
        }
    }
}

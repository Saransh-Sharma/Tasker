import LifeBoardDomain
import LifeBoardTokens
import SwiftUI

/// The form keys are also stored in Home. A linked tracker uses its stable
/// definition ID, never a guessed match on its name.
struct TrackSignalDefinition: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let size: String
    let forms: [String]

    init(_ id: String, _ title: String, _ symbol: String, _ size: String, _ forms: String) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.size = size
        self.forms = forms.split(separator: " ").map(String.init)
    }

    static let native: [Self] = [
        .init("water", "Water", "drop.fill", "small", "drops ring bars calendar"),
        .init("focus", "Focus", "timer", "tile", "clock bars line calendar"),
        .init("habits", "Habits", "checkmark.circle.fill", "wide", "checks calendar ring bars"),
        .init("steps", "Steps", "figure.walk", "large", "line bars ring calendar"),
        .init("sleep", "Sleep", "moon.stars.fill", "tile", "night line ring bars"),
        .init("mood", "Mood", "face.smiling", "tile", "mirror faces calendar line"),
        .init("energy", "Energy", "bolt.fill", "small", "cells bars line"),
        .init("tasks", "Tasks", "checklist", "wide", "checks bars ring calendar"),
        .init("minutes", "Exercise", "figure.run", "small", "ring bars calendar line"),
        .init("distance", "Distance", "point.topleft.down.to.point.bottomright.curvepath", "wide", "line bars ring"),
        .init("routine", "Routines", "repeat", "tile", "checks ring calendar bars"),
        .init("weight", "Weight", "scalemass.fill", "wide", "line bars"),
        .init("pulse", "Resting pulse", "heart.fill", "wide", "line bars")
    ]

    static let unlinked: [Self] = [
        .init("reading", "Reading", "book.fill", "tile", "clock calendar bars line"),
        .init("calm", "Meditation", "figure.mind.and.body", "tile", "clock ring calendar bars"),
        .init("daylight", "Daylight", "sun.max.fill", "tile", "sunrise bars ring calendar"),
        .init("screen", "Screen time", "iphone", "wide", "bars line calendar"),
        .init("stand", "Stand hours", "figure.stand", "small", "cells ring calendar bars"),
        .init("pages", "Pages read", "books.vertical.fill", "tile", "books calendar bars ring"),
        .init("writing", "Journal", "book.closed.fill", "wide", "calendar bars line"),
        .init("coffee", "Caffeine", "cup.and.saucer.fill", "tile", "bars line calendar"),
        .init("meetings", "Meetings", "person.2.fill", "wide", "bars calendar line"),
        .init("friends", "Social time", "person.2.fill", "small", "clock bars calendar ring"),
        .init("plants", "Plant care", "leaf.fill", "tile", "checks ring bars calendar")
    ]

    static func find(_ id: String, title: String? = nil) -> Self {
        native.first { $0.id == id } ?? unlinked.first { $0.id == id }
            ?? .init(id, title ?? "Tracker", "chart.xyaxis.line", "tile", "bars line calendar ring")
    }

    var tint: Color {
        switch id {
        case "water", "distance", "steps": .teal
        case "focus", "sleep", "calm": .indigo
        case "mood", "pulse", "weight": .pink
        case "energy", "minutes", "daylight": .orange
        default: Color(SemanticColorTokens.foundationSageInk)
        }
    }

    static func label(_ form: String) -> String {
        switch form {
        case "calendar": "Heatmap"
        case "line": "Trend"
        case "night": "Nights"
        case "cells": "Segments"
        case "mirror": "Face"
        case "clock": "Dial"
        default: form.capitalized
        }
    }
}

struct TrackSignalContent: View {
    let id: String
    let size: String
    let form: String
    let days: Int
    var selectedDate: Date?
    @Environment(\.trackSignals) private var sources
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let series = sources?.value(id) ?? .unavailable(String(localized: "Unavailable"))
        let item = TrackSignalDefinition.find(id, title: series.title)
        let dates = TrackSignalSeries.dates(count: form == "calendar" ? 28 : days)
        let date = selectedDate ?? dates.last ?? Date()
        let reading = series.points[date]
        let points = dates.map { series.points[$0] }
        let value = reading?.text ?? series.emptyText
        GeometryReader { proxy in
            let compact = size == "small" || typeSize.isAccessibilitySize || proxy.size.height < 60
            let hasPlot = !typeSize.isAccessibilitySize && proxy.size.height >= 56 && points.contains { $0 != nil }
            let horizontal = hasPlot && proxy.size.width > proxy.size.height * 1.65 && (size != "small" || proxy.size.width >= 200)
            let layout = horizontal ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Label(item.title, systemImage: item.symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                        .minimumScaleFactor(0.8)
                    Text(value)
                        .font(.system(compact ? .headline : .title3, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.72)
                        .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    if size == "large", !compact, proxy.size.height > 125 {
                        let count = points.compactMap { $0 }.count
                        Text("\(count) of \(dates.count) days recorded")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .layoutPriority(1)
                .frame(maxWidth: horizontal ? proxy.size.width * 0.48 : .infinity, alignment: .leading)
                if hasPlot {
                    let strip = compact && !horizontal && ["clock", "ring", "mirror", "calendar"].contains(form)
                    TrackSignalPlot(form: strip ? "line" : form, points: points, tint: item.tint, selected: dates.firstIndex(of: date))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
        }
        .clipped()
        .privacySensitive()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityValue(value)
        .task(id: "\(id)-\(sources?.revision ?? 0)") { await sources?.request(id) }
    }
}

/// All forms draw from the same day slots. A single point remains a dot and
/// missing days break a line. Rings without a known target fall back to history.
private struct TrackSignalPlot: View {
    let form: String
    let points: [TrackSignalPoint?]
    let tint: Color
    let selected: Int?

    var body: some View {
        let point = selected.flatMap { points.indices.contains($0) ? points[$0] : nil }
        if ["ring", "checks", "cells", "drops"].contains(form),
           let point, let goal = point.goal, goal > 0 {
            progress(value: point.value, goal: goal)
        } else if form == "sunrise", let point, let goal = point.goal, goal > 0 {
            let progress = CGFloat(min(1, max(0, point.value / goal)))
            GeometryReader { frame in
                let radius = max(1, min(frame.size.width / 2, frame.size.height) - 9)
                let center = CGPoint(x: frame.size.width / 2, y: (frame.size.height + radius) / 2)
                let arc = Path { path in
                    path.addArc(center: center, radius: radius, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                }
                arc.stroke(tint.opacity(0.2), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                arc.trimmedPath(from: 0, to: progress).stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                Image(systemName: "sun.max.fill").foregroundStyle(tint)
                    .position(x: center.x - radius * cos(progress * .pi), y: center.y - radius * sin(progress * .pi))
            }
        } else if form == "clock", let point, point.unit == "min" {
            ZStack {
                Circle().stroke(tint.opacity(0.16), lineWidth: 5)
                Circle().trim(from: 0, to: CGFloat(min(1, max(0, point.value / 60))))
                    .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                Image(systemName: "timer").foregroundStyle(tint)
            }
            .padding(4)
        } else if form == "mirror", let point, let mood = mood(for: point) {
            if let feeling = FolioFeeling.allCases.first(where: { $0.mood == mood }) {
                GeometryReader { frame in
                    FolioSidekick(size: min(frame.size.width, frame.size.height), state: feeling.pose, isMood: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                Image(mood.faceAssetName).resizable().scaledToFit()
            }
        } else if form == "faces" {
            HStack(spacing: 2) {
                ForEach(points.indices, id: \.self) { index in
                    if let point = points[index], let mood = mood(for: point) {
                        Image(mood.faceAssetName).resizable().scaledToFit()
                    } else {
                        Circle().stroke(tint.opacity(0.2)).aspectRatio(1, contentMode: .fit)
                    }
                }
            }
        } else {
            history
        }
    }

    private func mood(for point: TrackSignalPoint) -> JournalMood? {
        JournalMood.dialOrder.first { FolioFeeling.word(for: $0) == point.word }
    }

    @ViewBuilder private func progress(value: Double, goal: Double) -> some View {
        let fraction = min(1, max(0, value / goal))
        if form == "ring" || goal > 12 && form == "checks" {
            ZStack {
                Circle().stroke(tint.opacity(0.16), lineWidth: 6)
                Circle().trim(from: 0, to: CGFloat(fraction))
                    .stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                    .font(.caption.weight(.semibold)).minimumScaleFactor(0.7)
            }.padding(4)
        } else {
            let count = form == "drops" ? 8 : min(12, max(1, Int(min(goal, 12))))
            HStack(spacing: 3) {
                ForEach(0..<count, id: \.self) { i in
                    let fill = min(1, max(0, fraction * Double(count) - Double(i)))
                    Group {
                        if form == "checks" {
                            Image(systemName: fill >= 1 ? "checkmark.circle.fill" : "circle")
                                .resizable().scaledToFit().foregroundStyle(tint.opacity(fill >= 1 ? 1 : 0.4))
                        } else {
                            RoundedRectangle(cornerRadius: 5).fill(tint.opacity(0.15))
                                .overlay {
                                    GeometryReader { frame in
                                        RoundedRectangle(cornerRadius: 5).fill(tint)
                                            .frame(height: frame.size.height * fill)
                                            .frame(maxHeight: .infinity, alignment: .bottom)
                                    }
                                }
                                .mask {
                                    if form == "drops" { Image(systemName: "drop.fill").resizable().scaledToFit() }
                                    else { Rectangle() }
                                }
                        }
                    }
                }
            }
        }
    }

    private var history: some View {
        Canvas { context, size in
            guard size.height > 2, size.width > 2 else { return }
            let values = points.compactMap { $0?.value }
            let low = min(0, values.min() ?? 0)
            let high = max(0, values.max() ?? 1)
            let span = max(high - low, 0.00001)
            let heat = form == "calendar"
            let columns = heat ? 7 : max(1, points.count)
            let width = size.width / CGFloat(columns)
            let height = heat ? size.height / 4 : size.height
            var previous: CGPoint?
            for (index, point) in points.enumerated() {
                let x = width * (CGFloat(index % columns) + 0.5)
                let ratio = CGFloat(((point?.value ?? low) - low) / span)
                let color = index == selected ? tint : tint.opacity(0.72)
                if heat {
                    let rect = CGRect(x: x - width / 2, y: CGFloat(index / columns) * height, width: width, height: height)
                    let tile = Path(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: 3)
                    if point != nil { context.fill(tile, with: .color(tint.opacity(0.22 + 0.78 * ratio))) }
                    else { context.stroke(tile, with: .color(.secondary.opacity(0.22)), lineWidth: 0.8) }
                    if index == selected { context.stroke(tile, with: .color(.primary), lineWidth: 1.2) }
                    continue
                }
                guard point != nil else {
                    previous = nil
                    continue
                }
                let y = 2 + (height - 4) * (1 - ratio)
                if form == "line" || form == "faces" {
                    let current = CGPoint(x: x, y: y)
                    if let previous {
                        var line = Path()
                        line.move(to: previous)
                        line.addLine(to: current)
                        context.stroke(line, with: .color(color), lineWidth: 2)
                    }
                    let r: CGFloat = index == selected ? 3 : 1.8
                    context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(color))
                    previous = current
                } else {
                    let w = max(1, min(width * 0.66, 15))
                    let baseline = 2 + (height - 4) * (1 + CGFloat(low / span))
                    let rect = CGRect(x: x - w / 2, y: min(y, baseline), width: w, height: max(1.5, abs(y - baseline)))
                    let spine = form == "books"
                    context.fill(Path(roundedRect: rect, cornerRadius: spine ? 2 : w / 2), with: .color(color))
                    if spine, rect.height > 12 {
                        let stripe = CGRect(x: rect.minX, y: rect.minY + 4, width: rect.width, height: 2)
                        context.fill(Path(stripe), with: .color(.white.opacity(0.7)))
                    }
                }
            }
        }
    }
}

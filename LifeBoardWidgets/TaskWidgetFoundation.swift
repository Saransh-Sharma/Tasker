import SwiftUI
import WidgetKit

extension Color {
    init?(widgetHex hex: String) {
        let value = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard value.count == 6, let intValue = Int(value, radix: 16) else {
            return nil
        }
        let red = Double((intValue >> 16) & 0xFF) / 255.0
        let green = Double((intValue >> 8) & 0xFF) / 255.0
        let blue = Double(intValue & 0xFF) / 255.0
        self.init(red: red, green: green, blue: blue)
    }
}

@MainActor
enum TaskWidgetTypography {
    static let eyebrow = Theme.Typography.eyebrow
    static let caption = Theme.Typography.caption
    static let captionStrong = Theme.Typography.captionSemibold
    static let meta = Theme.Typography.meta
    static let support = Theme.Typography.support
    static let body = Theme.Typography.body
    static let bodyStrong = Theme.Typography.bodyStrong
    static let title = Theme.Typography.title3
    static let titleLarge = Theme.Typography.title2
    static let metric = Theme.Typography.metric
    static let display = Theme.Typography.display
    static let mono = Theme.Typography.monoMeta
}

struct TaskWidgetViewContext {
    let family: WidgetFamily
    let renderingMode: WidgetRenderingMode
    let showsContainerBackground: Bool
    let contrast: ColorSchemeContrast
    let reduceMotion: Bool
    let dynamicTypeSize: DynamicTypeSize
    let isStandByLike: Bool

    var isAccented: Bool {
        renderingMode == .accented
    }

    var isAccessory: Bool {
        switch family {
        case .accessoryInline, .accessoryCircular, .accessoryRectangular:
            return true
        default:
            return false
        }
    }

    var isBackgroundRemoved: Bool {
        showsContainerBackground == false
    }

    var isHighContrast: Bool {
        contrast == .increased
    }

    var outerPadding: CGFloat {
        if isStandByLike {
            return 14
        }

        switch family {
        case .systemLarge:
            return 12
        case .systemMedium:
            return 10
        case .systemSmall:
            return 9
        case .accessoryInline:
            return 0
        case .accessoryCircular:
            return 2
        case .accessoryRectangular:
            return 4
        default:
            return 6
        }
    }

    var sectionSpacing: CGFloat {
        if isStandByLike {
            return 12
        }

        switch family {
        case .systemLarge:
            return 12
        case .systemMedium:
            return 9
        case .systemSmall:
            return 7
        case .accessoryInline, .accessoryCircular:
            return 4
        case .accessoryRectangular:
            return 5
        default:
            return 7
        }
    }

    var panelSpacing: CGFloat {
        if isStandByLike {
            return 10
        }

        switch family {
        case .systemLarge:
            return 9
        case .systemMedium:
            return 7
        default:
            return 5
        }
    }

    var borderOpacity: Double {
        isHighContrast ? 0.76 : 0.36
    }

    var leadRatio: CGFloat {
        // Was 0.68: the support panel of a StandBy-style medium widget got
        // ~68pt of text width and broke "PORTFOLIO" mid-word.
        if isStandByLike {
            return 0.55
        }

        switch family {
        case .systemMedium:
            return 0.66
        case .systemLarge:
            return 0.64
        case .accessoryRectangular:
            return 0.56
        default:
            return 0.5
        }
    }

    var supportRatio: CGFloat {
        max(0.01, 1 - leadRatio)
    }

    var supportListLimit: Int {
        switch family {
        case .systemLarge:
            return 3
        case .systemMedium:
            return 2
        case .systemSmall, .accessoryRectangular:
            return 2
        default:
            return 3
        }
    }

    var heroMinHeight: CGFloat {
        if isStandByLike {
            return 92
        }

        switch family {
        case .systemSmall:
            return 88
        case .systemMedium:
            return 96
        case .systemLarge:
            return 104
        default:
            return 0
        }
    }

    var actionBandHeight: CGFloat {
        switch family {
        case .systemSmall:
            return 42
        case .systemMedium, .systemLarge:
            return 40
        default:
            return 34
        }
    }

    var chartHeight: CGFloat {
        if isStandByLike {
            return 118
        }

        switch family {
        case .systemSmall:
            return 70
        case .systemMedium:
            return 108
        case .systemLarge:
            return 132
        default:
            return 56
        }
    }

    var prefersStackedZones: Bool {
        dynamicTypeSize.isAccessibilitySize
    }
}

struct TaskWidgetScene<Content: View>: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsContainerBackground
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var alignment: Alignment = .topLeading
    var isStandByLike: Bool = false
    @ViewBuilder let content: (TaskWidgetViewContext) -> Content

    var body: some View {
        let context = TaskWidgetViewContext(
            family: family,
            renderingMode: renderingMode,
            showsContainerBackground: showsContainerBackground,
            contrast: contrast,
            reduceMotion: reduceMotion,
            dynamicTypeSize: dynamicTypeSize,
            isStandByLike: isStandByLike
        )

        content(context)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .padding(context.outerPadding)
    }
}

struct TaskWidgetContainerBackgroundModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorSchemeContrast) private var contrast
    let enabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .tint(WidgetBrand.actionPrimary)
                .containerBackground(for: .widget) {
                    if reduceTransparency || renderingMode != .fullColor || contrast == .increased {
                        WidgetBrand.canvasWarm
                    } else {
                        LinearGradient(
                            colors: [
                                WidgetBrand.canvasCool,
                                WidgetBrand.canvasWarm,
                                WidgetBrand.canvas
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .overlay {
                            RadialGradient(colors: [WidgetBrand.sunriseGold.opacity(0.23), .clear],
                                           center: UnitPoint(x: 0.72, y: 0.10),
                                           startRadius: 0, endRadius: 148)
                            LinearGradient(
                                colors: [
                                    WidgetBrand.sunriseGold.opacity(0.14),
                                    WidgetBrand.canvasWarm.opacity(0.08),
                                    .clear
                                ],
                                startPoint: .bottomLeading,
                                endPoint: .topTrailing
                            )
                        }
                    }
                }
        } else {
            content
        }
    }
}

enum TaskWidgetPanelStyle: Equatable {
    case flush
    case softSection
    case accentWash
    case contained
    case standard
    case quiet
    case accent
    case backgroundRemoved
}

struct TaskWidgetPanel<Content: View>: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsContainerBackground
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var accent: Color? = nil
    var style: TaskWidgetPanelStyle = .flush
    var padding: CGFloat = 10
    @ViewBuilder let content: () -> Content

    private var resolvedCornerRadius: CGFloat {
        Theme.CornerRadius.card
    }

    private var effectiveAccent: Color {
        accent ?? WidgetBrand.actionPrimary
    }

    private var resolvedStyle: TaskWidgetPanelStyle {
        switch style {
        case .standard:
            return .flush
        case .quiet:
            return .softSection
        case .accent:
            return .accentWash
        case .backgroundRemoved:
            return .contained
        default:
            return style
        }
    }

    private var strokeColor: Color? {
        switch resolvedStyle {
        case .flush:
            return nil
        case .softSection:
            return WidgetBrand.glassBorder.opacity(contrast == .increased ? 0.90 : 0.62)
        case .accentWash:
            return effectiveAccent.opacity(contrast == .increased ? 0.42 : 0.24)
        case .contained:
            return WidgetBrand.lineStrong.opacity(contrast == .increased ? 0.78 : 0.42)
        default:
            return nil
        }
    }

    private var fillColor: Color? {
        if showsContainerBackground == false && renderingMode == .accented {
            switch resolvedStyle {
            case .flush:
                return nil
            case .softSection:
                return effectiveAccent.opacity(contrast == .increased ? 0.16 : 0.12)
            case .accentWash:
                return effectiveAccent.opacity(contrast == .increased ? 0.20 : 0.16)
            case .contained:
                return effectiveAccent.opacity(contrast == .increased ? 0.24 : 0.18)
            default:
                return nil
            }
        }

        switch resolvedStyle {
        case .flush:
            return nil
        case .softSection:
            return reduceTransparency ? WidgetBrand.canvasElevated : WidgetBrand.glass
        case .accentWash:
            return reduceTransparency ? WidgetBrand.canvasElevated : effectiveAccent.opacity(contrast == .increased ? 0.16 : 0.11)
        case .contained:
            return reduceTransparency ? WidgetBrand.canvasElevated : WidgetBrand.glassStrong
        default:
            return nil
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: resolvedCornerRadius, style: .continuous)

        VStack(alignment: .leading, spacing: 6) {
            content()
        }
        .padding(padding)
        .background {
            if let fillColor {
                shape
                    .fill(fillColor)
                    .background {
                        if reduceTransparency == false,
                           showsContainerBackground,
                           renderingMode != .accented,
                           resolvedStyle != .flush {
                            shape.fill(.ultraThinMaterial)
                        }
                    }
                    .overlay(alignment: .top) {
                        if reduceTransparency == false,
                           resolvedStyle != .flush {
                            shape
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            WidgetBrand.sunriseHighlight,
                                            WidgetBrand.sunriseHighlight.opacity(0.05)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                        }
                    }
            }
        }
        .overlay {
            if let strokeColor {
                shape
                    .stroke(strokeColor, lineWidth: contrast == .increased ? 1.2 : 1)
            }
        }
        .shadow(
            color: resolvedStyle == .flush ? .clear : WidgetBrand.warmShadow.opacity(reduceTransparency ? 0.06 : 0.12),
            radius: reduceTransparency ? 4 : 12,
            x: 0,
            y: reduceTransparency ? 2 : 7
        )
    }
}

struct TaskWidgetSectionHeader: View {
    @Environment(\.widgetFamily) private var family

    let eyebrow: String?
    let title: String
    let detail: String?
    var accent: Color = WidgetBrand.textPrimary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                if let eyebrow {
                    Text(eyebrow.uppercased())
                        .lineLimit(1) // an eyebrow never breaks mid-word
                        .font(TaskWidgetTypography.eyebrow)
                        .foregroundStyle(WidgetBrand.textSecondary)
                }
                Text(title)
                    .font(TaskWidgetTypography.title)
                    .foregroundStyle(accent)
                    .lineLimit(family == .systemSmall ? 2 : 1)
            }
            Spacer(minLength: 6)
            if let detail {
                Text(detail)
                    .font(TaskWidgetTypography.meta)
                    .foregroundStyle(WidgetBrand.textPrimary)
                    .lineLimit(1)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(WidgetBrand.accentWash, in: Capsule())
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct TaskWidgetHeroMetric: View {
    let eyebrow: String
    let value: String
    var numericValue: Double? = nil
    let supporting: String
    var accent: Color = WidgetBrand.actionPrimary
    var alignment: HorizontalAlignment = .leading

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: alignment, spacing: 4) {
            Text(eyebrow.uppercased())
                .font(TaskWidgetTypography.eyebrow)
                .foregroundStyle(WidgetBrand.textSecondary)

            metricText
                .foregroundStyle(numericValue == nil ? WidgetBrand.textPrimary : accent)

            Text(supporting)
                .font(TaskWidgetTypography.support)
                .foregroundStyle(WidgetBrand.textSecondary)
                .lineLimit(2)
                // Without this the two-line limit never engaged and medium
                // widgets cut the line short ("No active projec…").
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([eyebrow, value, supporting].joined(separator: ". "))
    }

    @ViewBuilder
    private var metricText: some View {
        let text = Text(value)
            .font(TaskWidgetTypography.display)
            .taskWidgetNumericTransition(numericValue, reduceMotion: reduceMotion)
            .taskWidgetAccentable(if: numericValue != nil)

        if reduceMotion {
            text
        } else {
            text.animation(LifeBoardAnimation.heroReveal, value: value)
        }
    }
}

struct TaskWidgetSummaryPill: View {
    let title: String
    let value: String
    var numericValue: Double? = nil
    let tint: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Tint as a dot beside the label, the number in primary ink: pills
        // pass fill colours (gold, green, orange) that sat at 1.8–2.8:1 as
        // text on the light panel.
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
                    .widgetAccentable()
                Text(title.uppercased())
                    .font(TaskWidgetTypography.eyebrow)
                    .foregroundStyle(WidgetBrand.textSecondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(TaskWidgetTypography.metric)
                .foregroundStyle(WidgetBrand.textPrimary)
                .taskWidgetNumericTransition(numericValue, reduceMotion: reduceMotion)
                .taskWidgetAccentable(if: numericValue != nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(value)")
    }
}

struct TaskWidgetStatItem: Identifiable {
    let id = UUID()
    let title: String
    let value: String
    let tint: Color
}

struct TaskWidgetStatStrip: View {
    let items: [TaskWidgetStatItem]

    // A row when every label fits on one line, otherwise a column of
    // label–value rows. As a fixed row in a narrow support panel each label
    // broke mid-word ("DO/NE", "RES/CU/E", "NE/XT").
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        label(item)
                        value(item)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        label(item)
                        Spacer(minLength: 4)
                        value(item)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    // The tint marks *which* stat with a dot; the number itself is primary
    // ink. As tinted text the light-appearance gold, green and orange values
    // sat at 1.8–2.8:1 on the white panel.
    private func label(_ item: TaskWidgetStatItem) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(item.tint)
                .frame(width: 6, height: 6)
                .widgetAccentable()
            Text(item.title.uppercased())
                .font(TaskWidgetTypography.eyebrow)
                .foregroundStyle(WidgetBrand.textSecondary)
                .lineLimit(1)
        }
        .fixedSize()
    }

    private func value(_ item: TaskWidgetStatItem) -> some View {
        Text(item.value)
            .font(TaskWidgetTypography.bodyStrong)
            .foregroundStyle(WidgetBrand.textPrimary)
            .lineLimit(1)
    }
}

struct TaskWidgetInlineMetadata: View {
    let items: [String]

    private var filteredItems: [String] {
        items.filter { $0.isEmpty == false }
    }

    var body: some View {
        if filteredItems.isEmpty == false {
            Text(filteredItems.joined(separator: " • "))
                .font(TaskWidgetTypography.caption)
                .foregroundStyle(WidgetBrand.textSecondary)
                .lineLimit(1)
        }
    }
}

struct TaskWidgetEditorialDivider: View {
    var body: some View {
        Capsule()
            .fill(WidgetBrand.line.opacity(0.5))
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

struct TaskWidgetActionBandLabel: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let title: String
    var accent: Color = WidgetBrand.actionPrimary

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.CornerRadius.card, style: .continuous)

        HStack {
            Spacer(minLength: 0)
            Text(title)
                .font(TaskWidgetTypography.bodyStrong)
                .foregroundStyle(WidgetBrand.textInverse)
                // One line: in a small widget the band clipped a wrapped label.
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 40)
        .padding(.horizontal, 14)
        .background {
            shape
                .fill(
                    LinearGradient(
                        colors: reduceTransparency ? [accent, accent] : [accent, WidgetBrand.actionPrimaryPressed],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    shape.stroke(WidgetBrand.glassBorder.opacity(0.42), lineWidth: 1)
                }
        }
        .shadow(color: WidgetBrand.floatingShadow.opacity(reduceTransparency ? 0.10 : 0.22), radius: reduceTransparency ? 4 : 10, x: 0, y: 5)
    }
}

struct TaskWidgetTaskLine: View {
    let title: String
    var subtitle: String? = nil
    var trailing: String? = nil
    var trailingTint: Color = WidgetBrand.textSecondary
    var destination: URL? = nil
    var emphasize: Bool = false
    var titleLineLimit: Int? = nil
    var accessibilitySummary: String? = nil

    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let destination {
                Link(destination: destination) {
                    label
                }
                .buttonStyle(.plain)
            } else {
                label
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummaryText)
    }

    private var resolvedTitleLineLimit: Int {
        if let titleLineLimit {
            return titleLineLimit
        }

        switch family {
        case .systemSmall, .accessoryRectangular:
            return 2
        default:
            return emphasize ? 2 : 1
        }
    }

    private var label: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(emphasize ? TaskWidgetTypography.bodyStrong : TaskWidgetTypography.body)
                    .foregroundStyle(WidgetBrand.textPrimary)
                    .lineLimit(resolvedTitleLineLimit)
                if let subtitle {
                    Text(subtitle)
                        .font(TaskWidgetTypography.caption)
                        .foregroundStyle(WidgetBrand.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if let trailing {
                Text(trailing)
                    .font(TaskWidgetTypography.captionStrong)
                    .foregroundStyle(trailingTint)
                    .lineLimit(1)
            }
        }
    }

    private var accessibilitySummaryText: String {
        if let accessibilitySummary {
            return accessibilitySummary
        }

        return [title, subtitle, trailing]
            .compactMap { $0?.isEmpty == false ? $0 : nil }
            .joined(separator: ", ")
    }
}

struct TaskWidgetTaskList: View {
    let tasks: [TaskListWidgetTask]
    var limit: Int
    var subtitle: (TaskListWidgetTask) -> String?
    var trailing: (TaskListWidgetTask) -> String?
    var trailingTint: (TaskListWidgetTask) -> Color

    init(
        tasks: [TaskListWidgetTask],
        limit: Int,
        subtitle: @escaping (TaskListWidgetTask) -> String? = { _ in nil },
        trailing: @escaping (TaskListWidgetTask) -> String? = { _ in nil },
        trailingTint: @escaping (TaskListWidgetTask) -> Color = { _ in Color(uiColor: .secondaryLabel) }
    ) {
        self.tasks = tasks
        self.limit = limit
        self.subtitle = subtitle
        self.trailing = trailing
        self.trailingTint = trailingTint
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(tasks.prefix(limit))) { task in
                TaskWidgetTaskLine(
                    title: task.title,
                    subtitle: subtitle(task),
                    trailing: trailing(task),
                    trailingTint: trailingTint(task),
                    destination: TaskWidgetRoutes.task(task.id),
                    accessibilitySummary: [task.title, subtitle(task), trailing(task)]
                        .compactMap { $0?.isEmpty == false ? $0 : nil }
                        .joined(separator: ", ")
                )
            }
        }
    }
}

struct TaskWidgetEmptyState: View {
    let title: String
    var symbol: String
    var accent: Color = WidgetBrand.textSecondary

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .widgetAccentedRenderingMode(.accented)
                .foregroundStyle(accent)
                .accessibilityHidden(true)
                .frame(width: 24, height: 24)
                .background(WidgetBrand.glassStrong, in: Circle())
            Text(title)
                .font(TaskWidgetTypography.support)
                .foregroundStyle(WidgetBrand.textSecondary)
                .lineLimit(2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

struct TaskWidgetProgressBar: View {
    let progress: Double
    let tint: Color

    var body: some View {
        GeometryReader { geometry in
            let width = max(8, geometry.size.width * max(0, min(progress, 1)))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(WidgetBrand.glassStrong)
                    .overlay {
                        Capsule()
                            .stroke(WidgetBrand.glassBorder.opacity(0.7), lineWidth: 1)
                    }
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [tint, WidgetBrand.sunriseGold.opacity(0.78)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: width)
                    .widgetAccentable()
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

struct TaskWidgetRing: View {
    let progress: CGFloat
    let lineWidth: CGFloat
    let accent: Color
    let track: Color
    let centerText: String
    var numericValue: Double? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .stroke(track.opacity(0.46), lineWidth: lineWidth)
                .accessibilityHidden(true)
            Circle()
                .trim(from: 0, to: max(0, min(progress, 1)))
                .stroke(
                    LinearGradient(
                        colors: [accent, WidgetBrand.sunriseGold],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
                .accessibilityHidden(true)

            Text(centerText)
                .font(TaskWidgetTypography.metric)
                .foregroundStyle(WidgetBrand.textPrimary)
                .taskWidgetNumericTransition(numericValue, reduceMotion: reduceMotion)
        }
        .padding(lineWidth / 2)
        .background(WidgetBrand.glass.opacity(0.55), in: Circle())
        .overlay {
            Circle()
                .stroke(WidgetBrand.glassBorder.opacity(0.58), lineWidth: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(centerText)
    }
}

struct TaskWidgetColumn: View {
    let title: String
    let accent: Color
    let tasks: [TaskListWidgetTask]
    let fallback: String

    var body: some View {
        TaskWidgetPanel(accent: accent, style: .quiet, padding: 10) {
            Text(title.uppercased())
                .font(TaskWidgetTypography.eyebrow)
                .foregroundStyle(accent)

            if tasks.isEmpty {
                TaskWidgetEmptyState(title: fallback, symbol: "circle.dashed", accent: WidgetBrand.textSecondary)
            } else {
                TaskWidgetTaskList(
                    tasks: tasks,
                    limit: 3,
                    subtitle: { $0.shortDueLabel },
                    trailing: { $0.priorityCode },
                    trailingTint: { WidgetBrand.priority($0.priorityCode) }
                )
            }
        }
    }
}

struct TaskWidgetTwoZone<Leading: View, Trailing: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let spacing: CGFloat
    var leadingWeight: CGFloat = 0.6
    var trailingWeight: CGFloat = 0.4
    var stackedSpacing: CGFloat? = nil
    /// Below this the zones stack. It was 310, just above a medium widget's
    /// content width on current iPhones, so every two-zone medium widget
    /// stacked and pushed its second panel off the bottom ("DONE / RESCUE /
    /// NEXT", "PORTFOLIO" cut in half). Small widgets (~140pt) still stack.
    var compactWidthThreshold: CGFloat = 260
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        GeometryReader { proxy in
            let totalWidth = max(0, proxy.size.width - spacing)
            let combined = max(0.01, leadingWeight + trailingWeight)
            let leadWidth = totalWidth * (leadingWeight / combined)
            let trailingWidth = max(0, totalWidth - leadWidth)
            let shouldStack = dynamicTypeSize.isAccessibilitySize || proxy.size.width < compactWidthThreshold

            Group {
                if shouldStack {
                    VStack(alignment: .leading, spacing: stackedSpacing ?? spacing) {
                        leading()
                        trailing()
                    }
                } else {
                    HStack(alignment: .top, spacing: spacing) {
                        leading()
                            .frame(width: leadWidth, alignment: .topLeading)
                        trailing()
                            .frame(width: trailingWidth, alignment: .topLeading)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

extension View {
    @ViewBuilder
    func taskWidgetAccentable(if enabled: Bool) -> some View {
        if enabled {
            self.widgetAccentable()
        } else {
            self
        }
    }

    @ViewBuilder
    func taskWidgetNumericTransition(_ value: Double?, reduceMotion: Bool) -> some View {
        if let value {
            self
                .contentTransition(reduceMotion ? .identity : .numericText(value: value))
                .animation(reduceMotion ? nil : LifeBoardAnimation.feedbackFast, value: value)
        } else {
            self
        }
    }
}

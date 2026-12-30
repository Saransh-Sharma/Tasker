import SwiftUI
import WidgetKit

/// The task Home's Now card offers, then tomorrow's size once today is closed.
/// One timeline holds a week, so it stays true when the app does not run.
struct DayPlanWidget: Widget {
    let kind = DayPlanWidgetSnapshot.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DayPlanProvider()) { entry in
            DayPlanWidgetView(entry: entry)
                .modifier(TaskWidgetContainerBackgroundModifier(enabled: true))
        }
        .configurationDisplayName("Day Plan")
        .description("Your next task, then tomorrow.")
        .supportedFamilies([.systemSmall, .accessoryRectangular])
    }
}

struct DayPlanEntry: TimelineEntry {
    let moment: DayPlanWidgetTimeline.Moment
    var date: Date { moment.date }

    /// For the widget gallery, before the app has written a plan.
    static func sample(at now: Date) -> DayPlanEntry {
        let lead = DayPlanWidgetSnapshot.Lead(
            id: UUID(), title: String(localized: "Write proposal"),
            time: Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: now)
        )
        return DayPlanEntry(moment: .init(
            date: now, state: .first(lead), lockedState: .planned(count: 4, minutes: 320)
        ))
    }
}

struct DayPlanProvider: TimelineProvider {
    func placeholder(in context: Context) -> DayPlanEntry { .sample(at: Date()) }

    func getSnapshot(in context: Context, completion: @escaping (DayPlanEntry) -> Void) {
        let now = Date()
        let snapshot = DayPlanWidgetSnapshot.load()
        if context.isPreview, snapshot == nil {
            completion(.sample(at: now))
        } else {
            completion(entries(from: snapshot, now: now)[0])
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DayPlanEntry>) -> Void) {
        let now = Date()
        let week = entries(from: .load(), now: now)
        // Without a plan there is one entry; asking again at once would spend the budget.
        let end = max(week.last?.date ?? now, now.addingTimeInterval(60 * 60))
        completion(Timeline(entries: week, policy: .after(end)))
    }

    /// Never empty: the first is always now.
    private func entries(from snapshot: DayPlanWidgetSnapshot?, now: Date) -> [DayPlanEntry] {
        DayPlanWidgetTimeline.moments(now: now, snapshot: snapshot).map(DayPlanEntry.init(moment:))
    }
}

struct DayPlanWidgetView: View {
    let entry: DayPlanEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.redactionReasons) private var redactionReasons

    /// A locked phone gets the day's size in place of a blurred title.
    private var copy: DayPlanWidgetCopy {
        DayPlanWidgetCopy(
            redactionReasons.contains(.privacy) ? entry.moment.lockedState : entry.moment.state
        )
    }

    private var isAccessory: Bool { family == .accessoryRectangular }

    var body: some View {
        TaskWidgetScene { _ in
            WidgetFactStack(
                label: copy.label, title: copy.title, fact: copy.fact, symbol: nil, isAccessory: isAccessory
            )
        }
        .widgetURL(TaskWidgetRoutes.calendarSchedule)
    }
}

/// A label, an optional private title and a fact. When large text does not fit,
/// the label goes first, then the title shortens. The fact is never cut.
struct WidgetFactStack: View {
    let label: String?
    let title: String?
    let fact: String?
    let symbol: String?
    let isAccessory: Bool

    var body: some View {
        ViewThatFits(in: .vertical) {
            stack(showsLabel: true, titleLines: nil)
            stack(showsLabel: false, titleLines: nil)
            stack(showsLabel: false, titleLines: 2)
            stack(showsLabel: false, titleLines: 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isAccessory ? .leading : .topLeading)
        .accessibilityElement(children: .combine)
    }

    /// With nothing else to say, the label is the fact and stays.
    private func keepsLabel(_ showsLabel: Bool) -> Bool {
        showsLabel || (title == nil && fact == nil)
    }

    private func stack(showsLabel: Bool, titleLines: Int?) -> some View {
        VStack(alignment: .leading, spacing: isAccessory ? 0 : 4) {
            if let label, keepsLabel(showsLabel) {
                labelText(label)
            }
            if let title {
                Text(title)
                    .font(isAccessory ? TaskWidgetTypography.captionStrong : TaskWidgetTypography.title)
                    .foregroundStyle(primaryInk)
                    .lineLimit(titleLines)
                    .privacySensitive()
            }
            if let fact {
                Text(fact)
                    .font(factFont)
                    .foregroundStyle(title == nil ? primaryInk : secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
            }
        }
    }

    private func labelText(_ label: String) -> some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol).accessibilityHidden(true)
            }
            Text(label)
        }
        .font(isAccessory ? TaskWidgetTypography.caption : TaskWidgetTypography.support)
        .foregroundStyle(secondaryInk)
        .widgetAccentable()
    }

    private var factFont: Font {
        if title != nil { return isAccessory ? TaskWidgetTypography.caption : TaskWidgetTypography.support }
        return isAccessory ? TaskWidgetTypography.captionStrong : TaskWidgetTypography.title
    }

    /// The Lock Screen tints its own text.
    private var primaryInk: Color { isAccessory ? .primary : WidgetBrand.textPrimary }
    private var secondaryInk: Color { isAccessory ? .secondary : WidgetBrand.textSecondary }
}

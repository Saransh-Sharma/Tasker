import SwiftUI
import WidgetKit

/// The day of the last entry, and nothing about what it says. A tap opens
/// today's page.
struct JournalWidget: Widget {
    let kind = JournalWidgetSnapshot.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: JournalWidgetProvider()) { entry in
            JournalWidgetView(entry: entry)
                .modifier(TaskWidgetContainerBackgroundModifier(enabled: true))
        }
        .configurationDisplayName("Journal")
        .description("The date of your last entry.")
        // Medium stays for the ones already placed.
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct JournalWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: JournalWidgetSnapshot
}

struct JournalWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> JournalWidgetEntry {
        JournalWidgetEntry(date: Date(), snapshot: .init(lastEntryDay: nil, isLocked: false))
    }

    func getSnapshot(in context: Context, completion: @escaping (JournalWidgetEntry) -> Void) {
        completion(JournalWidgetEntry(date: Date(), snapshot: .load()))
    }

    /// The app reloads it after an entry or a change to the lock.
    func getTimeline(in context: Context, completion: @escaping (Timeline<JournalWidgetEntry>) -> Void) {
        let now = Date()
        let entry = JournalWidgetEntry(date: now, snapshot: .load())
        completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(60 * 60))))
    }
}

struct JournalWidgetView: View {
    let entry: JournalWidgetEntry
    @Environment(\.widgetFamily) private var family

    private static let symbol = "book.closed"
    private static let journalURL = URL(string: "lifeboard://journal")

    private var copy: JournalWidgetCopy { JournalWidgetCopy(entry.snapshot, now: entry.date) }

    var body: some View {
        content.widgetURL(Self.journalURL)
    }

    @ViewBuilder
    private var content: some View {
        if family == .accessoryCircular {
            circular
        } else {
            TaskWidgetScene { _ in
                WidgetFactStack(
                    label: copy.label, title: nil, fact: copy.fact, symbol: Self.symbol,
                    isAccessory: family == .accessoryRectangular
                )
            }
        }
    }

    /// The symbol goes first when the text is large; the date stays.
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            ViewThatFits {
                VStack(spacing: 0) {
                    circularSymbol
                    Text(copy.fact ?? copy.label).lineLimit(1)
                }
                if let fact = copy.fact {
                    Text(fact).lineLimit(1)
                    // "Dec" over "28".
                    Text(fact).multilineTextAlignment(.center)
                } else {
                    circularSymbol
                }
            }
            .font(TaskWidgetTypography.captionStrong)
            .padding(4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([copy.label, copy.fact].compactMap { $0 }.joined(separator: ", "))
    }

    private var circularSymbol: some View {
        Image(systemName: Self.symbol).widgetAccentable()
    }
}

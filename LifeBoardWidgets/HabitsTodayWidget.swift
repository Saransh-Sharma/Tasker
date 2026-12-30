import SwiftUI
import WidgetKit
#if canImport(AppIntents)
import AppIntents
#endif

/// Today's habits, loggable without opening the app: one ring small, four
/// medium, five rows large, and one on the Lock Screen. A tap is queued, shown
/// at once, and can be taken back here for five minutes; the app applies the
/// queue the next time it runs.
struct HabitsTodayWidget: Widget {
    let kind = "HabitsTodayWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: HabitsTodayProvider()) { entry in
            HabitsTodayWidgetView(entry: entry)
                .modifier(TaskWidgetContainerBackgroundModifier(enabled: true))
        }
        .configurationDisplayName("Habits")
        .description("Log today’s habits.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular])
    }
}

struct HabitsTodayEntry: TimelineEntry {
    let date: Date
    let snapshot: TaskListWidgetHabitSnapshot
    let undo: HabitWidgetUndo?
}

struct HabitsTodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> HabitsTodayEntry {
        HabitsTodayEntry(date: Date(), snapshot: .empty, undo: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (HabitsTodayEntry) -> Void) {
        completion(HabitsTodayEntry(date: Date(), snapshot: TaskListWidgetSnapshot.loadWithWaitingTaps().habit, undo: nil))
    }

    /// The second entry is what takes Undo away: no code runs at that moment.
    func getTimeline(in context: Context, completion: @escaping (Timeline<HabitsTodayEntry>) -> Void) {
        let now = Date()
        let habits = TaskListWidgetSnapshot.loadWithWaitingTaps().habit
        let entries = HabitWidgetTimeline.moments(now: now, undo: HabitWidgetUndo.load()).map {
            HabitsTodayEntry(date: $0.date, snapshot: habits, undo: $0.undo)
        }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(60 * 60))))
    }
}

struct HabitsTodayWidgetView: View {
    let entry: HabitsTodayEntry
    @Environment(\.widgetFamily) private var family

    /// A lapse-only habit is clean by default and never asks for a log.
    private var habits: [TaskListWidgetHabitPrimary] {
        let today = entry.snapshot.today ?? entry.snapshot.primaryHabit.map { [$0] } ?? []
        return today.filter { $0.todayState != .tracking }
    }

    /// The one just tapped, so its Undo stays beside it, else the next to do.
    private var featured: TaskListWidgetHabitPrimary? {
        habits.first { $0.habitID == entry.undo?.tap.habitID }
            ?? habits.first { $0.todayState != .completedToday }
            ?? habits.first
    }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .systemSmall: small
        case .systemLarge: large
        default: medium
        }
    }

    // MARK: Sizes

    private var small: some View {
        TaskWidgetScene { context in
            if let habit = featured {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top) {
                        HabitsTodayRing(habit: habit, side: 56, reduceMotion: context.reduceMotion)
                        Spacer(minLength: 0)
                        undoButton
                    }
                    Spacer(minLength: 0)
                    HabitWidgetName(habit: habit, font: TaskWidgetTypography.bodyStrong)
                    Text(HabitWidgetFacts(habit: habit).line)
                        .font(TaskWidgetTypography.support)
                        .foregroundStyle(WidgetBrand.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                empty
            }
        }
        .widgetURL(featured.flatMap(HabitWidgetName.url) ?? Self.boardURL)
    }

    private var medium: some View {
        TaskWidgetScene { context in
            VStack(alignment: .leading, spacing: context.sectionSpacing) {
                header
                if habits.isEmpty {
                    empty
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(habits.prefix(4)) { habit in
                            VStack(spacing: 4) {
                                HabitsTodayRing(habit: habit, reduceMotion: context.reduceMotion)
                                HabitWidgetName(habit: habit, font: TaskWidgetTypography.support, isLink: true)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .widgetURL(Self.boardURL)
    }

    /// As many 44-point rows as the shortest large widget holds under a header.
    private static let largeRows = 5

    private var large: some View {
        TaskWidgetScene { context in
            VStack(alignment: .leading, spacing: 0) {
                header
                if habits.isEmpty {
                    empty
                } else {
                    ForEach(habits.prefix(Self.largeRows)) { habit in
                        row(habit, reduceMotion: context.reduceMotion)
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .widgetURL(Self.boardURL)
    }

    @ViewBuilder
    private var circular: some View {
        if let habit = featured {
            HabitsTodayRing(habit: habit, side: 52, isLockScreen: true, reduceMotion: true)
                .widgetURL(HabitWidgetName.url(habit))
        } else {
            Image(systemName: "repeat")
                .font(.system(size: 22, weight: .semibold))
                .accessibilityLabel("Habits")
                .widgetURL(Self.boardURL)
        }
    }

    // MARK: Parts

    private static let boardURL = URL(string: "lifeboard://habits")

    private var header: some View {
        let done = entry.snapshot.completedTodayCount
        let total = done + entry.snapshot.dueCount
        return HStack(spacing: 8) {
            Text(total > 0 ? "Habits · \(done) of \(total)" : "Habits")
                .font(TaskWidgetTypography.title)
                .foregroundStyle(WidgetBrand.textPrimary)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            undoButton
        }
    }

    private var empty: some View {
        Text("No habits today")
            .font(TaskWidgetTypography.support)
            .foregroundStyle(WidgetBrand.textSecondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private func row(_ habit: TaskListWidgetHabitPrimary, reduceMotion: Bool) -> some View {
        HStack(spacing: 8) {
            HabitsTodayRing(habit: habit, side: 36, reduceMotion: reduceMotion)
            VStack(alignment: .leading, spacing: 0) {
                HabitWidgetName(habit: habit, font: TaskWidgetTypography.support, isLink: true)
                Text(HabitWidgetFacts(habit: habit).line)
                    .font(TaskWidgetTypography.caption)
                    .foregroundStyle(WidgetBrand.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            HabitWidgetWeek(days: habit.week)
        }
        .frame(height: 44)
    }

    @ViewBuilder
    private var undoButton: some View {
        #if canImport(AppIntents)
        if let undo = entry.undo {
            Button(intent: UndoHabitTapFromWidgetIntent(commandID: undo.tap.commandID)) {
                Text("Undo")
                    .font(TaskWidgetTypography.captionStrong)
                    .foregroundStyle(WidgetBrand.textPrimary)
                    .padding(.horizontal, 12)
                    .frame(minWidth: 44, minHeight: 28)
                    .overlay(Capsule().strokeBorder(WidgetBrand.lineStrong, lineWidth: 1))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    // Reaches past the header line without pushing the rings down.
                    .padding(.vertical, -8)
            }
            .buttonStyle(.plain)
        }
        #endif
    }
}

/// A habit's name. As a link it opens that habit; a small widget has only its
/// one link, set on the whole widget.
struct HabitWidgetName: View {
    let habit: TaskListWidgetHabitPrimary
    let font: Font
    var isLink = false

    static func url(_ habit: TaskListWidgetHabitPrimary) -> URL? {
        URL(string: "lifeboard://habits/habit/\(habit.habitID.uuidString)")
    }

    var body: some View {
        if isLink, let url = Self.url(habit) {
            Link(destination: url) { name }
        } else {
            name
        }
    }

    /// Home Screen widgets also show on a locked iPad and in StandBy, where the
    /// system hides what is marked private.
    private var name: some View {
        Text(habit.title)
            .font(font)
            .foregroundStyle(WidgetBrand.textPrimary)
            .lineLimit(1)
            .privacySensitive(habit.lockScreenName == nil)
    }
}

/// One habit's ring, drawn here because the app's `HabitProgressRing` is not in
/// the widget target. A tap follows the app's rule: a yes/no habit is done, or
/// back to not done; an amount goes up one step.
struct HabitsTodayRing: View {
    let habit: TaskListWidgetHabitPrimary
    var side: CGFloat = 44
    /// Names nothing about a habit someone is quitting.
    var isLockScreen = false
    let reduceMotion: Bool

    private var isDone: Bool { habit.todayState == .completedToday }

    private var progress: Double {
        guard let target = habit.targetValue, target > 0 else { return isDone ? 1 : 0 }
        return min(1, max(0, (habit.currentAmount ?? 0) / target))
    }

    private var name: String {
        isLockScreen ? habit.lockScreenName ?? String(localized: "Habit") : habit.title
    }

    var body: some View {
        #if canImport(AppIntents)
        let id = habit.habitID.uuidString
        if habit.targetValue != nil {
            Button(intent: LogHabitStepFromWidgetIntent(habitID: id, step: habit.stepValue ?? 1)) { ring }
                .modifier(HabitRingAction(label: "Add to \(name)", value: spoken))
        } else if isDone {
            Button(intent: ClearHabitFromWidgetIntent(habitID: id)) { ring }
                .modifier(HabitRingAction(label: "Clear \(name)", value: spoken))
        } else {
            Button(intent: CompleteHabitFromWidgetIntent(habitID: id, isQuitHabit: habit.isQuitHabit ?? false)) { ring }
                .modifier(HabitRingAction(label: "Log \(name)", value: spoken))
        }
        #else
        ring
        #endif
    }

    private var spoken: String { HabitWidgetFacts(habit: habit).spoken }

    private var ring: some View {
        let width = max(3, side * 0.11)
        return ZStack {
            Circle()
                .strokeBorder(WidgetBrand.lineStrong, lineWidth: width)
                .opacity(0.6)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(WidgetBrand.sunriseGold, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(width / 2)
                .widgetAccentable()
                .animation(MotionProfile.localState.animation(reduceMotion: reduceMotion), value: progress)
            center
        }
        .frame(width: side, height: side)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }

    /// A shape for each state: check, small disc, number, or the habit's own.
    @ViewBuilder
    private var center: some View {
        switch habit.todayMark {
        case .done:
            Image(systemName: "checkmark")
                .font(.system(size: side * 0.34, weight: .bold))
                .foregroundStyle(WidgetBrand.sunriseGoldDeep)
                .widgetAccentable()
        case .small:
            HabitWidgetMarkGlyph(mark: .small, side: side * 0.4)
        default:
            if let readout {
                Text(readout)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(WidgetBrand.textPrimary)
            } else if side >= 44 {
                Image(systemName: habit.isQuitHabit == true ? "shield.lefthalf.filled" : habit.iconSymbolName)
                    .font(.system(size: side * 0.32, weight: .semibold))
                    .foregroundStyle(WidgetBrand.textPrimary)
            }
        }
    }

    /// "5/8" where it fits, else a percentage; nothing in a small ring.
    private var readout: String? {
        guard side >= 44, let target = habit.targetValue else { return nil }
        let unit: Double = habit.targetIsTimed == true ? 60 : 1
        let text = "\(Int((habit.currentAmount ?? 0) / unit))/\(Int((target / unit).rounded()))"
        return text.count <= 5 ? text : "\(Int(progress * 100))%"
    }
}

private struct HabitRingAction: ViewModifier {
    let label: String
    let value: String

    func body(content: Content) -> some View {
        content
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityValue(value)
    }
}

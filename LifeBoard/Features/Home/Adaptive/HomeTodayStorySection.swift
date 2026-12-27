import SwiftUI
import LifeBoardDomain

/// One row of Home's "Up next": a calendar event, a planned block, or a timed
/// task, whichever the person will meet next.
struct HomeUpNextItem: Identifiable, Equatable {
    enum Kind: Equatable { case event, block, task }

    let id: String
    let title: String
    let startAt: Date
    let endAt: Date?
    let kind: Kind
    let isHappeningNow: Bool

    var symbol: String {
        switch kind {
        case .event: "calendar"
        case .block: "square.stack.3d.up"
        case .task: "checkmark.circle"
        }
    }

    /// The task behind a task row, so tapping it opens that task rather than
    /// the whole day. Blocks and calendar events have no single entity.
    var taskID: UUID? {
        guard kind == .task, id.hasPrefix("task:") else { return nil }
        return UUID(uuidString: String(id.dropFirst("task:".count)))
    }

    /// Everything still ahead today (or under way), soonest first. A block that
    /// carries a task and the task itself are one thing, so the task row is
    /// dropped; so are duplicates of the same title at the same minute, which is
    /// how an internal block reappears as a fixed commitment.
    static func build(
        commitments: [PlanningFixedCommitment],
        blocks: [InternalTimeBlock],
        plannedTasks: [PlanningTaskSummary],
        now: Date,
        calendar: Calendar = .current,
        limit: Int = 3
    ) -> [HomeUpNextItem] {
        var items: [HomeUpNextItem] = []
        var seen: Set<String> = []
        func key(_ title: String, _ start: Date) -> String {
            "\(title.lowercased())|\(Int(start.timeIntervalSince1970 / 60))"
        }
        func append(_ item: HomeUpNextItem) {
            guard calendar.isDate(item.startAt, inSameDayAs: now) || item.isHappeningNow else { return }
            guard seen.insert(key(item.title, item.startAt)).inserted else { return }
            items.append(item)
        }
        for event in commitments where event.endAt > now {
            append(.init(
                id: "event:\(event.id)", title: event.title, startAt: event.startAt, endAt: event.endAt,
                kind: event.source == .externalCalendar ? .event : .block,
                isHappeningNow: event.startAt <= now
            ))
        }
        let blockTaskIDs = Set(blocks.compactMap(\.taskID))
        for block in blocks where block.endAt > now {
            append(.init(
                id: "block:\(block.id.uuidString)", title: block.title, startAt: block.startAt, endAt: block.endAt,
                kind: .block, isHappeningNow: block.startAt <= now
            ))
        }
        var seenTaskIDs: Set<UUID> = []
        for task in plannedTasks where blockTaskIDs.contains(task.id) == false {
            guard seenTaskIDs.insert(task.id).inserted, let start = task.scheduledStartAt else { continue }
            let end = task.scheduledEndAt
            guard (end ?? start) > now else { continue }
            append(.init(
                id: "task:\(task.id.uuidString)", title: task.title, startAt: start, endAt: end,
                kind: .task, isHappeningNow: start <= now
            ))
        }
        return Array(items.sorted { $0.startAt < $1.startAt }.prefix(limit))
    }
}

/// "Up next" — what the person will meet next today, with times, and the one
/// recovery door (overdue work) that used to be reachable only by typing
/// "/overdue". It replaced "Day ahead", which never showed an event and whose
/// empty state sent people to Eva instead of letting them capture.
struct HomeTodayStorySection: View {
    let lifeOSStore: HomeLifeOSProjectionStore
    let router: AppRouter
    let palette: DaypartPalette

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = referenceTime(context.date)
            let items = Self.upNextItems(lifeOSStore: lifeOSStore, now: now)
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HomeSectionHeading("Up next", palette: palette)
                    VStack(spacing: 0) {
                        ForEach(items) { item in
                            HomeUpNextRow(item: item, now: now, palette: palette) {
                                // A task opens itself on Home's stack; a block or a
                                // calendar event only makes sense inside the day.
                                if let taskID = item.taskID {
                                    router.navigate(.taskDetail(taskID), in: .home)
                                } else {
                                    router.navigate(.planDay, in: .plan)
                                }
                            }
                            if item.id != items.last?.id {
                                Divider()
                            }
                        }

                    }
                    .padding(.horizontal, 16)
                    .lifeBoardWidgetGlass(palette: palette, homeTile: true)
                }
                .padding(.top, 20)
                .accessibilityIdentifier("home.todayStory")
            }
        }
    }

    private func referenceTime(_ current: Date) -> Date {
        #if DEBUG && targetEnvironment(simulator)
        if HomeProductionEvidenceProfile.enabled {
            switch HomeProductionEvidenceProfile.arrangement {
            case "scheduled": return HomeReferenceClock.now
            case "closed": return HomeReferenceClock.now.addingTimeInterval(12 * 3600)
            default: break
            }
        }
        #endif
        return current
    }

    /// Plan's day snapshot only counts tasks that carry a planning day, but a
    /// task given a time in the editor is on today's agenda without one — the
    /// same agenda "Today's tasks" reads. Both sources, deduplicated by ID.
    static func upNextItems(lifeOSStore: HomeLifeOSProjectionStore, now: Date) -> [HomeUpNextItem] {
        let snapshot = lifeOSStore.planSnapshot
        return HomeUpNextItem.build(
            commitments: snapshot?.commitments ?? [],
            blocks: snapshot?.blocks ?? [],
            plannedTasks: (snapshot?.plannedTasks ?? []) + lifeOSStore.taskAgenda.dueTasks,
            now: now
        )
    }
}

private struct HomeUpNextRow: View {
    /// Grows with Dynamic Type; a fixed 58 wrapped "10:30 AM" onto two or three
    /// lines at large sizes.
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) var timeColumnWidth: CGFloat = 58

    let item: HomeUpNextItem
    let now: Date
    let palette: DaypartPalette
    let onOpen: () -> Void

    private var timeText: String {
        item.isHappeningNow ? String(localized: "Now") : item.startAt.formatted(date: .omitted, time: .shortened)
    }

    private var detailText: String {
        let kind = switch item.kind {
        case .event: String(localized: "Calendar")
        case .block: String(localized: "Time block")
        case .task: String(localized: "Task")
        }
        guard let end = item.endAt else { return kind }
        if item.isHappeningNow {
            let minutes = max(1, Int(end.timeIntervalSince(now) / 60))
            return String(localized: "\(kind) · \(minutes) min left")
        }
        let endText = end.formatted(date: .omitted, time: .shortened)
        return String(localized: "\(kind) · until \(endText)")
    }

    var body: some View {
        Button(action: onOpen) {
            let stacked = typeSize.isAccessibilitySize
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
            layout {
                Text(timeText)
                    .lifeboardFont(.caption1)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(item.isHappeningNow ? palette.color(for: .foreground) : palette.color(for: .foregroundSecondary))
                    .frame(width: stacked ? nil : timeColumnWidth, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    Group {
                        if stacked { Text(item.title) }
                        else { Label(item.title, systemImage: item.symbol) }
                    }
                        .lifeboardFont(.support)
                        .fontWeight(.semibold)
                        .lineLimit(stacked ? nil : 2)
                    Text(detailText)
                        .lifeboardFont(.caption1)
                        .foregroundStyle(palette.color(for: .foregroundSecondary))
                }
                .fixedSize(horizontal: false, vertical: true)
                if !stacked {
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .lifeboardFont(.caption1)
                        .flipsForRightToLeftLayoutDirection(true)
                        .foregroundStyle(palette.color(for: .foregroundSecondary))
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(item.taskID == nil ? "Opens today in Plan" : "Opens the task")
    }
}

struct HomeUpNextRescueRow: View {
    /// Grows with Dynamic Type; a fixed 58 wrapped "10:30 AM" onto two or three
    /// lines at large sizes.
    @ScaledMetric(relativeTo: .caption) var timeColumnWidth: CGFloat = 58

    let count: Int
    let palette: DaypartPalette
    let onRescue: () -> Void

    var body: some View {
        Button(action: onRescue) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.uturn.forward.circle")
                    .lifeboardFont(.headline)
                    .frame(width: timeColumnWidth, alignment: .leading)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(count == 1 ? "1 task from earlier" : "\(count) tasks from earlier")
                        .lifeboardFont(.support)
                        .fontWeight(.semibold)
                    Text("Sort what’s left")
                        .lifeboardFont(.caption1)
                        .foregroundStyle(palette.color(for: .foregroundSecondary))
                }
                Spacer(minLength: 8)
                Text("Rescue")
                    .lifeboardFont(.caption1)
                    .fontWeight(.semibold)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.upNext.rescue")
    }
}

@MainActor
enum HomePlanningHandoff {
    static var pending: (PlanningDay, PlanningScenario)?
}

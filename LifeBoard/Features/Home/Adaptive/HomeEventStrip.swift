import SwiftUI
import LifeBoardDomain

/// Today's calendar events, trimmed to what fits above the tasks.
struct HomeEventStripModel: Equatable {
    struct Row: Identifiable, Equatable {
        let id: String
        let title: String
        let startAt: Date
        let endAt: Date
        let isPast: Bool
        let isHappeningNow: Bool
    }

    static let limit = 3

    var rows: [Row] = []
    /// Events still ahead that have no row.
    var moreCount = 0

    /// The next events come first; earlier ones fill any place left, and only
    /// while something is still ahead. All-day events never reach the plan
    /// snapshot, and anything over four hours is a backdrop, not an event to meet.
    /// - Parameter excludedID: the event the Now card already shows.
    static func build(
        commitments: [PlanningFixedCommitment],
        now: Date,
        excludedID: String? = nil,
        calendar: Calendar = .current
    ) -> HomeEventStripModel {
        let events = commitments
            .filter { event in
                event.source == .externalCalendar
                    && event.id != excludedID
                    && event.duration <= HomeHeroCommitmentPolicy.longestCommitment
                    && (calendar.isDate(event.startAt, inSameDayAs: now) || (event.startAt <= now && event.endAt > now))
            }
            .sorted { ($0.startAt, $0.id) < ($1.startAt, $1.id) }
        let ahead = events.filter { $0.endAt > now }
        guard ahead.isEmpty == false else { return .init() }
        let shownAhead = ahead.prefix(limit)
        let past = events.filter { $0.endAt <= now }.suffix(limit - shownAhead.count)
        return .init(
            rows: (past + shownAhead).map {
                Row(id: $0.id, title: $0.title, startAt: $0.startAt, endAt: $0.endAt,
                    isPast: $0.endAt <= now, isHappeningNow: $0.startAt <= now && $0.endAt > now)
            },
            moreCount: ahead.count - shownAhead.count
        )
    }
}

/// Up to three thin event rows above the tasks. Draws nothing without events,
/// but stays mounted so its minute clock keeps running.
struct HomeEventStrip: View {
    let lifeOSStore: HomeLifeOSProjectionStore
    let router: AppRouter
    let palette: DaypartPalette
    /// The event the Now card on screen already shows.
    let nowEventID: String?

    var body: some View {
        TimelineView(.everyMinute) { context in
            let model = HomeEventStripModel.build(
                commitments: lifeOSStore.planSnapshot?.commitments ?? [],
                now: referenceTime(context.date),
                excludedID: nowEventID
            )
            if model.rows.isEmpty == false {
                VStack(spacing: 0) {
                    ForEach(model.rows) { row in
                        HomeEventRow(row: row, palette: palette, onOpen: openDay)
                    }
                    if model.moreCount > 0 {
                        Button(action: openDay) {
                            Text("+\(model.moreCount) more")
                                .lifeboardFont(.support)
                                .foregroundStyle(palette.color(for: .foregroundSecondary))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(model.moreCount == 1
                            ? String(localized: "1 more event") : String(localized: "\(model.moreCount) more events"))
                        .accessibilityHint("Opens today in Plan")
                        .accessibilityIdentifier("home.eventStrip.more")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .lifeBoardWidgetGlass(palette: palette, homeTile: true)
                .padding(.top, 20)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("home.eventStrip")
            }
        }
    }

    private func openDay() {
        Haptic.pick.play()
        router.navigate(.planDay, in: .plan)
    }

    private func referenceTime(_ current: Date) -> Date {
        #if DEBUG && targetEnvironment(simulator)
        if HomeProductionEvidenceProfile.enabled {
            // The closed-day capture stands for the evening of its fixture.
            return HomeReferenceClock.now.addingTimeInterval(HomeProductionEvidenceProfile.arrangement == "closed" ? 12 * 3_600 : 0)
        }
        #endif
        return current
    }
}

private struct HomeEventRow: View {
    let row: HomeEventStripModel.Row
    let palette: DaypartPalette
    let onOpen: () -> Void
    /// Lines the titles up; grows with the text it holds.
    @ScaledMetric(relativeTo: .caption) private var timeWidth: CGFloat = 68
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: onOpen) {
            // Not `AdaptiveStack`: a long title should shorten here, not stack the row.
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Text(row.isHappeningNow ? String(localized: "Now") : row.startAt.formatted(date: .omitted, time: .shortened))
                    .lifeboardFont(.monoMeta)
                    .foregroundStyle(secondary)
                    .frame(minWidth: typeSize.isAccessibilitySize ? nil : timeWidth, alignment: .leading)
                Text(row.title)
                    .lifeboardFont(.body)
                    .foregroundStyle(row.isPast ? secondary : palette.color(for: .foreground))
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(LifeBoardDuration.text(seconds: row.endAt.timeIntervalSince(row.startAt)))
                    .lifeboardFont(.meta)
                    .foregroundStyle(secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(row.isPast ? String(localized: "Ended") : "")
        .accessibilityHint("Opens today in Plan")
    }

    private var secondary: Color { palette.color(for: .foregroundSecondary) }
}

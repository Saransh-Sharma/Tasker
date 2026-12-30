import LifeBoardDomain
import LifeBoardUI
import SwiftUI

/// Persists only view state while the sheet is open. Invalidating sensitive
/// content does not throw away the expanded row or the reader’s position.
@MainActor
@Observable
final class BriefingReadingState {
    var expanded: Set<BriefingPaper.Section> = []
    var selected: [BriefingPaper.Section: String] = [:]
}

struct BriefingRows: View {
    let group: BriefingPaper.Group
    let date: Date
    let first: Bool
    let state: BriefingReadingState
    let store: DayCloseStore?
    let currentID: String?
    let muted: Bool
    let play: (String) -> Void
    let open: (AppRoute) -> Void
    let refresh: @MainActor () async -> Void
    let backToClose: () -> Void
    private var expanded: Bool { state.expanded.contains(group.id) }
    private var selected: String? { state.selected[group.id] }
    @AccessibilityFocusState private var focused: String?
    @Environment(\.dynamicTypeSize) private var type

    private var rows: [BriefingPaper.Row] { expanded ? group.all ?? group.rows : group.rows }
    private var hero: Bool { group.id == .plan || group.id == .recap }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !first { Divider() }
            if !group.title.isEmpty { heading }
            if group.id == .habits && group.rows.contains(where: { !$0.marks.isEmpty }) {
                mapHeading
            }
            ForEach(rows) { row in
                rowControl(row)
                    .accessibilityFocused($focused, equals: row.id)
                    .accessibilityIdentifier("briefing.row.\(row.id)")
                if selected == row.id { expandedDetails(row) }
            }
            if group.id == .deadlines { DeadlinePlanReceipt(onChanged: refresh) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("briefing.section.\(group.id.rawValue)")
        .lifeBoardMotion(.cardReflow, value: selected)
        .lifeBoardMotion(.cardReflow, value: expanded)
        .onAppear {
            if let selected, rows.contains(where: { $0.id == selected }) { focused = selected }
            if group.id == .writing { JournalContentVisibility.begin() }
        }
        .onDisappear { if group.id == .writing { JournalContentVisibility.end() } }
    }

    @ViewBuilder
    private var heading: some View {
        if group.all != nil {
            Button {
                if expanded { state.expanded.remove(group.id) }
                else { state.expanded.insert(group.id) }
            } label: { headingLabel }
                .buttonStyle(.plain)
                .accessibilityIdentifier("briefing.all.\(group.id.rawValue)")
        } else {
            headingLabel.accessibilityAddTraits(.isHeader)
        }
    }

    private var headingLabel: some View {
        AdaptiveStack(spacing: 8, stackedSpacing: 4) {
            if hero {
                Text([group.title, group.fact].filter { !$0.isEmpty }.joined(separator: RowFact.separator))
                    .lifeboardFont(.sectionTitle)
                    .monospacedDigit()
            } else {
                Text(group.title).lifeboardFont(.headline)
            }
            Spacer(minLength: 4)
            if !hero, !group.fact.isEmpty {
                Text(group.fact)
                    .lifeboardFont(.support)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .monospacedDigit()
            }
            if group.all != nil {
                HStack(spacing: 4) {
                    Text(expanded ? "Show less" : "See all")
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").accessibilityHidden(true)
                }
                .lifeboardFont(.buttonSmall)
                .foregroundStyle(Color.lifeboard(.accentPrimary))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .fixedSize(horizontal: false, vertical: true)
        .background { highlight(group.headingID) }
    }

    @ViewBuilder
    private func rowControl(_ row: BriefingPaper.Row) -> some View {
        if row.expands {
            let button = Button {
                state.selected[group.id] = selected == row.id ? nil : row.id
            } label: {
                label(row)
            }
            .buttonStyle(.plain)
            .accessibilityValue(selected == row.id ? Text("Expanded") : Text("Collapsed"))
            if !muted, row.speech != nil {
                button.contextMenu {
                    Button("Play from here", systemImage: "play.fill") { play(row.id) }
                }
                .accessibilityAction(named: Text("Play from here")) { play(row.id) }
            } else { button }
        } else {
            label(row)
        }
    }

    private func label(_ row: BriefingPaper.Row) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let progress = row.progress {
                ProgressView(value: progress)
                    .tint(Color.lifeboard(.accentPrimary))
                    .accessibilityHidden(true)
            }
            if group.id == .habits && !row.marks.isEmpty {
                habitLabel(row)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        title(row).fixedSize(horizontal: true, vertical: true)
                        Spacer(minLength: 4)
                        accessory(row).fixedSize(horizontal: true, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        title(row)
                        accessory(row)
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .fixedSize(horizontal: false, vertical: true)
        .background { highlight(row.id) }
        .accessibilityElement(children: .combine)
    }

    private func title(_ row: BriefingPaper.Row) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(row.title)
                .lifeboardFont(.bodyStrong)
                .foregroundStyle(Color.lifeboard(row.emphasis ? .accentPrimary : .textPrimary))
            if !row.subtitle.isEmpty {
                Text(row.subtitle).lifeboardFont(.support).foregroundStyle(Color.lifeboard(.textSecondary))
            }
            if let id = row.decision, let direction = store?.decisions[id] {
                Text("Draft · \(direction.title)")
                    .lifeboardFont(.support)
                    .foregroundStyle(Color.lifeboard(.accentPrimary))
            }
        }
    }

    /// One measure for all names and a second baseline for the fact and
    /// the seven dates. A long name never shifts the calendar columns.
    private func habitLabel(_ row: BriefingPaper.Row) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(row.title)
                .lifeboardFont(.bodyStrong)
                .frame(maxWidth: .infinity, alignment: .leading)
            let fact = Text(row.subtitle)
                .lifeboardFont(.support)
                .foregroundStyle(Color.lifeboard(.textSecondary))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    fact.fixedSize(horizontal: true, vertical: true)
                    Spacer(minLength: 4)
                    accessory(row)
                }
                VStack(alignment: .leading, spacing: 4) {
                    fact
                    accessory(row).frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }

    @ViewBuilder
    private func accessory(_ row: BriefingPaper.Row) -> some View {
        if !row.marks.isEmpty {
            let marks = BriefingHabit.week(row.marks)
            let lines = HabitDayLine.lines(through: marks)
            let tint = Color.lifeboard(.accentPrimary)
            HStack(spacing: 0) {
                ForEach(marks.indices, id: \.self) { index in
                    ZStack {
                        if marks[index] == .notStarted {
                            Capsule().fill(Color.lifeboard(.borderStrong)).frame(width: 7, height: 1.5)
                        } else {
                            if group.id == .habits { HabitDayLineShape(line: lines[index], tint: tint) }
                            HabitDayMarkGlyph(kind: marks[index], tint: tint, side: 12)
                        }
                        if index == 6 {
                            Circle().strokeBorder(tint, lineWidth: 1).frame(width: 19, height: 19)
                        }
                    }
                    .frame(width: 20, height: 20)
                }
            }
            .fixedSize()
            .accessibilityHidden(true)
        } else if !row.trailing.isEmpty {
            Text(row.trailing)
                .lifeboardFont(.support)
                .monospacedDigit()
                .foregroundStyle(Color.lifeboard(row.emphasis ? .accentPrimary : .textSecondary))
        }
    }

    private var mapHeading: some View {
        HStack(spacing: 8) {
            Text("Last 7 days")
            Spacer(minLength: 4)
            if !type.isAccessibilitySize {
                HStack(spacing: 0) {
                    ForEach(-6...0, id: \.self) { offset in
                        let day = Calendar.current.date(byAdding: .day, value: offset, to: date) ?? date
                        Text(day.formatted(.dateTime.weekday(.narrow))).frame(width: 20)
                    }
                }
                .accessibilityHidden(true)
            }
        }
        .lifeboardFont(.meta)
        .foregroundStyle(Color.lifeboard(.textSecondary))
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private func highlight(_ id: String) -> some View {
        if id == currentID {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.lifeboard(.accentWash))
                .accessibilityHidden(true)
        }
    }

    private func expandedDetails(_ row: BriefingPaper.Row) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(row.details.indices, id: \.self) { index in
                Text(row.details[index]).lifeboardFont(.support)
            }
            ForEach(row.children) { child in
                if let route = child.route {
                    Button { open(route) } label: { label(child) }
                        .buttonStyle(.plain)
                } else { label(child) }
            }
            if let store, let id = row.decision, !store.alreadyClosed {
                choices(store, for: id)
            }
            AdaptiveStack(spacing: 12, stackedSpacing: 8) {
                if let due = row.deadline {
                    PlanDeadlineButton(taskID: due.id, dueDate: due.due, onChanged: refresh)
                }
                if let route = row.route {
                    Button {
                        open(route)
                    } label: {
                        Label(openTitle(route), systemImage: "chevron.forward")
                            .lifeboardFont(.buttonSmall)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.lifeboard(.accentPrimary))
                    .accessibilityIdentifier("briefing.source.\(row.id)")
                }
            }
        }
        .padding(.leading, 12)
        .padding(.bottom, 8)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func choices(_ store: DayCloseStore, for taskID: UUID) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: type.isAccessibilitySize ? 200 : 120), spacing: 8)], spacing: 8) {
            ForEach(DayCloseDirection.allCases, id: \.self) { direction in
                let picked = store.decisions[taskID] == direction
                Button {
                    store.decide(direction, for: taskID)
                    Haptic.pick.play()
                    if store.isAskingThirdMove(taskID) { backToClose() }
                } label: {
                    Text(direction.title)
                        .lifeboardFont(.buttonSmall)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(Color.lifeboard(picked ? .accentOnPrimary : .textPrimary))
                        .background(Color.lifeboard(picked ? .actionPrimary : .surfaceSecondary), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(picked ? .isSelected : [])
                .accessibilityIdentifier("briefing.draft.\(direction.rawValue)")
            }
        }
    }

    private func openTitle(_ route: AppRoute) -> String {
        switch route {
        case .taskDetail: String(localized: "Open task")
        case .habitDetail: String(localized: "Open habit")
        case .focusHistory, .focusSession: String(localized: "Open focus")
        case .nutrition: String(localized: "Open nutrition")
        case .planDay: String(localized: "Open day")
        case .dayClose: String(localized: "Close the day")
        default: String(localized: "Open")
        }
    }
}

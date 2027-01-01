import LifeBoardDomain
import SwiftUI
import UIKit

/// The header above the Day and Week lenses: which day or week, one fact about
/// it, and undo for the last planning mutation.
///
/// On Day this is the one place the day is named and changed. The fact is
/// either the room left, which opens working hours, or how far over the day is,
/// which opens Make it fit. Inbox and Backlog have no header: the lens picker
/// above already says their name.
struct PlanOrientationBar: View {
    let store: PlanStore
    let lens: PlanLens
    /// How far over today is, when that is brought up. Home's row says the same.
    var overrun: TimeInterval?
    var onEditWorkingHours: () -> Void = {}
    /// Present only where a day that is over can be made to fit.
    var onMakeItFit: (() -> Void)?
    var presentation: PresentationToggle?
    @State private var showsDatePicker = false

    /// Timeline and Agenda are two views of one day. Plan's root draws its own
    /// header and shows no navigation bar, so a toolbar item would be invisible;
    /// the switch lives here, next to the day it changes.
    struct PresentationToggle {
        let showsAgenda: Bool
        let isForced: Bool
        let toggle: () -> Void
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    private var isStacked: Bool { typeSize.isAccessibilitySize }

    nonisolated static func isShown(on lens: PlanLens) -> Bool { lens == .day || lens == .week }

    var body: some View {
        Group {
            if isStacked {
                VStack(alignment: .leading, spacing: 8) {
                    title
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44, maximum: 52), spacing: 4)], alignment: .leading, spacing: 4) {
                        backButton
                        forwardButton
                        controls
                    }
                    // Cap symbol sizes within the fixed tap targets, never reading text.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            } else {
                HStack(spacing: 4) {
                    backButton
                    title.frame(maxWidth: .infinity, alignment: .leading)
                    forwardButton
                    controls
                }
                .padding(.vertical, 4)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .frame(minHeight: 56)
        // A containing element, so "plan.header" names the bar without being
        // stamped onto the controls inside it. Applied before the ambient
        // artwork, which draws past the bar: after it, the element's frame grew
        // to cover the lens picker above and swallowed its taps.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan.header")
        .homeAmbientArtwork(.compactTimeline)
        .lifeBoardGlassSurface(cornerRadius: Radius.card, interactive: true)
        .task { await store.followWeekStart() }
        .onReceive(NotificationCenter.default.publisher(for: WorkspacePreferencesStore.didChangeNotification)) { _ in
            Task { await store.followWeekStart() }
        }
    }

    @ViewBuilder
    private var title: some View {
        if lens == .day {
            VStack(alignment: .leading, spacing: isStacked ? 8 : 0) {
                dayTitle
                capacityLine
            }
        } else {
            Text(PlanWeekLayout.rangeTitle(store.weekSnapshot?.days.map(\.day) ?? []) ?? lens.rawValue)
                .lifeboardFont(.headline)
                .monospacedDigit()
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("plan.header.week")
        }
    }

    @ViewBuilder
    private var controls: some View {
        if isShowingNow == false {
            Button {
                Haptic.pick.play()
                Task { await store.select(day: PlanningDay(date: Date())) }
            } label: {
                if isStacked {
                    Image(systemName: "calendar.badge.clock")
                } else {
                    Text("Today")
                }
            }
            .lifeboardFont(.buttonSmall)
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel("Return to today")
        }
        if store.lastMutationReceiptID != nil {
            Button { Task { await store.undoLastMutation() } } label: {
                Image(systemName: "arrow.uturn.backward")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            // Not bare "Undo": a receipt's Undo is often on screen at the
            // same time, and two identical labels are indistinguishable.
            .accessibilityLabel("Undo last planning change")
            .accessibilityIdentifier("plan.header.undo")
        }
        if lens == .day, let presentation {
            Button {
                Haptic.pick.play()
                presentation.toggle()
            } label: {
                Image(systemName: presentation.showsAgenda ? "calendar.day.timeline.left" : "list.bullet")
                    .lifeboardFont(.buttonSmall)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(presentation.isForced)
            .accessibilityLabel(presentation.showsAgenda ? "Show as timeline" : "Show as agenda")
            .accessibilityHint(presentation.isForced ? "Agenda only at this setting" : "")
            .accessibilityIdentifier("plan.day.presentation.toggle")
        }
    }

    private var dayTitle: some View {
        let full = PlanCapacityCopy.dayTitle(store.selectedDay)
        return Button {
            Haptic.pick.play()
            showsDatePicker = true
        } label: {
            Group {
                if isStacked {
                    Text(full).fixedSize(horizontal: false, vertical: true)
                } else {
                    // One line always. When undo and Today take the room, the
                    // weekday goes before the date does.
                    ViewThatFits(in: .horizontal) {
                        Text(full).lineLimit(1)
                        Text(PlanCapacityCopy.shortDayTitle(store.selectedDay)).lineLimit(1)
                        Text(PlanCapacityCopy.dateOnly(store.selectedDay)).lineLimit(1)
                    }
                }
            }
            .lifeboardFont(.headline)
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            .multilineTextAlignment(.leading)
            .frame(minHeight: 44, alignment: isStacked ? .center : .bottom)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(full)
        .accessibilityHint("Choose a day")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: Task { await store.moveSelection(by: 1) }
            case .decrement: Task { await store.moveSelection(by: -1) }
            @unknown default: break
            }
        }
        .popover(isPresented: $showsDatePicker) {
            DatePicker(
                "Day",
                selection: Binding(
                    get: { store.selectedDay.startDate() ?? Date() },
                    set: { date in
                        showsDatePicker = false
                        Task { await store.select(day: PlanningDay(date: date)) }
                    }
                ),
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .labelsHidden()
            .padding(16)
            .presentationCompactAdaptation(.popover)
        }
        .accessibilityIdentifier("plan.header.day")
    }

    private var capacityLine: some View {
        let capacity = store.selectedDaySize
        let makeItFit = overrun != nil ? onMakeItFit : nil
        let isOver = makeItFit != nil || (capacity?.overloadDuration ?? 0) > 0
        let over = makeItFit == nil ? nil : overrun
        let full = over.map(PlanCapacityCopy.overLabel) ?? capacity.map(PlanCapacityCopy.openLabel) ?? String(localized: "Loading…")
        let short = over.map(PlanCapacityCopy.shortOverLabel) ?? capacity.map(PlanCapacityCopy.shortOpenLabel) ?? full
        return Button {
            Haptic.pick.play()
            if let makeItFit { makeItFit() } else { onEditWorkingHours() }
        } label: {
            // Over capacity carries its signal in an apricot glyph beside
            // primary ink: apricot text on grey clay did not reach body-text
            // contrast, so "1h 30m over" was the hardest line to read.
            HStack(spacing: 4) {
                if isOver {
                    FolioUrgency(overrun: Int(ceil((over ?? capacity?.overloadDuration ?? 0) / 60)), showsLabel: false)
                }
                capacityText(full: full, short: short, offersFit: makeItFit != nil)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(
                        isOver
                            ? Color(SemanticColorTokens.inkPrimary)
                            : Color(SemanticColorTokens.inkSecondary)
                    )
                    .multilineTextAlignment(.leading)
            }
            .lifeboardFont(.caption1)
            .animation(MotionProfile.localState.animation(reduceMotion: reduceMotion), value: capacity?.remainingKnownCapacity)
            .animation(MotionProfile.localState.animation(reduceMotion: reduceMotion), value: isOver)
            // A full target when it is the day's action. The calm fact stays a
            // line; working hours are also in the "…" menu.
            .frame(minHeight: makeItFit != nil || isStacked ? 44 : 24, alignment: isStacked ? .center : .top)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(makeItFit == nil ? full : String(localized: "\(full), Make it fit"))
        .accessibilityHint(makeItFit == nil ? "Opens working hours" : "Opens a preview first")
        .accessibilityIdentifier(makeItFit == nil ? "plan.capacity.edit" : "plan.header.makeItFit")
    }

    /// Full words when they fit, "1h 30m over" when the controls have taken the
    /// room, then two lines. Never cut short: the number is the point.
    private func capacityText(full: String, short: String, offersFit: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            if isStacked == false {
                capacityRow(full, offersFit: offersFit)
                capacityRow(short, offersFit: offersFit)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(isStacked ? full : short).fixedSize(horizontal: false, vertical: true)
                if offersFit { Text("Make it fit").fontWeight(.semibold) }
            }
        }
    }

    private func capacityRow(_ fact: String, offersFit: Bool) -> some View {
        HStack(spacing: 4) {
            Text(fact)
            if offersFit {
                Text(verbatim: "·")
                Text("Make it fit").fontWeight(.semibold)
            }
        }
        .lineLimit(1)
    }

    /// Whether the day or week on screen holds today.
    private var isShowingNow: Bool {
        let today = PlanningDay(date: Date())
        guard lens == .week, let week = store.weekSnapshot else { return store.selectedDay.isSameDay(as: today) }
        return week.days.contains { $0.day.isSameDay(as: today) }
    }

    private var backButton: some View {
        stepButton(-1, symbol: "chevron.left", label: lens == .week ? "Previous week" : "Previous day")
    }

    private var forwardButton: some View {
        stepButton(1, symbol: "chevron.right", label: lens == .week ? "Next week" : "Next day")
    }

    private func stepButton(_ delta: Int, symbol: String, label: LocalizedStringKey) -> some View {
        Button {
            Haptic.pick.play()
            Task { await store.moveSelection(by: lens == .week ? delta * 7 : delta) }
        } label: {
            Image(systemName: symbol)
                .lifeboardFont(.buttonSmall)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(label))
    }
}

/// Plan-wide actions that have no other home at the root, whose navigation
/// bar is hidden: an open-ended focus session, a project from a template, and
/// on Day, Eva and working hours, which the header has no room for.
/// They sat in a toolbar nobody could see; they now sit beside the lens picker.
struct PlanActionsMenu: View {
    @Environment(\.briefingRouter) private var router
    let onStartFocus: () -> Void
    let onNewProjectFromTemplate: () -> Void
    let onOpenProjects: () -> Void
    var onAskEva: (() -> Void)?
    var onEditWorkingHours: (() -> Void)?
    /// Only while the timeline is on screen.
    var showsZoom = false

    var body: some View {
        Menu {
            Button {
                onStartFocus()
            } label: {
                Label("Start focus", systemImage: "timer")
            }
            .accessibilityIdentifier("plan.focus.startUnscoped")
            Button {
                onNewProjectFromTemplate()
            } label: {
                Label("Project from template", systemImage: "folder.badge.plus")
            }
            .accessibilityIdentifier("plan.projectTemplates.open")
            Button("Projects", systemImage: "folder", action: onOpenProjects)
                .accessibilityIdentifier("plan.projects.open")
            if let onAskEva {
                Button("Ask Eva", systemImage: "sparkles") {
                    Haptic.pick.play()
                    onAskEva()
                }
                .accessibilityIdentifier("plan.header.askEva")
            }
            if let onEditWorkingHours {
                Button("Working hours", systemImage: "clock", action: onEditWorkingHours)
                    .accessibilityIdentifier("plan.workingHours.open")
            }
            if let router {
                Button("Choose calendars", systemImage: "calendar.badge.plus") {
                    router.push(.settingsDetail(.calendar), in: .plan)
                }
                .accessibilityIdentifier("plan.calendar.choose")
            }
            if showsZoom { PlanCanvasZoomButtons() }
        } label: {
            Image(systemName: "ellipsis.circle")
                .lifeboardFont(.headline)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .nightSkyAwareForeground(Color(SemanticColorTokens.inkPrimary))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More plan actions")
        .accessibilityIdentifier("plan.more")
    }
}

/// The words Plan uses for a day's room. "Known room" was our vocabulary, not
/// the person's; "open" and "over" are what they would say.
enum PlanCapacityCopy {
    static func openLabel(_ capacity: CapacityBudget) -> String {
        label(capacity, duration: duration)
    }

    static func overLabel(_ seconds: TimeInterval) -> String { String(localized: "\(duration(seconds)) over") }

    static func shortOverLabel(_ seconds: TimeInterval) -> String {
        let text = Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
        return String(localized: "\(text) over")
    }

    /// "1h 30m over", for the header when its controls leave little room.
    static func shortOpenLabel(_ capacity: CapacityBudget) -> String {
        label(capacity) { Duration.seconds($0).formatted(.units(allowed: [.hours, .minutes], width: .narrow)) }
    }

    private static func label(_ capacity: CapacityBudget, duration: (TimeInterval) -> String) -> String {
        if capacity.workingDuration <= 0 { return String(localized: "No working hours set") }
        if capacity.overloadDuration > 0 { return String(localized: "\(duration(capacity.overloadDuration)) over") }
        // An explicit zero is a real answer, not missing data.
        return String(localized: "\(duration(capacity.remainingKnownCapacity)) open")
    }

    /// VoiceOver for the canvas's overload band. The band used to reuse
    /// `openLabel` and read "Over capacity: 1h 20m over past the end…".
    static func overloadAccessibilityLabel(_ capacity: CapacityBudget) -> String {
        let spoken = Duration.seconds(capacity.overloadDuration).formatted(.units(allowed: [.hours, .minutes], width: .wide))
        return String(localized: "\(spoken) past your working hours")
    }

    static func dayTitle(_ day: PlanningDay, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let date = day.startDate(calendar: calendar) else { return "Selected day" }
        let label = date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        if calendar.isDate(date, inSameDayAs: now) { return "Today · \(label)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "Tomorrow · \(label)"
        }
        return label
    }

    /// "Today · Dec 29", for the header when its controls leave little room.
    static func shortDayTitle(_ day: PlanningDay, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let date = day.startDate(calendar: calendar) else { return dayTitle(day, now: now, calendar: calendar) }
        let label = dateOnly(day, calendar: calendar)
        if calendar.isDate(date, inSameDayAs: now) { return "Today · \(label)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "Tomorrow · \(label)"
        }
        return label
    }

    static func dateOnly(_ day: PlanningDay, calendar: Calendar = .current) -> String {
        day.startDate(calendar: calendar)?.formatted(.dateTime.day().month(.abbreviated)) ?? "Selected day"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        LifeBoardDuration.text(seconds: max(0, seconds))
    }
}

/// What the slot between the header and the canvas holds, in the same priority
/// the old decision slot used. Resolved as a value so the order is tested
/// rather than implied by a chain of `if`s in a view body.
enum PlanDecisionLineKind: Equatable {
    case activeFocus
    case focusReflection
    case stagedScenario
    case repair(count: Int)
    case overCapacity
    case rescue(count: Int)
    case calendarPrompt
    case none

    static func resolve(
        hasActiveFocus: Bool,
        hasPendingReflection: Bool,
        hasStagedScenario: Bool,
        repairCount: Int,
        isOverCapacityToday: Bool,
        calendarNotRequested: Bool,
        rescueCount: Int = 0
    ) -> PlanDecisionLineKind {
        if hasActiveFocus { return .activeFocus }
        if hasPendingReflection { return .focusReflection }
        if hasStagedScenario { return .stagedScenario }
        if repairCount > 0 { return .repair(count: repairCount) }
        if isOverCapacityToday { return .overCapacity }
        // Work from earlier days comes before asking for calendar access: the
        // person's own unfinished work is the more useful first move. It keys
        // off that work existing, not off an empty plan — a day with one timed
        // task is not "open", but its earlier work still needs a decision.
        if rescueCount > 0 { return .rescue(count: rescueCount) }
        if calendarNotRequested { return .calendarPrompt }
        return .none
    }
}

extension PlanDecisionLineKind {
    /// Work whose time passed. The service also proposes a repair for an
    /// overloaded day; counting that one made a full day read "1 task needs a
    /// new time" and offered moves for a task it could not name. The header
    /// says how far over the day is and opens Make it fit.
    static func needsNewTime(_ proposals: [PlanRepairProposal]) -> [PlanRepairProposal] {
        proposals.filter { $0.trigger == .missedPlannedWork }
    }

    /// "Write spec needs a new time", or the first name and how many more.
    static func repairTitle(_ proposals: [PlanRepairProposal], in snapshot: PlanDaySnapshot) -> String {
        var names: [String] = []
        var seen: Set<UUID> = []
        for proposal in proposals where seen.insert(proposal.taskID ?? proposal.id).inserted {
            if let name = PlanRepairSubject.resolve(proposal, in: snapshot)?.title { names.append(name) }
        }
        guard let first = names.first else {
            return seen.count == 1
                ? String(localized: "1 task to move")
                : String(localized: "\(seen.count) tasks to move")
        }
        return names.count == 1
            ? String(localized: "\(first) needs a new time")
            : String(localized: "\(first), \(names.count - 1) more to move")
    }
}

/// One slim clay line that either acts or opens into the full card beneath it.
///
/// A decision stays one tap away without pushing the canvas below the fold;
/// a staged plan change is the exception and is always shown open, because it
/// is waiting on an answer.
struct PlanDecisionLine<Expanded: View>: View {
    let title: String
    let systemImage: String
    let actionTitle: String
    var isAlwaysExpanded = false
    var actionIdentifier: String?
    var action: (() -> Void)?
    @ViewBuilder let expanded: () -> Expanded
    @State private var isExpanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isAlwaysExpanded == false {
                Button(action: tap) {
                    HStack(spacing: 12) {
                        Image(systemName: systemImage)
                            .foregroundStyle(Color(SemanticColorTokens.foundationApricotInk))
                            .accessibilityHidden(true)
                        Text(title)
                            .lifeboardFont(.support)
                            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                            .lineLimit(2)
                            // "4 things…" rolls to "3 things…" as work is decided.
                            .contentTransition(.numericText())
                            .animation(MotionProfile.localState.animation(reduceMotion: reduceMotion), value: title)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(isExpanded ? "Hide" : actionTitle)
                            .lifeboardFont(.buttonSmall)
                            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                        Image(systemName: action == nil ? "chevron.down" : "chevron.right")
                            .lifeboardFont(.caption2)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .lifeBoardClaySurface(.resting, cornerRadius: Radius.card)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier(actionIdentifier ?? "plan.day.decisionLine.action")
            }
            if isAlwaysExpanded || isExpanded {
                expanded()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan.day.decisionLine")
    }

    private func tap() {
        Haptic.pick.play()
        if let action {
            action()
        } else {
            withAnimation(MotionProfile.cardReflow.animation(reduceMotion: reduceMotion)) {
                isExpanded.toggle()
            }
        }
    }
}

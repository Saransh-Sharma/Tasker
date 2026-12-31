import SwiftUI

// MARK: - Ribbon

struct WeeklyWorkspaceRibbon: View {
    let store: PlanStore
    let meetingOverrides: [String: WeeklyMeetingIntent]
    let pendingPlacements: [UUID: PlanningDay]
    let pulsedDay: PlanningDay?
    let refractStrength: Double
    @Binding var showsSoftDays: Bool
    let onSelect: (PlanningDay) -> Void
    let onPlace: (Set<UUID>, PlanningDay) -> Void
    let onDropHover: (PlanningDay, Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            // Availability branch removed: the deployment target is 26.0.
            GlassEffectContainer(spacing: 8) {
                ribbonContent
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Days of the week")
        .accessibilityIdentifier("plan.week.workspace.ribbon")
    }

    private var visibleDays: [PlanningDay] {
        WeeklyWorkspaceSectionCopy.visibleDays(store: store, showsSoftDays: showsSoftDays)
    }

    private var softDays: [PlanningDay] {
        WeeklyWorkspaceSectionCopy.softDays(store: store)
    }

    private var ribbonContent: some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                ForEach(visibleDays, id: \.self) { day in
                    WeeklyWorkspaceRibbonChip(
                        store: store,
                        day: day,
                        meetingOverrides: meetingOverrides,
                        pendingPlacements: pendingPlacements,
                        pulsedDay: pulsedDay,
                        onSelect: onSelect,
                        onPlace: onPlace,
                        onDropHover: onDropHover
                    )
                }
            }
            if softDays.isEmpty == false {
                Button {
                    withAnimation(reduceMotion ? nil : LifeBoardAnimation.roleLocalState) {
                        showsSoftDays.toggle()
                    }
                } label: {
                    Label(
                        showsSoftDays ? String(localized: "Show fewer days") : String(localized: "Later days (\(softDays.count))"),
                        systemImage: showsSoftDays ? "chevron.up" : "chevron.down"
                    )
                    .font(.caption2.weight(.medium))
                    .frame(minHeight: 28)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                .accessibilityIdentifier("plan.week.workspace.softDaysToggle")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(SemanticColorTokens.foundationSurfaceSolid).opacity(reduceTransparency ? 1 : 0.08))
                .lifeboardLiquidGlassRefract(
                    center: ribbonSelectionCenter,
                    radius: 0.24,
                    strength: refractStrength
                )
        }
        .lifeBoardSystemGlass(
            .regular,
            in: RoundedRectangle(cornerRadius: 20, style: .continuous),
            interactive: false
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var ribbonSelectionCenter: UnitPoint {
        let days = visibleDays
        guard let index = days.firstIndex(of: store.selectedDay), days.isEmpty == false else {
            return .center
        }
        return UnitPoint(x: (CGFloat(index) + 0.5) / CGFloat(days.count), y: 0.42)
    }
}

struct WeeklyWorkspaceRibbonChip: View {
    let store: PlanStore
    let day: PlanningDay
    let meetingOverrides: [String: WeeklyMeetingIntent]
    let pendingPlacements: [UUID: PlanningDay]
    let pulsedDay: PlanningDay?
    let onSelect: (PlanningDay) -> Void
    let onPlace: (Set<UUID>, PlanningDay) -> Void
    let onDropHover: (PlanningDay, Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var metrics: WeeklyWorkspaceDayMetrics {
        WeeklyWorkspaceSectionCopy.metrics(
            store: store,
            overrides: meetingOverrides,
            pendingPlacements: pendingPlacements,
            for: day
        )
    }

    var body: some View {
        let metrics = self.metrics
        let isSelected = day == store.selectedDay
        let canReceive = WeeklyPlanningHorizon.canReceivePlacement(day, today: store.todayPlanningDay())
        return Button {
            onSelect(day)
        } label: {
            VStack(spacing: 3) {
                Text(WeeklyWorkspaceSectionCopy.weekdayInitial(store: store, day))
                    .font(.caption2.weight(.semibold))
                Text("\(day.day)")
                    .lifeboardFont(isSelected ? .bodyStrong : .body)
                WeeklyWorkspaceLoadBar(metrics: metrics)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 44)
            .background {
                RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                    .fill(
                        isSelected
                            ? Color(SemanticColorTokens.foundationSurfaceSelected)
                            : Color.clear
                    )
            }
            .overlay {
                if metrics.isToday {
                    RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                        .stroke(Color(SemanticColorTokens.foundationApricotInk), lineWidth: 1.5)
                }
            }
            .foregroundStyle(
                canReceive
                    ? Color(SemanticColorTokens.inkPrimary)
                    : Color(SemanticColorTokens.inkTertiary)
            )
            .contentShape(RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
        }
        .buttonStyle(.plain)
        .scaleEffect(pulsedDay == day && reduceMotion == false ? 1.08 : 1)
        .lifeBoardMotion(.deckSettle, value: pulsedDay)
        .dropDestination(for: String.self) { items, _ in
            guard canReceive else { return false }
            let ids = items.compactMap(UUID.init(uuidString:))
            guard ids.isEmpty == false else { return false }
            onPlace(Set(ids), day)
            return true
        } isTargeted: { targeted in
            onDropHover(day, targeted && canReceive)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WeeklyWorkspaceSectionCopy.dayAccessibilityLabel(store: store, day, metrics: metrics))
        .accessibilityHint(canReceive ? "" : "Day has passed")
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
        .accessibilityIdentifier("plan.week.workspace.day.\(day.year)-\(day.month)-\(day.day)")
    }
}

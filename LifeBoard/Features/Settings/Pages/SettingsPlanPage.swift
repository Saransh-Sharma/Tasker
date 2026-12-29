import SwiftUI

/// Areas, the week, and the hours a day runs between.
struct SettingsPlanPage: View {
    @ObservedObject var viewModel: SettingsViewModel
    let onNavigate: (SettingsDetailRoute) -> Void
    @Environment(\.lifeboardTokens) private var tokens
    @State private var timelineAnchorDraft = TimelineAnchorDraft(preferences: WorkspacePreferences())

    private let weekStartOptions: [(value: Weekday, label: String)] = Weekday.allCases.map {
        ($0, $0.displayTitle)
    }

    private var spacing: SemanticSpacingTokens { tokens.spacing }

    var body: some View {
        SettingsPageStack {
            SettingsCard {
                SettingsNavigationRow(
                    descriptor: SettingsDestinationDescriptor(
                        iconName: "square.grid.2x2.fill",
                        title: "Life management",
                        subtitle: "Areas, projects and habits",
                        accessibilityIdentifier: "settings.workspace.lifeManagement.row"
                    ),
                    action: { onNavigate(.lifeManagement) }
                )
            }
            .enhancedStaggeredAppearance(index: 0)

            SettingsCard {
                VStack(alignment: .leading, spacing: SettingsMetrics.cardInnerPadding) {
                    SettingsInfoRow(
                        iconName: "calendar",
                        title: "Week starts on",
                        subtitle: "",
                        accessibilityIdentifier: "settings.workspace.weekStart.row"
                    )

                    // The row above names the choice; the chips are it.
                    SettingsChipSelector(
                        title: "",
                        options: weekStartOptions,
                        selectedValue: viewModel.workspacePreferences.weekStartsOn,
                        onSelect: viewModel.updateWeekStartsOn,
                        accessibilityIdentifier: "settings.workspace.weekStart.selector"
                    )
                }
            }
            .settingsRowTarget("settings.workspace.weekStart.row")
            .enhancedStaggeredAppearance(index: 1)

            SettingsCard {
                SettingsToggleRow(
                    iconName: "calendar.badge.clock",
                    title: String(localized: "Show events in timeline"),
                    subtitle: String(localized: "On Home and in the week view."),
                    isOn: Binding(
                        get: { viewModel.showCalendarEventsInTimeline },
                        set: { viewModel.setShowCalendarEventsInTimeline($0) }
                    ),
                    tone: .neutral,
                    accessibilityIdentifier: "settings.timeline.showCalendarEvents.toggle"
                )
            }
            .settingsRowTarget("settings.timeline.showCalendarEvents.toggle")
            .enhancedStaggeredAppearance(index: 2)

            SettingsFieldCard(
                title: String(localized: "Day start and end"),
                subtitle: "",
                footer: String(localized: "Wind down can fall after midnight."),
                accessibilityIdentifier: "settings.timeline.anchors.card"
            ) {
                VStack(spacing: spacing.s12) {
                    HStack(spacing: spacing.s12) {
                        Text(String(localized: "Rise and shine"))
                            .font(.lifeboard(.caption1))
                            .foregroundStyle(Color.lifeboard(.textSecondary))

                        Spacer()

                        DatePicker(
                            "",
                            selection: Binding(
                                get: { timelineAnchorDraft.time(for: .wake) },
                                set: { timelineAnchorDraft.setTime($0, for: .wake) }
                            ),
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                        .datePickerStyle(.compact)
                        .tint(Color.lifeboard(.accentPrimary))
                        .accessibilityIdentifier("settings.timeline.riseAndShine.picker")
                        .accessibilityValue(timelineRiseAndShineDraftSummary)
                    }

                    HStack(spacing: spacing.s12) {
                        Text(String(localized: "Wind down"))
                            .font(.lifeboard(.caption1))
                            .foregroundStyle(Color.lifeboard(.textSecondary))

                        Spacer()

                        DatePicker(
                            "",
                            selection: Binding(
                                get: { timelineAnchorDraft.time(for: .windDown) },
                                set: { timelineAnchorDraft.setTime($0, for: .windDown) }
                            ),
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                        .datePickerStyle(.compact)
                        .tint(Color.lifeboard(.accentPrimary))
                        .accessibilityIdentifier("settings.timeline.windDown.picker")
                        .accessibilityValue(timelineWindDownDraftSummary)
                    }
                }
            }
            .settingsRowTarget("settings.timeline.anchors.card")
            .enhancedStaggeredAppearance(index: 3)
        }
        .onAppear {
            timelineAnchorDraft = TimelineAnchorDraft(preferences: viewModel.workspacePreferences)
        }
        .onDisappear {
            viewModel.commitTimelineAnchorDraft(timelineAnchorDraft)
        }
    }

    private var timelineRiseAndShineDraftSummary: String {
        formattedTimelineSummary(for: .wake)
    }

    private var timelineWindDownDraftSummary: String {
        formattedTimelineSummary(for: .windDown)
    }

    private func formattedTimelineSummary(for selection: TimelineAnchorSelection) -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none

        let time = formatter.string(from: timelineAnchorDraft.time(for: selection))
        guard selection == .windDown, timelineAnchorDraft.windDownOccursNextDay else {
            return time
        }
        return "\(time) next day"
    }
}

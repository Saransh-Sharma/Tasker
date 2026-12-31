import SwiftUI

/// Which reminders arrive, when, and the hours that hold them back.
struct SettingsNotificationsPage: View {
    private enum Expansion: Hashable {
        case dueSoon
        case morning
        case nightly
        case quietHours
    }

    @ObservedObject var viewModel: SettingsViewModel
    @Environment(\.lifeboardTokens) private var tokens
    @State private var expandedNotificationRow: Expansion?

    private let dueSoonLeadOptions: [(value: Int, label: String)] = [
        (15, String(localized: "15 min")),
        (30, String(localized: "30 min")),
        (45, String(localized: "45 min")),
        (60, String(localized: "1 hr")),
        (90, String(localized: "90 min")),
        (120, String(localized: "2 hr")),
    ]

    private var spacing: SemanticSpacingTokens { tokens.spacing }

    var body: some View {
        SettingsPageStack {
            // iOS has recorded a refusal: nothing below can reach the
            // person until it is turned on in Settings, so say so first.
            if viewModel.isPermissionDenied {
                PermissionRecoveryCard(
                    kind: .notifications,
                    detail: "Notifications are off. Turn them on in Settings."
                )
                .enhancedStaggeredAppearance(index: 0)
            }

            // Never asked: the switches below can’t deliver anything yet.
            if viewModel.isPermissionNotDetermined {
                NotificationPermissionBanner(
                    status: viewModel.permissionStatus,
                    onAction: viewModel.requestNotificationPermission
                )
            }

            SettingsCard {
                SettingsToggleRow(
                    iconName: "bell.badge.fill",
                    title: "Task reminders",
                    subtitle: nil,
                    isOn: Binding(
                        get: { viewModel.preferences.taskRemindersEnabled },
                        set: { viewModel.togglePreference(\.taskRemindersEnabled, value: $0) }
                    ),
                    accessibilityIdentifier: "settings.notifications.taskReminders.row"
                )
            }
            .settingsRowTarget("settings.notifications.taskReminders.row")
            .enhancedStaggeredAppearance(index: 0)

            SettingsCard {
                SettingsToggleSummaryRow(
                    descriptor: SettingsDestinationDescriptor(
                        iconName: "clock.badge.exclamationmark",
                        title: "Due soon reminders",
                        subtitle: "",
                        rowType: .toggleSummary,
                        summaryText: viewModel.dueSoonLeadTimeSummary,
                        accessibilityIdentifier: "settings.notifications.dueSoon.row"
                    ),
                    isOn: Binding(
                        get: { viewModel.preferences.dueSoonEnabled },
                        set: {
                            viewModel.togglePreference(\.dueSoonEnabled, value: $0)
                            if $0 == false, expandedNotificationRow == .dueSoon {
                                expandedNotificationRow = nil
                            }
                        }
                    ),
                    isExpanded: notificationExpansionBinding(for: .dueSoon)
                ) {
                    if viewModel.preferences.dueSoonEnabled {
                        SettingsChipSelector(
                            title: "Lead time",
                            options: dueSoonLeadOptions,
                            selectedValue: viewModel.preferences.dueSoonLeadMinutes,
                            onSelect: { viewModel.updateDueSoonLeadMinutes($0) },
                            accessibilityIdentifier: "settings.notifications.dueSoon.leadTime"
                        )
                    }
                }
            }
            .settingsRowTarget("settings.notifications.dueSoon.row")
            .enhancedStaggeredAppearance(index: 1)

            SettingsCard {
                SettingsToggleRow(
                    iconName: "exclamationmark.triangle.fill",
                    title: "Tasks from earlier",
                    subtitle: nil,
                    isOn: Binding(
                        get: { viewModel.preferences.overdueNudgesEnabled },
                        set: { viewModel.togglePreference(\.overdueNudgesEnabled, value: $0) }
                    ),
                    tone: .warning,
                    accessibilityIdentifier: "settings.notifications.overdue.row"
                )
            }
            .settingsRowTarget("settings.notifications.overdue.row")
            .enhancedStaggeredAppearance(index: 2)

            SettingsCard {
                SettingsToggleSummaryRow(
                    descriptor: SettingsDestinationDescriptor(
                        iconName: "sunrise.fill",
                        title: "Morning agenda",
                        subtitle: "",
                        rowType: .toggleSummary,
                        summaryText: viewModel.morningAgendaSummary,
                        tone: .warning,
                        accessibilityIdentifier: "settings.notifications.morningAgenda.row"
                    ),
                    isOn: Binding(
                        get: { viewModel.preferences.morningAgendaEnabled },
                        set: { viewModel.togglePreference(\.morningAgendaEnabled, value: $0) }
                    ),
                    isExpanded: notificationExpansionBinding(for: .morning)
                ) {
                    summaryTimePicker(
                        label: "Time",
                        selection: Binding(
                            get: { viewModel.morningTime },
                            set: { viewModel.morningTime = $0 }
                        )
                    )
                }
            }
            .settingsRowTarget("settings.notifications.morningAgenda.row")
            .enhancedStaggeredAppearance(index: 3)

            SettingsCard {
                SettingsToggleSummaryRow(
                    descriptor: SettingsDestinationDescriptor(
                        iconName: "moon.stars.fill",
                        title: "Close the day",
                        subtitle: "",
                        rowType: .toggleSummary,
                        summaryText: viewModel.nightlyRetrospectiveSummary,
                        tone: .accent,
                        accessibilityIdentifier: "settings.notifications.nightly.row"
                    ),
                    isOn: Binding(
                        get: { viewModel.preferences.nightlyRetrospectiveEnabled },
                        set: { viewModel.togglePreference(\.nightlyRetrospectiveEnabled, value: $0) }
                    ),
                    isExpanded: notificationExpansionBinding(for: .nightly)
                ) {
                    summaryTimePicker(
                        label: "Time",
                        selection: Binding(
                            get: { viewModel.nightlyTime },
                            set: { viewModel.nightlyTime = $0 }
                        )
                    )
                }
            }
            .settingsRowTarget("settings.notifications.nightly.row")
            .enhancedStaggeredAppearance(index: 4)

            SettingsCard {
                VStack(alignment: .leading, spacing: spacing.s8) {
                    SettingsToggleSummaryRow(
                        descriptor: SettingsDestinationDescriptor(
                            iconName: "moon.zzz.fill",
                            title: "Quiet hours",
                            subtitle: "",
                            rowType: .toggleSummary,
                            summaryText: viewModel.quietHoursSummary,
                            tone: .neutral,
                            accessibilityIdentifier: "settings.notifications.quietHours.row"
                        ),
                        isOn: Binding(
                            get: { viewModel.preferences.quietHoursEnabled },
                            set: { viewModel.togglePreference(\.quietHoursEnabled, value: $0) }
                        ),
                        isExpanded: notificationExpansionBinding(for: .quietHours)
                    ) {
                        quietHoursControls
                    }
                    // Said before the row is opened: it changes what turning
                    // quiet hours on means.
                    Text(SettingsFacts.quietHoursFooter(
                        holdsTaskAlerts: viewModel.preferences.quietHoursAppliesToTaskAlerts,
                        holdsDailySummaries: viewModel.preferences.quietHoursAppliesToDailySummaries
                    ))
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings.notifications.quietHours.footer")
                }
            }
            .settingsRowTarget("settings.notifications.quietHours.row")
            .enhancedStaggeredAppearance(index: 5)
        }
    }

    private func summaryTimePicker(label: String, selection: Binding<Date>) -> some View {
        HStack(spacing: spacing.s12) {
            Text(label)
                .font(.lifeboard(.caption1))
                .foregroundStyle(Color.lifeboard(.textSecondary))

            Spacer()

            DatePicker("", selection: selection, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.compact)
                .tint(Color.lifeboard(.accentPrimary))
        }
    }

    private var quietHoursControls: some View {
        VStack(alignment: .leading, spacing: spacing.s16) {
            HStack(spacing: spacing.s12) {
                VStack(alignment: .leading, spacing: spacing.s4) {
                    Text("Start")
                        .font(.lifeboard(.caption2))
                        .foregroundStyle(Color.lifeboard(.textTertiary))

                    DatePicker(
                        "",
                        selection: Binding(
                            get: { viewModel.quietHoursStartTime },
                            set: { viewModel.quietHoursStartTime = $0 }
                        ),
                        displayedComponents: .hourAndMinute
                    )
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .tint(Color.lifeboard(.accentPrimary))
                }

                Spacer()

                VStack(alignment: .trailing, spacing: spacing.s4) {
                    Text("End")
                        .font(.lifeboard(.caption2))
                        .foregroundStyle(Color.lifeboard(.textTertiary))

                    DatePicker(
                        "",
                        selection: Binding(
                            get: { viewModel.quietHoursEndTime },
                            set: { viewModel.quietHoursEndTime = $0 }
                        ),
                        displayedComponents: .hourAndMinute
                    )
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .tint(Color.lifeboard(.accentPrimary))
                }
            }

            VStack(alignment: .leading, spacing: spacing.s8) {
                Text("Applies to")
                    .font(.lifeboard(.caption2))
                    .foregroundStyle(Color.lifeboard(.textTertiary))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: spacing.s8) {
                        Chip(
                            title: "Task alerts",
                            isSelected: viewModel.preferences.quietHoursAppliesToTaskAlerts,
                            selectedStyle: .tinted,
                            action: {
                                viewModel.togglePreference(
                                    \.quietHoursAppliesToTaskAlerts,
                                    value: !viewModel.preferences.quietHoursAppliesToTaskAlerts
                                )
                            }
                        )

                        Chip(
                            title: "Daily summaries",
                            isSelected: viewModel.preferences.quietHoursAppliesToDailySummaries,
                            selectedStyle: .tinted,
                            action: {
                                viewModel.togglePreference(
                                    \.quietHoursAppliesToDailySummaries,
                                    value: !viewModel.preferences.quietHoursAppliesToDailySummaries
                                )
                            }
                        )
                    }
                    .padding(.horizontal, 1)
                }
            }
        }
    }

    private func notificationExpansionBinding(for row: Expansion) -> Binding<Bool> {
        Binding(
            get: { expandedNotificationRow == row },
            set: { isExpanded in
                expandedNotificationRow = isExpanded ? row : nil
            }
        )
    }
}

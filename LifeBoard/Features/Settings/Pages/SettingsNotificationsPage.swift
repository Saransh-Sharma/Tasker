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
    @Environment(\.markedSettingsRow) private var markedRow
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
            NotificationPermissionBanner(
                access: viewModel.notificationAccess,
                enabledCount: viewModel.enabledNotificationCount,
                onAction: viewModel.requestNotificationPermission
            )
            .settingsRowTarget("settings.notifications.access")

            // Let people choose which alerts to allow before the system asks.
            // These are saved choices, even if system delivery stays off.
            Group {
                taskAlerts
                dailySummaries
                quietHours
            }
            .disabled(viewModel.notificationAccess.isBusy || viewModel.notificationAccess == .unavailable)
        }
        .onChange(of: markedRow, initial: true) { _, id in
            switch id {
            case "settings.notifications.dueSoon.row": expandedNotificationRow = .dueSoon
            case "settings.notifications.morningAgenda.row": expandedNotificationRow = .morning
            case "settings.notifications.nightly.row": expandedNotificationRow = .nightly
            case "settings.notifications.quietHours.row": expandedNotificationRow = .quietHours
            default: break
            }
        }
    }

    private func preference(_ path: WritableKeyPath<NotificationPreferences, Bool>) -> Binding<Bool> {
        Binding(
            get: { viewModel.preferences[keyPath: path] },
            set: { viewModel.togglePreference(path, value: $0) }
        )
    }

    private var taskAlerts: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: spacing.s8) {
                SettingsToggleRow(
                    iconName: "bell.badge.fill",
                    title: String(localized: "Task reminders"),
                    subtitle: String(localized: "At the time you set on each task"),
                    isOn: preference(\.taskRemindersEnabled),
                    accessibilityIdentifier: "settings.notifications.taskReminders.row"
                )
                .settingsRowTarget("settings.notifications.taskReminders.row")
                Divider()
                SettingsToggleSummaryRow(
                    descriptor: SettingsDestinationDescriptor(
                        iconName: "clock.badge.exclamationmark",
                        title: String(localized: "Due soon reminders"),
                        subtitle: "",
                        rowType: .toggleSummary,
                        summaryText: viewModel.preferences.dueSoonEnabled
                            ? String(localized: "\(viewModel.dueSoonLeadTimeSummary) before due")
                            : String(localized: "Off"),
                        accessibilityIdentifier: "settings.notifications.dueSoon.row"
                    ),
                    isOn: preference(\.dueSoonEnabled),
                    isExpanded: notificationExpansionBinding(for: .dueSoon)
                ) {
                    SettingsChipSelector(
                        title: String(localized: "Lead time"),
                        options: dueSoonLeadOptions,
                        selectedValue: viewModel.preferences.dueSoonLeadMinutes,
                        onSelect: { viewModel.updateDueSoonLeadMinutes($0) },
                        accessibilityIdentifier: "settings.notifications.dueSoon.leadTime"
                    )
                }
                .settingsRowTarget("settings.notifications.dueSoon.row")
                Divider()
                SettingsToggleRow(
                    iconName: "clock.arrow.circlepath",
                    title: String(localized: "Tasks from earlier"),
                    subtitle: String(localized: "One reminder for tasks past their due day"),
                    isOn: preference(\.overdueNudgesEnabled),
                    tone: .neutral,
                    accessibilityIdentifier: "settings.notifications.overdue.row"
                )
                .settingsRowTarget("settings.notifications.overdue.row")
            }
        }
    }

    private var dailySummaries: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: spacing.s8) {
                dailyRow(
                    title: String(localized: "Morning agenda"),
                    icon: "sunrise.fill",
                    row: .morning,
                    path: \.morningAgendaEnabled,
                    time: $viewModel.morningTime,
                    summary: viewModel.morningAgendaSummary,
                    id: "settings.notifications.morningAgenda.row"
                )
                Divider()
                dailyRow(
                    title: String(localized: "Close the day"),
                    icon: "moon.stars.fill",
                    row: .nightly,
                    path: \.nightlyRetrospectiveEnabled,
                    time: $viewModel.nightlyTime,
                    summary: viewModel.nightlyRetrospectiveSummary,
                    id: "settings.notifications.nightly.row"
                )
            }
        }
    }

    private func dailyRow(
        title: String, icon: String, row: Expansion,
        path: WritableKeyPath<NotificationPreferences, Bool>,
        time: Binding<Date>, summary: String, id: String
    ) -> some View {
        SettingsToggleSummaryRow(
            descriptor: SettingsDestinationDescriptor(
                iconName: icon,
                title: title,
                subtitle: "",
                rowType: .toggleSummary,
                summaryText: viewModel.preferences[keyPath: path] ? summary : String(localized: "Off"),
                tone: row == .morning ? .warning : .accent,
                accessibilityIdentifier: id
            ),
            isOn: preference(path),
            isExpanded: notificationExpansionBinding(for: row)
        ) {
            DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                .datePickerStyle(.compact)
                .tint(Color.lifeboard(.accentPrimary))
                .accessibilityLabel(Text("\(title) time"))
                .accessibilityIdentifier("\(id).time")
        }
        .settingsRowTarget(id)
    }

    private var quietHours: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: spacing.s8) {
                SettingsToggleSummaryRow(
                    descriptor: SettingsDestinationDescriptor(
                        iconName: "moon.zzz.fill",
                        title: String(localized: "Quiet hours"),
                        subtitle: "",
                        rowType: .toggleSummary,
                        summaryText: viewModel.quietHoursSummary,
                        tone: .neutral,
                        accessibilityIdentifier: "settings.notifications.quietHours.row"
                    ),
                    isOn: preference(\.quietHoursEnabled),
                    isExpanded: notificationExpansionBinding(for: .quietHours)
                ) {
                    QuietHoursEditor(viewModel: viewModel) { expandedNotificationRow = nil }
                }
                Text(quietHoursNote)
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings.notifications.quietHours.footer")
            }
        }
        .settingsRowTarget("settings.notifications.quietHours.row")
    }

    private var quietHoursNote: String {
        let exceptions = SettingsFacts.quietHoursFooter(
            holdsTaskAlerts: viewModel.preferences.quietHoursAppliesToTaskAlerts,
            holdsDailySummaries: viewModel.preferences.quietHoursAppliesToDailySummaries
        )
        if !viewModel.notificationAccess.allowsDelivery,
           viewModel.preferences.quietHoursAppliesToTaskAlerts || viewModel.preferences.quietHoursAppliesToDailySummaries {
            return String(localized: "When notifications are allowed, habit, tracker, fasting, focus and medicine reminders still arrive.")
        }
        return exceptions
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


/// Wheel changes edit local wall times. The system time zone may change while
/// the schedule is open, so the editor uses a fixed calendar for its two dials.
private struct QuietHoursEditor: View {
    @ObservedObject var viewModel: SettingsViewModel
    let close: () -> Void
    @State private var draft: QuietHoursDraft
    @State private var confirmsZone = false

    init(viewModel: SettingsViewModel, close: @escaping () -> Void) {
        self.viewModel = viewModel
        self.close = close
        _draft = State(initialValue: QuietHoursDraft(viewModel.preferences))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DatePicker("Start", selection: $draft.start, displayedComponents: .hourAndMinute)
                .accessibilityIdentifier("settings.quietHours.start")
            DatePicker("End", selection: $draft.end, displayedComponents: .hourAndMinute)
                .accessibilityIdentifier("settings.quietHours.end")
            if draft.sameMinute {
                Text("Choose different start and end times.").font(.footnote)
            } else if draft.crossesMidnight {
                Text("Ends the next day").font(.footnote).foregroundStyle(.secondary)
            }
            Text("Hold until quiet hours end")
                .font(.lifeboard(.bodyEmphasis))
                .accessibilityAddTraits(.isHeader)
            Toggle("Task alerts", isOn: $draft.holdsTasks)
                .accessibilityIdentifier("settings.quietHours.taskAlerts")
            Toggle("Daily summaries", isOn: $draft.holdsSummaries)
                .accessibilityIdentifier("settings.quietHours.summaries")
            if needsSelection {
                Text("Choose what to hold or turn off quiet hours.")
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Cancel", action: close)
                    .accessibilityIdentifier("settings.quietHours.cancel")
                Spacer()
                Button("Save") {
                    if draft.initialZone != TimeZone.current.identifier {
                        confirmsZone = true
                    } else {
                        commit()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(draft.sameMinute || needsSelection)
                .accessibilityIdentifier("settings.quietHours.save")
            }
        }
        .environment(\.timeZone, QuietHoursDraft.clock)
        .confirmationDialog("Time zone changed", isPresented: $confirmsZone, titleVisibility: .visible) {
            Button("Use these times in \(TimeZone.current.identifier)") { commit() }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("The start and end times will follow your local clock.")
        }
    }

    private var needsSelection: Bool {
        viewModel.preferences.quietHoursEnabled && !draft.holdsTasks && !draft.holdsSummaries
    }

    private func commit() {
        guard !draft.sameMinute, !needsSelection else { return }
        viewModel.applyQuietHours(draft)
        close()
    }
}

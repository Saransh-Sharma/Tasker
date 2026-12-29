import SwiftUI

/// Calendar access, which calendars show, and which events count.
struct SettingsCalendarPage: View {
    @ObservedObject var viewModel: SettingsViewModel
    @State private var showsCalendarChooser = false

    var body: some View {
        SettingsPageStack {
            SettingsCard(active: viewModel.calendarAuthorizationStatus.isAuthorizedForRead) {
                SettingsNavigationRow(
                    descriptor: SettingsDestinationDescriptor(
                        iconName: viewModel.calendarAuthorizationStatus.isAuthorizedForRead ? "calendar.badge.checkmark" : "calendar.badge.exclamationmark",
                        title: String(localized: "Calendar access"),
                        subtitle: viewModel.calendarAccessSubtitle,
                        trailingStatus: viewModel.calendarAccessStatusLabel,
                        tone: viewModel.calendarAccessTone,
                        accessibilityIdentifier: "settings.calendar.access.row"
                    ),
                    action: viewModel.requestCalendarPermission
                )
            }
            .settingsRowTarget("settings.calendar.access.row")
            .enhancedStaggeredAppearance(index: 0)

            SettingsCard {
                SettingsNavigationRow(
                    descriptor: SettingsDestinationDescriptor(
                        iconName: "slider.horizontal.3",
                        title: String(localized: "Calendars"),
                        subtitle: viewModel.calendarAuthorizationStatus.isAuthorizedForRead
                            ? ""
                            : String(localized: "Turn on calendar access first."),
                        trailingStatus: viewModel.calendarStatusSummary,
                        tone: viewModel.calendarAuthorizationStatus.isAuthorizedForRead ? .accent : .warning,
                        accessibilityIdentifier: "settings.calendar.selection.row"
                    ),
                    action: openCalendarChooser
                )
            }
            .settingsRowTarget("settings.calendar.selection.row")
            .enhancedStaggeredAppearance(index: 1)

            SettingsCard {
                VStack(spacing: SettingsMetrics.cardInnerPadding) {
                    SettingsToggleRow(
                        iconName: "person.crop.circle.badge.xmark",
                        title: String(localized: "Show declined events"),
                        subtitle: nil,
                        isOn: Binding(
                            get: { viewModel.includeDeclinedCalendarEvents },
                            set: { viewModel.setIncludeDeclinedCalendarEvents($0) }
                        ),
                        tone: .neutral,
                        accessibilityIdentifier: "settings.calendar.includeDeclined.toggle"
                    )
                    .settingsRowTarget("settings.calendar.includeDeclined.toggle")

                    Divider()

                    SettingsToggleRow(
                        iconName: "calendar.badge.exclamationmark",
                        title: String(localized: "Show canceled events"),
                        subtitle: nil,
                        isOn: Binding(
                            get: { viewModel.includeCanceledCalendarEvents },
                            set: { viewModel.setIncludeCanceledCalendarEvents($0) }
                        ),
                        tone: .neutral,
                        accessibilityIdentifier: "settings.calendar.includeCanceled.toggle"
                    )
                    .settingsRowTarget("settings.calendar.includeCanceled.toggle")

                    Divider()

                    SettingsToggleRow(
                        iconName: "sun.max",
                        title: String(localized: "All-day events in lists"),
                        subtitle: nil,
                        isOn: Binding(
                            get: { viewModel.includeAllDayInAgenda },
                            set: { viewModel.setIncludeAllDayInAgenda($0) }
                        ),
                        tone: .neutral,
                        accessibilityIdentifier: "settings.calendar.includeAllDayAgenda.toggle"
                    )
                    .settingsRowTarget("settings.calendar.includeAllDayAgenda.toggle")

                    Divider()

                    SettingsToggleRow(
                        iconName: "chart.bar.xaxis",
                        title: String(localized: "All-day events as busy"),
                        subtitle: nil,
                        isOn: Binding(
                            get: { viewModel.includeAllDayInBusyStrip },
                            set: { viewModel.setIncludeAllDayInBusyStrip($0) }
                        ),
                        tone: .neutral,
                        accessibilityIdentifier: "settings.calendar.includeAllDayBusy.toggle"
                    )
                    .settingsRowTarget("settings.calendar.includeAllDayBusy.toggle")
                }
            }
            .enhancedStaggeredAppearance(index: 2)
        }
        .sheet(isPresented: $showsCalendarChooser) {
            EventKitCalendarChooserContainerView(
                service: viewModel.calendarService,
                initialSelectedCalendarIDs: viewModel.selectedCalendarIDs,
                onCommit: viewModel.updateSelectedCalendarIDs
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private func openCalendarChooser() {
        guard viewModel.calendarAuthorizationStatus.isAuthorizedForRead else {
            viewModel.requestCalendarPermission()
            return
        }
        showsCalendarChooser = true
    }
}

import Foundation

/// The one fact beside each of the nine rows, and beside rows in search.
///
/// Pure functions of values the stores already hold, so what a row claims can
/// be tested without a screen.
enum SettingsFacts {
    static func notifications(status: NotificationAuthorizationStatus, enabledCount: Int) -> String {
        switch status {
        case .authorized, .provisional, .ephemeral:
            return String(localized: "\(enabledCount) on")
        case .notDetermined, .denied:
            // Nothing can arrive, however many switches are on.
            return String(localized: "Off")
        }
    }

    static func health(
        lastSync: Date?,
        isRefreshing: Bool,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        if isRefreshing { return String(localized: "Syncing…") }
        guard let lastSync else { return String(localized: "Not connected") }
        let moment = calendar.isDate(lastSync, inSameDayAs: now)
            ? lastSync.formatted(date: .omitted, time: .shortened)
            : lastSync.formatted(.dateTime.month(.abbreviated).day())
        return String(localized: "Synced \(moment)")
    }

    /// - Parameter device: "iPhone", from `DeviceNoun`.
    static func eva(runsOffline: Bool, isConnected: Bool, answersLeft: Int?, device: String) -> String {
        if runsOffline { return String(localized: "This \(device)") }
        guard isConnected else { return String(localized: "Off") }
        guard let answersLeft else { return String(localized: "Cloud") }
        return String(localized: "Cloud · \(answersLeft) left")
    }

    static func planAndAreas(weekStartsOn weekday: String) -> String {
        String(localized: "Week starts \(weekday)")
    }

    static func privacy(journalIsLocked: Bool) -> String {
        journalIsLocked ? String(localized: "Journal locked") : String(localized: "Journal unlocked")
    }

    static func advanced(rowCount: Int, recovery: RecoveryStatus.Health) -> String {
        switch recovery {
        case .healthy, .working: return "\(rowCount)"
        case .attention, .unavailable: return String(localized: "Check Recovery")
        }
    }

    /// Which reminders quiet hours do not hold. Only the task and summary
    /// scheduler reads them.
    static func quietHoursFooter(holdsTaskAlerts: Bool, holdsDailySummaries: Bool) -> String {
        holdsTaskAlerts || holdsDailySummaries
            ? String(localized: "Habit, tracker, fasting, focus and medicine reminders still arrive.")
            : String(localized: "Quiet hours don’t apply to any notifications yet.")
    }

    static func memory(count: Int) -> String {
        count == 0 ? String(localized: "No memories") : String(localized: "\(count) saved")
    }

    static func onOff(_ isOn: Bool) -> String {
        isOn ? String(localized: "On") : String(localized: "Off")
    }
}

extension SettingsFacts {
    /// Facts for single rows, by row id, so search finds a row by its value
    /// ("8:00", "off") as well as by its name.
    @MainActor
    static func rows(for viewModel: SettingsViewModel, journalIsLocked: Bool, sharesUsageData: Bool) -> [String: String] {
        let preferences = viewModel.preferences
        func value(_ isOn: Bool, _ fact: String) -> String {
            isOn ? fact : onOff(false)
        }
        return [
            "settings.notifications.taskReminders.row": onOff(preferences.taskRemindersEnabled),
            "settings.notifications.dueSoon.row": value(preferences.dueSoonEnabled, viewModel.dueSoonLeadTimeSummary),
            "settings.notifications.overdue.row": onOff(preferences.overdueNudgesEnabled),
            "settings.notifications.morningAgenda.row": value(preferences.morningAgendaEnabled, viewModel.morningAgendaSummary),
            "settings.notifications.nightly.row": value(preferences.nightlyRetrospectiveEnabled, viewModel.nightlyRetrospectiveSummary),
            "settings.notifications.quietHours.row": viewModel.quietHoursSummary,
            "settings.calendar.access.row": viewModel.calendarAccessStatusLabel,
            "settings.calendar.selection.row": viewModel.calendarStatusSummary,
            "settings.calendar.includeDeclined.toggle": onOff(viewModel.includeDeclinedCalendarEvents),
            "settings.calendar.includeCanceled.toggle": onOff(viewModel.includeCanceledCalendarEvents),
            "settings.calendar.includeAllDayAgenda.toggle": onOff(viewModel.includeAllDayInAgenda),
            "settings.calendar.includeAllDayBusy.toggle": onOff(viewModel.includeAllDayInBusyStrip),
            "settings.workspace.weekStart.row": viewModel.weekStartsOnSummary,
            "settings.timeline.showCalendarEvents.toggle": onOff(viewModel.showCalendarEventsInTimeline),
            "settings.timeline.anchors.card":
                "\(viewModel.timelineRiseAndShineSummary) – \(viewModel.timelineWindDownSummary)",
            "settings.appearance.decorativeButtonEffects.toggle": onOff(viewModel.decorativeButtonEffectsEnabled),
            "settings.eva.memory": memory(count: EvaMemoryDefaultsStoreV3.load().statements.count),
            "settings.chiefOfStaff.persona.disclosure": viewModel.selectedMascotPersona.displayName,
            "settings.advanced.models": viewModel.modelsSummary,
            "settings.privacy.journal": privacy(journalIsLocked: journalIsLocked),
            "settings.privacy.productTelemetry.toggle": onOff(sharesUsageData),
            "settings.appVersionRow": "v\(viewModel.appVersion)"
        ]
    }
}

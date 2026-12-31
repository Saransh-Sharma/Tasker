import Foundation

/// The one fact beside each of the nine rows, and beside rows in search.
///
/// Pure functions of values the stores already hold, so what a row claims can
/// be tested without a screen.
enum SettingsFacts {
    static func notifications(status: NotificationAuthorizationStatus, enabledCount: Int) -> String {
        switch status {
        case .authorized:
            return enabledCount == 0 ? String(localized: "Off") : String(localized: "\(enabledCount) on")
        case .provisional:
            return enabledCount == 0 ? String(localized: "Off") : String(localized: "Quiet delivery")
        case .ephemeral:
            return enabledCount == 0 ? String(localized: "Off") : String(localized: "Temporary")
        case .notDetermined, .denied:
            // Nothing can arrive, however many switches are on.
            return String(localized: "Off")
        }
    }

    enum SummaryDelay: Equatable { case none, sameDay, nextDay }

    /// Mirror the scheduler's half-open interval. The end minute is deliverable.
    static func summaryDelay(hour: Int, minute: Int, in preferences: NotificationPreferences) -> SummaryDelay {
        guard preferences.quietHoursEnabled, preferences.quietHoursAppliesToDailySummaries else { return .none }
        let start = preferences.quietHoursStartHour * 60 + preferences.quietHoursStartMinute
        let end = preferences.quietHoursEndHour * 60 + preferences.quietHoursEndMinute
        let time = hour * 60 + minute
        if start > end {
            if time >= start { return .nextDay }
            return time < end ? .sameDay : .none
        }
        return time >= start && time < end ? .sameDay : .none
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
        func notificationValue(_ isOn: Bool, _ fact: String) -> String {
            guard isOn else { return onOff(false) }
            return viewModel.notificationAccess.allowsDelivery ? fact : String(localized: "Paused")
        }
        return [
            "settings.notifications.access": viewModel.notificationStatusLabel,
            "settings.notifications.taskReminders.row": notificationValue(preferences.taskRemindersEnabled, onOff(true)),
            "settings.notifications.dueSoon.row": notificationValue(preferences.dueSoonEnabled, viewModel.dueSoonLeadTimeSummary),
            "settings.notifications.overdue.row": notificationValue(preferences.overdueNudgesEnabled, onOff(true)),
            "settings.notifications.morningAgenda.row": notificationValue(preferences.morningAgendaEnabled, viewModel.morningAgendaSummary),
            "settings.notifications.nightly.row": notificationValue(preferences.nightlyRetrospectiveEnabled, viewModel.nightlyRetrospectiveSummary),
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

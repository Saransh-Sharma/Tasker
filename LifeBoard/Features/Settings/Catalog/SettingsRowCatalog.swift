import Foundation

/// One control in Settings: its words, the page it sits on and, when it opens
/// a page of its own, that page.
struct SettingsRowEntry: Identifiable, Equatable, Sendable {
    /// The row's accessibility identifier.
    let id: String
    let title: String
    /// One of the nine rows on the first level.
    let page: SettingsDetailRoute
    /// Where the row leads, for a row that opens a page.
    var opens: SettingsDetailRoute?
    /// Other words people use for it.
    var words: [String] = []

    /// What a search result opens.
    var destination: SettingsDetailRoute { opens ?? page }
}

/// Every row in Settings, once.
///
/// Search reads it, the Advanced count comes from it, and
/// `SettingsRowInventoryTests` holds the pages to it: a row that disappears
/// from the app or from this list fails there.
enum SettingsRowCatalog {
    static let all: [SettingsRowEntry] = [
        eva, notifications, calendar, health, planAndAreas, lookAndFeel, privacy, help, advanced
    ].flatMap { $0 }

    static func rows(on page: SettingsDetailRoute) -> [SettingsRowEntry] {
        all.filter { $0.page == page }
    }

    /// The nine first-level rows, so "notif" finds the page as well as the
    /// controls on it.
    static let pages: [SettingsRowEntry] = SettingsDetailRoute.categories.map {
        SettingsRowEntry(id: "settings.category.\($0.rawValue)", title: $0.title, page: $0)
    }

    /// Rows whose title, fact, page or other words hold every word typed.
    /// Title matches come first; ties keep the order of Settings.
    static func search(_ query: String, facts: [String: String]) -> [SettingsRowEntry] {
        let words = folded(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.isEmpty == false else { return [] }

        let ranked = (pages + all).enumerated().compactMap { index, row -> (rank: Int, index: Int, row: SettingsRowEntry)? in
            let title = folded(row.title)
            let rest = folded(([facts[row.id] ?? "", row.page.title] + row.words).joined(separator: " "))
            guard words.allSatisfy({ title.contains($0) || rest.contains($0) }) else { return nil }
            let isInTitle = words.allSatisfy { title.contains($0) }
            let rank: Int = title.hasPrefix(words[0]) ? 0 : (isInTitle ? 1 : 2)
            return (rank, index, row)
        }
        return ranked
            .sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }
            .map(\.row)
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }
}

private extension SettingsRowCatalog {
    static let eva: [SettingsRowEntry] = [
        .init(id: "settings.eva.runsOn", title: String(localized: "Where Eva runs"), page: .eva,
              words: [String(localized: "cloud offline device OpenAI")]),
        .init(id: "settings.eva.cloud", title: String(localized: "Cloud"), page: .eva, opens: .evaCloud,
              words: [String(localized: "account sign in Apple answers voice")]),
        .init(id: "settings.aiAssistant.chats.row", title: String(localized: "Chat behavior"), page: .eva, opens: .chats,
              words: [String(localized: "haptics tone style")]),
        .init(id: "settings.eva.memory", title: String(localized: "Personal memory"), page: .eva, opens: .evaMemory,
              words: [String(localized: "goals routines preferences")]),
        .init(id: "settings.chiefOfStaff.card", title: String(localized: "Your assistant"), page: .eva),
        .init(id: "settings.chiefOfStaff.persona.disclosure", title: String(localized: "Change companion"), page: .eva,
              words: [String(localized: "persona mascot")])
    ]

    static let notifications: [SettingsRowEntry] = [
        .init(id: "settings.notifications.access", title: String(localized: "Notification access"), page: .reminders,
              words: [String(localized: "permission allow blocked off system settings")]),
        .init(id: "settings.notifications.taskReminders.row", title: String(localized: "Task reminders"), page: .reminders,
              words: [String(localized: "alerts")]),
        .init(id: "settings.notifications.dueSoon.row", title: String(localized: "Due soon reminders"), page: .reminders,
              words: [String(localized: "lead time alerts")]),
        .init(id: "settings.notifications.overdue.row", title: String(localized: "Tasks from earlier"), page: .reminders,
              words: [String(localized: "overdue late digest")]),
        .init(id: "settings.notifications.morningAgenda.row", title: String(localized: "Morning agenda"), page: .reminders),
        .init(id: "settings.notifications.nightly.row", title: String(localized: "Close the day"), page: .reminders,
              words: [String(localized: "evening night")]),
        .init(id: "settings.notifications.quietHours.row", title: String(localized: "Quiet hours"), page: .reminders,
              words: [String(localized: "silent do not disturb sleep")])
    ]

    static let calendar: [SettingsRowEntry] = [
        .init(id: "settings.calendar.access.row", title: String(localized: "Calendar access"), page: .calendar,
              words: [String(localized: "permission")]),
        .init(id: "settings.calendar.selection.row", title: String(localized: "Calendars"), page: .calendar),
        .init(id: "settings.calendar.includeDeclined.toggle", title: String(localized: "Show declined events"), page: .calendar),
        .init(id: "settings.calendar.includeCanceled.toggle", title: String(localized: "Show canceled events"), page: .calendar),
        .init(id: "settings.calendar.includeAllDayAgenda.toggle", title: String(localized: "All-day events in lists"), page: .calendar),
        .init(id: "settings.calendar.includeAllDayBusy.toggle", title: String(localized: "All-day events as busy"), page: .calendar)
    ]

    static let health: [SettingsRowEntry] = [
        .init(id: "settings.health.writeBack", title: String(localized: "Save to Apple Health"), page: .health,
              words: HealthDomain.allCases.filter(\.supportsWriteBack).map(\.title)),
        .init(id: "settings.health.sync", title: String(localized: "Sync now"), page: .health),
        .init(id: "settings.health.recovery", title: String(localized: "Health access"), page: .health,
              words: [String(localized: "permission")])
    ]

    static let planAndAreas: [SettingsRowEntry] = [
        .init(id: "settings.workspace.lifeManagement.row", title: String(localized: "Life management"),
              page: .planAndOrganize, opens: .lifeManagement, words: [String(localized: "areas projects habits archive")]),
        .init(id: "settings.workspace.weekStart.row", title: String(localized: "Week starts on"), page: .planAndOrganize),
        .init(id: "settings.timeline.showCalendarEvents.toggle", title: String(localized: "Show events in timeline"),
              page: .planAndOrganize, words: [String(localized: "calendar")]),
        .init(id: "settings.timeline.anchors.card", title: String(localized: "Day start and end"), page: .planAndOrganize,
              words: [String(localized: "rise and shine wind down wake sleep")])
    ]

    #if targetEnvironment(macCatalyst)
    static let menuBar: [SettingsRowEntry] = [
        .init(id: "settings.appearance.menuBar.toggle", title: String(localized: "Show LifeBoard in the menu bar"),
              page: .lookAndFeel, words: [String(localized: "Mac menubar status item quick capture")])
    ]
    #else
    static let menuBar: [SettingsRowEntry] = []
    #endif

    static let lookAndFeel: [SettingsRowEntry] = menuBar + [
        .init(id: "settings.appearance.atmosphere.preview", title: String(localized: "Atmosphere"), page: .lookAndFeel,
              words: [String(localized: "background daypart morning night theme")]),
        .init(id: "settings.appearance.fullMotion.toggle", title: String(localized: "App motion"), page: .lookAndFeel,
              words: [String(localized: "animation reduce")]),
        .init(id: "settings.lookAndFeel.comfort", title: String(localized: "Motion"), page: .lookAndFeel,
              words: [String(localized: "subtle balanced playful")]),
        .init(id: "settings.lookAndFeel.rendering", title: String(localized: "Visual detail"), page: .lookAndFeel,
              words: [String(localized: "still depth battery")]),
        .init(id: "settings.appearance.decorativeButtonEffects.toggle", title: String(localized: "Button shimmer"), page: .lookAndFeel)
    ]

    static let privacy: [SettingsRowEntry] = [
        .init(id: "settings.privacy.journal", title: String(localized: "Journal privacy"), page: .privacyAndData,
              words: [String(localized: "lock Face ID passcode app switcher backup export")]),
        .init(id: "settings.privacy.evaSharing", title: String(localized: "What Eva can use"), page: .privacyAndData,
              opens: .evaCloud, words: [String(localized: "consent sharing delete cloud account")]),
        .init(id: "settings.privacy.evaChats", title: String(localized: "Chat history"), page: .privacyAndData,
              opens: .evaChatData, words: [String(localized: "delete all chats")]),
        .init(id: "settings.privacy.health", title: String(localized: "Health sharing"), page: .privacyAndData, opens: .health),
        .init(id: "settings.privacy.productTelemetry.toggle", title: String(localized: "Share usage data"), page: .privacyAndData,
              words: [String(localized: "analytics telemetry")]),
        .init(id: "settings.privacy.exportEverything", title: String(localized: "Export everything"), page: .privacyAndData,
              words: [String(localized: "download copy archive JSON zip")]),
        .init(id: "settings.privacyPolicy.row", title: String(localized: "Privacy policy"), page: .privacyAndData)
    ]

    static let help: [SettingsRowEntry] = [
        .init(id: "settings.support.row", title: String(localized: "Contact support"), page: .help),
        .init(id: "settings.onboarding.restartButton", title: String(localized: "Replay setup"), page: .help,
              words: [String(localized: "onboarding")]),
        .init(id: "settings.terms.row", title: String(localized: "Terms of use"), page: .help),
        .init(id: "settings.acknowledgements.row", title: String(localized: "Acknowledgements"), page: .help, opens: .notices,
              words: [String(localized: "licenses open source")]),
        .init(id: "settings.appVersionRow", title: String(localized: "App version"), page: .help)
    ]

    static let advanced: [SettingsRowEntry] = {
        var rows: [SettingsRowEntry] = [
            .init(id: "settings.advanced.models", title: String(localized: "Models"), page: .advanced, opens: .models,
                  words: [String(localized: "download offline")]),
            .init(id: "settings.advanced.instructions", title: String(localized: "Instructions"), page: .advanced,
                  opens: .instructions, words: [String(localized: "prompt")]),
            .init(id: "settings.aiAssistant.row", title: String(localized: "All Eva settings"), page: .advanced, opens: .llm),
            .init(id: "settings.advanced.connections", title: String(localized: "Connections"), page: .advanced,
                  opens: .setupCenter, words: [String(localized: "calendar health Eva setup")])
        ]
        if V2FeatureFlags.lifeBoardTrustClosureV1Enabled {
            rows.append(.init(
                id: "settings.recoveryCenterRow", title: String(localized: "Recovery"), page: .advanced, opens: .recovery,
                words: [String(localized: "diagnostics rebuild search index sync")]
            ))
        }
        #if DEBUG
        rows.append(.init(
            id: "settings.calendarDiagnostics.copyButton",
            title: String(localized: "Copy calendar diagnostics"),
            page: .advanced
        ))
        #endif
        return rows
    }()
}

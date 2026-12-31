import Foundation
import XCTest
import LifeBoardDomain
@testable import LifeBoard

/// M32: Settings became nine rows. Nothing it used to offer may be lost.
@MainActor
final class SettingsRowInventoryTests: XCTestCase {
    /// Every control Settings had before the change, by accessibility id, and
    /// the page it must be on now. Taking a line out of here is a decision to
    /// remove a setting, not a tidy-up.
    private let homes: [String: SettingsDetailRoute] = [
        "settings.workspace.lifeManagement.row": .planAndOrganize,
        "settings.workspace.weekStart.row": .planAndOrganize,
        "settings.timeline.showCalendarEvents.toggle": .planAndOrganize,
        "settings.timeline.anchors.card": .planAndOrganize,
        "settings.calendar.access.row": .calendar,
        "settings.calendar.selection.row": .calendar,
        "settings.calendar.includeDeclined.toggle": .calendar,
        "settings.calendar.includeCanceled.toggle": .calendar,
        "settings.calendar.includeAllDayAgenda.toggle": .calendar,
        "settings.calendar.includeAllDayBusy.toggle": .calendar,
        "settings.health.writeBack": .health,
        "settings.health.sync": .health,
        "settings.health.recovery": .health,
        "settings.chiefOfStaff.card": .eva,
        "settings.chiefOfStaff.persona.disclosure": .eva,
        "settings.aiAssistant.chats.row": .eva,
        "settings.aiAssistant.row": .advanced,
        "settings.notifications.access": .reminders,
        "settings.notifications.taskReminders.row": .reminders,
        "settings.notifications.dueSoon.row": .reminders,
        "settings.notifications.overdue.row": .reminders,
        "settings.notifications.morningAgenda.row": .reminders,
        "settings.notifications.nightly.row": .reminders,
        "settings.notifications.quietHours.row": .reminders,
        "settings.appearance.atmosphere.preview": .lookAndFeel,
        "settings.appearance.fullMotion.toggle": .lookAndFeel,
        "settings.lookAndFeel.comfort": .lookAndFeel,
        "settings.lookAndFeel.rendering": .lookAndFeel,
        "settings.appearance.decorativeButtonEffects.toggle": .lookAndFeel,
        "settings.recoveryCenterRow": .advanced,
        "settings.privacy.productTelemetry.toggle": .privacyAndData,
        "settings.privacyPolicy.row": .privacyAndData,
        // M37: added, so they may not be lost either.
        "settings.privacy.exportEverything": .privacyAndData,
        // Erasure is excluded until verified on two devices. DeleteEverythingTests pins its absence.
        "settings.support.row": .help,
        "settings.terms.row": .help,
        "settings.acknowledgements.row": .help,
        "settings.onboarding.restartButton": .help,
        "settings.appVersionRow": .help
    ]

    func testEveryRowHasAHome() throws {
        let catalog = Dictionary(grouping: SettingsRowCatalog.all, by: \.id)
        for (id, page) in homes {
            XCTAssertEqual(catalog[id]?.map(\.page), [page], "\(id) has no single home")
        }
        for row in SettingsRowCatalog.all {
            XCTAssertTrue(row.page.isCategory, "\(row.id) sits on a page no row opens")
        }

        // The list alone proves nothing: each row must also be drawn.
        let drawn = try settingsSource(excluding: "SettingsRowCatalog.swift")
        for row in SettingsRowCatalog.all {
            XCTAssertTrue(drawn.contains("\"\(row.id)\""), "\(row.id) is listed but no page draws it")
        }
    }

    /// Rows that lived inside Eva's screens keep a way in.
    func testPagesBehindTheOldRowsAreStillOpened() {
        let opened = Set(SettingsRowCatalog.all.compactMap(\.opens))
        let expected: Set<SettingsDetailRoute> = [
            .setupCenter, .lifeManagement, .llm, .chats, .models, .recovery, .notices,
            .evaCloud, .evaMemory, .evaChatData, .instructions
        ]
        XCTAssertTrue(opened.isSuperset(of: expected), "\(expected.subtracting(opened))")
    }

    func testNineRowsInOrder() {
        XCTAssertEqual(SettingsDetailRoute.categories.map(\.title), [
            "Eva", "Notifications", "Calendar", "Health", "Plan & areas",
            "Look & feel", "Privacy & data", "Help", "Advanced"
        ])
    }

    /// Navigation saved by an earlier version still opens something.
    func testEarlierRoutesStillDecode() throws {
        for raw in ["setupCenter", "calendarAndHealth", "dataAndHelp", "planAndOrganize", "recovery"] {
            let decoded = try JSONDecoder().decode([SettingsDetailRoute].self, from: Data("[\"\(raw)\"]".utf8))
            XCTAssertEqual(decoded.first?.rawValue, raw)
        }
    }

    func testWhereEvaRunsIsFirstOnItsPage() {
        XCTAssertEqual(SettingsRowCatalog.rows(on: .eva).first?.id, "settings.eva.runsOn")
    }

    // MARK: Search

    func testSearchFindsARowByItsTitle() {
        XCTAssertEqual(
            SettingsRowCatalog.search("quiet", facts: [:]).map(\.id),
            ["settings.notifications.quietHours.row"]
        )
        XCTAssertEqual(SettingsRowCatalog.search("CALENDAR", facts: [:]).first?.id, "settings.category.calendar")
        XCTAssertTrue(SettingsRowCatalog.search("  ", facts: [:]).isEmpty)
        XCTAssertTrue(SettingsRowCatalog.search("zzzz", facts: [:]).isEmpty)
    }

    func testSearchFindsARowByItsFact() {
        let facts = ["settings.workspace.weekStart.row": "Monday"]
        XCTAssertEqual(
            SettingsRowCatalog.search("monday", facts: facts).map(\.id),
            ["settings.workspace.weekStart.row"]
        )
    }

    func testPermissionSearchAndNotificationDeliveryStates() {
        let permission = SettingsRowCatalog.search("notification permission", facts: [:]).first
        XCTAssertEqual(permission?.id, "settings.notifications.access")
        XCTAssertEqual(permission?.destination, .reminders)
        for state in [NotificationAccessState.checking, .requesting, .unavailable] {
            XCTAssertNil(state.action)
            XCTAssertFalse(state.allowsDelivery)
        }
        let before = NotificationAccessState.result(.notDetermined, afterRequest: false)
        let failed = NotificationAccessState.result(.notDetermined, afterRequest: true)
        XCTAssertEqual(before, .resolved(.notDetermined))
        XCTAssertEqual(failed, .retry)
        XCTAssertEqual(before.action, .ask)
        XCTAssertEqual(failed.action, .ask)
        let denied = NotificationAccessState.result(.denied, afterRequest: true)
        XCTAssertEqual(denied.action, .settings)
        XCTAssertFalse(denied.allowsDelivery)
        for status in [NotificationAuthorizationStatus.authorized, .ephemeral, .provisional] {
            let access = NotificationAccessState.result(status, afterRequest: true)
            XCTAssertTrue(access.allowsDelivery)
            XCTAssertEqual(access.action, .settings)
            XCTAssertEqual(SettingsFacts.notifications(status: status, enabledCount: 0), "Off")
        }
        XCTAssertEqual(SettingsFacts.notifications(status: .provisional, enabledCount: 5), "Quiet delivery")
        XCTAssertEqual(SettingsFacts.notifications(status: .ephemeral, enabledCount: 5), "Temporary")
    }

    func testSummaryDelayShowsActualReleaseDayThroughMidnightAndAtTheBoundary() {
        var schedule = NotificationPreferences(quietHoursEnabled: true, quietHoursAppliesToDailySummaries: true)
        XCTAssertEqual(SettingsFacts.summaryDelay(hour: 22, minute: 0, in: schedule), .nextDay)
        XCTAssertEqual(SettingsFacts.summaryDelay(hour: 6, minute: 59, in: schedule), .sameDay)
        XCTAssertEqual(SettingsFacts.summaryDelay(hour: 7, minute: 0, in: schedule), .none)
        schedule.quietHoursStartHour = 5
        XCTAssertEqual(SettingsFacts.summaryDelay(hour: 6, minute: 0, in: schedule), .sameDay)
        schedule.quietHoursAppliesToDailySummaries = false
        XCTAssertEqual(SettingsFacts.summaryDelay(hour: 6, minute: 0, in: schedule), .none)
    }

    // MARK: Facts

    func testFactsSayWhatIsTrue() throws {
        XCTAssertEqual(SettingsFacts.notifications(status: .authorized, enabledCount: 5), "5 on")
        XCTAssertEqual(SettingsFacts.notifications(status: .denied, enabledCount: 5), "Off")
        XCTAssertEqual(SettingsFacts.notifications(status: .notDetermined, enabledCount: 5), "Off")

        XCTAssertEqual(SettingsFacts.eva(runsOffline: false, isConnected: true, answersLeft: 18, device: "iPhone"), "Cloud · 18 left")
        XCTAssertEqual(SettingsFacts.eva(runsOffline: false, isConnected: false, answersLeft: 18, device: "iPhone"), "Off")
        XCTAssertEqual(SettingsFacts.eva(runsOffline: true, isConnected: true, answersLeft: 18, device: "iPhone"), "This iPhone")

        XCTAssertEqual(SettingsFacts.privacy(journalIsLocked: true), "Journal locked")
        XCTAssertEqual(SettingsFacts.planAndAreas(weekStartsOn: "Monday"), "Week starts Monday")
        XCTAssertEqual(SettingsFacts.advanced(rowCount: 5, recovery: .healthy), "5")
        XCTAssertEqual(SettingsFacts.advanced(rowCount: 5, recovery: .attention), "Check Recovery")

        let calendar = Calendar.current
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 14)))
        let morning = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 9, minute: 12)))
        let before = try XCTUnwrap(calendar.date(byAdding: .day, value: -3, to: morning))
        XCTAssertEqual(
            SettingsFacts.health(lastSync: morning, isRefreshing: false, now: now),
            "Synced \(morning.formatted(date: .omitted, time: .shortened))"
        )
        XCTAssertEqual(
            SettingsFacts.health(lastSync: before, isRefreshing: false, now: now),
            "Synced \(before.formatted(.dateTime.month(.abbreviated).day()))"
        )
        XCTAssertEqual(SettingsFacts.health(lastSync: nil, isRefreshing: false, now: now), "Not connected")
    }

    private func settingsSource(excluding excluded: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("LifeBoard/Features/Settings")
        let walker = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var source = ""
        for case let url as URL in walker
        where url.pathExtension == "swift" && url.lastPathComponent != excluded
            // The facts name every row too, so they are not proof it is drawn.
            && url.lastPathComponent != "SettingsFacts.swift" {
            source += try String(contentsOf: url, encoding: .utf8)
        }
        return source
    }
}

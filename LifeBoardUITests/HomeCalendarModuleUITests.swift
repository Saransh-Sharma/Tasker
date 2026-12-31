import XCTest

/// Calendar access and recovery in the live app.
///
/// The Home schedule face (`schedule.*`), its bottom-bar calendar button, and
/// Home's day handles are gone. Calendar settings live in Settings, and the
/// read-only calendar state shows on Plan's day (`PlanCalendarStateSection`).
@MainActor
final class HomeCalendarModuleUITests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
    }

    func testSettingsCalendarControlsSmokePath() throws {
        let app = launchApp(calendarMode: "active")
        let homePage = HomePage(app: app)
        let settingsPage = homePage.tapSettings()
        XCTAssertTrue(settingsPage.verifyIsDisplayed(timeout: 8))
        XCTAssertTrue(settingsPage.openCategory("calendar"), "Calendar settings live on the Calendar page")

        let accessRow = findInScrollableView(app: app, identifier: "settings.calendar.access.row", elementType: .any)
        let selectionRow = findInScrollableView(app: app, identifier: "settings.calendar.selection.row", elementType: .any)
        let includeDeclined = findInScrollableView(app: app, identifier: "settings.calendar.includeDeclined.toggle", elementType: .switch)
        let includeAllDayAgenda = findInScrollableView(app: app, identifier: "settings.calendar.includeAllDayAgenda.toggle", elementType: .switch)
        let includeAllDayBusy = findInScrollableView(app: app, identifier: "settings.calendar.includeAllDayBusy.toggle", elementType: .switch)

        XCTAssertTrue(accessRow.exists)
        XCTAssertTrue(selectionRow.exists)
        XCTAssertTrue(includeDeclined.exists)
        XCTAssertTrue(includeAllDayAgenda.exists)
        XCTAssertTrue(includeAllDayBusy.exists)

        XCTAssertTrue(accessRow.isHittable || accessRow.isEnabled)
        XCTAssertTrue(selectionRow.isHittable || selectionRow.isEnabled)
        XCTAssertTrue(includeDeclined.isHittable || includeDeclined.isEnabled)
        XCTAssertTrue(includeAllDayAgenda.isHittable || includeAllDayAgenda.isEnabled)
        XCTAssertTrue(includeAllDayBusy.isHittable || includeAllDayBusy.isEnabled)
    }

    func testSettingsCalendarDeniedShowsPrivacyRecoveryCopy() throws {
        let app = launchApp(calendarMode: "denied")
        let homePage = HomePage(app: app)
        let settingsPage = homePage.tapSettings()
        XCTAssertTrue(settingsPage.verifyIsDisplayed(timeout: 8))
        XCTAssertTrue(settingsPage.openCategory("calendar"), "Calendar settings live on the Calendar page")

        let accessRow = findInScrollableView(app: app, identifier: "settings.calendar.access.row", elementType: .any)
        XCTAssertTrue(accessRow.exists)
        // Denial has a per-app recovery path. Never ask people to
        // reset the privacy choices of every other app on the device.
        XCTAssertTrue(accessRow.isHittable)
        let label = accessRow.label
        XCTAssertTrue(label.contains("Calendar access is off. Turn it on in Settings."), label)
        XCTAssertTrue(label.contains("Open Settings"), label)
        XCTAssertFalse(label.localizedCaseInsensitiveContains("reset Location & Privacy"), label)
    }

    func testCalendarPermissionPlanOffersSetupOnce() throws {
        let app = launchApp(calendarMode: "permission", startInPlan: true)
        let prompt = app.descendants(matching: .any)[AccessibilityIdentifiers.Plan.calendarSuggestion].firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Set up"].waitForExistence(timeout: 3))
        let dismiss = app.buttons["Dismiss suggestion"]
        XCTAssertTrue(dismiss.isHittable)
        XCTAssertEqual(dismiss.label, "Dismiss suggestion")
        XCTAssertGreaterThanOrEqual(dismiss.frame.width, 44)
        XCTAssertGreaterThanOrEqual(dismiss.frame.height, 44)
        dismiss.tap()
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        XCTAssertFalse(prompt.exists)
        let hidden = XCTAttachment(screenshot: app.screenshot())
        hidden.name = "calendarDismissed"
        hidden.lifetime = .keepAlways
        add(hidden)
        undo.tap()
        XCTAssertTrue(prompt.waitForExistence(timeout: 3))
        XCTAssertTrue(dismiss.isHittable)
        let restored = XCTAttachment(screenshot: app.screenshot())
        restored.name = "calendarRestored"
        restored.lifetime = .keepAlways
        add(restored)
        dismiss.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        XCTAssertFalse(prompt.exists)
        XCTAssertTrue(HomePage(app: app).openRoot("home"))
        XCTAssertFalse(prompt.waitForExistence(timeout: 2))
    }

    func testCalendarDeniedStaysQuietInPlan() throws {
        let app = launchApp(calendarMode: "denied", startInPlan: true)
        XCTAssertTrue(app.descendants(matching: .any)["plan.header"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertFalse(app.descendants(matching: .any)[AccessibilityIdentifiers.Plan.calendarSuggestion].firstMatch.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Allow"].exists)
    }

    private func launchApp(calendarMode: String, startInPlan: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            XCUIApplication.LaunchArgumentKey.resetAppState.rawValue,
            XCUIApplication.LaunchArgumentKey.uiTesting.rawValue,
            XCUIApplication.LaunchArgumentKey.disableAnimations.rawValue,
            XCUIApplication.LaunchArgumentKey.skipOnboarding.rawValue,
            XCUIApplication.LaunchArgumentKey.disableCloudSync.rawValue,
            XCUIApplication.LaunchArgumentKey.testSeedEstablishedWorkspace.rawValue,
            XCUIApplication.LaunchArgumentKey.testCalendarStub.rawValue,
            "\(XCUIApplication.LaunchArgumentKey.testCalendarMode.rawValue):\(calendarMode)"
        ]
        if startInPlan { app.launchArguments.append("-LIFEBOARD_INITIAL_DESTINATION=plan") }
        app.launch()
        return app
    }

    private func findInScrollableView(app: XCUIApplication, identifier: String, elementType: XCUIElement.ElementType) -> XCUIElement {
        let query = app.descendants(matching: elementType).matching(identifier: identifier)
        let element = query.firstMatch
        if element.exists {
            return element
        }

        for _ in 0..<6 {
            app.swipeUp()
            if element.exists {
                break
            }
        }
        return element
    }
}

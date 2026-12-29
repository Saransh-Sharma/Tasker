//
//  SettingsPage.swift
//  LifeBoardUITests
//
//  Page Object for Settings Screen
//

import XCTest

@MainActor
class SettingsPage {

    // MARK: - Properties

    private let app: XCUIApplication

    // MARK: - Elements

    var navigationBar: XCUIElement {
        return app.navigationBars[AccessibilityIdentifiers.Settings.navigationBar]
    }

    var doneButton: XCUIElement {
        return navigationBar.buttons[AccessibilityIdentifiers.Settings.doneButton]
    }

    var lifeManagementRow: XCUIElement {
        return app.descendants(matching: .any)[AccessibilityIdentifiers.Settings.lifeManagementRow]
    }

    var aiAssistantRow: XCUIElement {
        return app.descendants(matching: .any)[AccessibilityIdentifiers.Settings.aiAssistantRow]
    }

    var searchField: XCUIElement {
        return app.textFields[AccessibilityIdentifiers.Settings.searchField]
    }

    var appVersionRow: XCUIElement {
        return app.descendants(matching: .any)[AccessibilityIdentifiers.Settings.appVersionRow]
    }

    // MARK: - Initialization

    init(app: XCUIApplication) {
        self.app = app
    }

    // MARK: - Actions

    /// Leave Settings. It is pushed onto the root's stack, so it has a back
    /// button rather than a Done button; Done is kept for sheet presentations.
    @discardableResult
    func tapDone() -> HomePage {
        if doneButton.exists {
            doneButton.tap()
        } else if navigationBar.exists {
            navigationBar.buttons.element(boundBy: 0).tap()
        }
        return HomePage(app: app)
    }

    /// Open a Settings category from the hub (`settings.category.<route>`):
    /// the hub lists categories, and rows such as the calendar controls live
    /// inside "Calendar".
    @discardableResult
    func openCategory(_ route: String, timeout: TimeInterval = 5) -> Bool {
        let category = app.buttons[AccessibilityIdentifiers.Settings.category(route)]
        guard category.exists || category.waitForExistence(timeout: timeout) else { return false }
        category.tap()
        return true
    }

    /// Back out of a Settings category to the hub. Rows such as Life
    /// Management sit inside a category, so Back from them lands on the
    /// category page first.
    @discardableResult
    func returnToHub(timeout: TimeInterval = 5) -> Bool {
        for _ in 0..<3 {
            if navigationBar.waitForExistence(timeout: 1) {
                return true
            }
            let back = app.navigationBars.firstMatch.buttons.element(boundBy: 0)
            guard back.exists else { break }
            back.tap()
        }
        return navigationBar.waitForExistence(timeout: timeout)
    }

    /// Navigate to Life Management, on the "Plan & areas" page.
    func navigateToLifeManagement() {
        if lifeManagementRow.exists == false {
            openCategory("planAndOrganize")
        }
        _ = lifeManagementRow.waitForExistence(timeout: 5)
        lifeManagementRow.tap()
    }

    /// Navigate to "All Eva settings", on the "Advanced" page.
    func navigateToAIAssistant() {
        if aiAssistantRow.exists == false {
            openCategory("advanced")
        }
        _ = aiAssistantRow.waitForExistence(timeout: 5)
        aiAssistantRow.tap()
    }

    /// Backward-compatible alias for older tests.
    @discardableResult
    func navigateToProjectManagement() -> ProjectManagementPage {
        // Life Management lives on the "Plan & areas" page; the hub lists
        // pages, not the rows in them.
        if lifeManagementRow.waitForExistence(timeout: 1) == false {
            openCategory("planAndOrganize", timeout: 3)
        }
        if lifeManagementRow.waitForExistence(timeout: 3) {
            lifeManagementRow.tap()
        }
        return ProjectManagementPage(app: app)
    }

    /// Backward-compatible alias for older tests.
    func navigateToLLMSettings() {
        navigateToAIAssistant()
    }

    /// Tap app version to show version info
    func tapAppVersion() {
        appVersionRow.tap()
    }

    // MARK: - Verifications

    /// Verify settings screen is displayed
    @discardableResult
    func verifyIsDisplayed(timeout: TimeInterval = 5) -> Bool {
        return navigationBar.waitForExistence(timeout: timeout)
    }

    /// Verify life management row exists
    func verifyLifeManagementRowExists() -> Bool {
        return lifeManagementRow.exists
    }

    /// Verify AI assistant row exists
    func verifyAIAssistantRowExists() -> Bool {
        return aiAssistantRow.exists
    }

    /// A row of its own for projects, apart from Life management.
    func verifyProjectManagementRowExists() -> Bool {
        return app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Project")).firstMatch.exists
    }

    /// Backward-compatible alias for older tests.
    func verifyLLMSettingsRowExists() -> Bool {
        return verifyAIAssistantRowExists()
    }

    /// Verify app version is displayed
    func verifyAppVersionDisplayed() -> Bool {
        return appVersionRow.exists
    }

    /// Get app version text
    func getAppVersionText() -> String {
        return appVersionRow.label
    }

    // MARK: - Wait Helpers

    /// Wait for settings to be dismissed
    @discardableResult
    func waitForDismissal(timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: navigationBar)

        let result = XCTWaiter.wait(for: [expectation], timeout: timeout)
        return result == .completed
    }

    /// Wait for life management screen to appear
    @discardableResult
    func waitForLifeManagement(timeout: TimeInterval = 5) -> Bool {
        let lifeManagementView = app.descendants(matching: .any)["settings.lifeManagement.view"]
        return lifeManagementView.waitForExistence(timeout: timeout)
    }

    /// Backward-compatible alias for older tests.
    @discardableResult
    func waitForProjectManagement(timeout: TimeInterval = 5) -> Bool {
        let lifeManagementView = app.descendants(matching: .any)["settings.lifeManagement.view"]
        return lifeManagementView.waitForExistence(timeout: timeout)
    }
}

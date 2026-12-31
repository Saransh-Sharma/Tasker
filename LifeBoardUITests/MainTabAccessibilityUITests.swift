import XCTest

/// Native audits must run on the selected route, including Journal. No
/// issue filter: a new clipped label or inaccessible button fails the run.
@MainActor
final class MainTabAccessibilityUITests: XCTestCase {
    func testHome() throws { try audit("home") }
    func testPlan() throws { try audit("plan") }
    func testTrack() throws { try audit("track") }
    func testJournal() throws { try audit("journal") }

    private func audit(_ route: String) throws {
        let app = XCUIApplication()
        let matrix = ProcessInfo.processInfo.environment["LIFEBOARD_ACCESSIBILITY_MATRIX"] ?? "default"
        let appearance: String
        let size: String
        switch matrix {
        case "accessibilityXXXL":
            appearance = "dark"
            size = "UICTContentSizeCategoryAccessibilityXXXL"
        case "boldHighContrast":
            appearance = "high-contrast-light"
            size = "UICTContentSizeCategoryL"
        case "reducedMotionTransparency":
            appearance = "reduced-transparency"
            size = "UICTContentSizeCategoryL"
        case "assistiveInteraction":
            appearance = "high-contrast-dark"
            size = "UICTContentSizeCategoryL"
        default:
            appearance = "light"
            size = "UICTContentSizeCategoryL"
        }
        let dark = appearance.hasSuffix("dark")
        app.launchArguments = [
            "-RESET_APP_STATE", "-UI_TESTING", "-SKIP_ONBOARDING", "-DISABLE_CLOUD_SYNC",
            "-LIFEBOARD_TEST_EVA_ACTIVATION_COMPLETED", "-LIFEBOARD_TEST_SEED_ESTABLISHED_WORKSPACE",
            "-LIFEBOARD_ENABLE_LIFE_OS_FOUNDATION", "-LIFEBOARD_ENABLE_PREMIUM_IA_V5",
            "-LIFEBOARD_ENABLE_TRACK_FOUNDATIONS_V2", "-LIFEBOARD_ENABLE_JOURNAL_V1",
            "-LIFEBOARD_ENABLE_PLANNING_CORE_V1", "-LIFEBOARD_ENABLE_LIFE_OS_UNIFIED_PRESENTATION_V2",
            "-LIFEBOARD_VISUAL_APPEARANCE=\(appearance)", "-AppleInterfaceStyle", dark ? "Dark" : "Light",
            "-LIFEBOARD_CELESTIAL_PHASE=\(dark ? "midday" : "night")",
            "-UIPreferredContentSizeCategoryName", size
        ]
        app.launchEnvironment["PERFORMANCE_TEST"] = "1"
        app.launch()
        defer { app.terminate() }

        let destinations = app.buttons.matching(NSPredicate(format: "identifier IN %@", [
            AccessibilityIdentifiers.Shell.destination(route),
            AccessibilityIdentifiers.Shell.expandedDestination(route)
        ]))
        guard destinations.firstMatch.waitForExistence(timeout: 45) else {
            XCTFail("Missing tab \(route)")
            return
        }
        // The dock can switch between compact and expanded during launch.
        // Re-resolve the visible button before the single navigation tap.
        let tabReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            destinations.allElementsBoundByIndex.contains(where: \.isHittable)
        }, object: nil)
        guard XCTWaiter.wait(for: [tabReady], timeout: 12) == .completed else {
            XCTFail("No hittable tab for \(route)")
            return
        }
        let tab = try XCTUnwrap(destinations.allElementsBoundByIndex.first(where: \.isHittable))
        checkTarget(tab, in: app)
        if route != "home" { tab.tap() }
        let more = app.buttons[AccessibilityIdentifiers.Shell.more(route)].firstMatch
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == YES"), object: more)
        guard XCTWaiter.wait(for: [ready], timeout: 38) == .completed else {
            XCTFail("Expected visible \(route) controls")
            return
        }
        checkTarget(more, in: app)
        checkTarget(app.buttons["foundation.search.\(route)"].firstMatch, in: app)
        if route == "journal" {
            XCTAssertTrue(app.descendants(matching: .any)["journal.workspace"].firstMatch.waitForExistence(timeout: 8))
        }
        if route == "plan" {
            // The tab and heading both say Plan. Verify the heading itself
            // has reflowed before asking XCTest to vary the size again.
            let title = app.staticTexts["foundation.rootTitle"].firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 8))
            let height = title.frame.height
            XCTContext.runActivity(named: "Plan heading height \(height) pt") { _ in }
            if matrix == "accessibilityXXXL" {
                XCTAssertGreaterThanOrEqual(height, 56)
            } else {
                XCTAssertLessThan(height, 44)
            }
        }
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "\(route)-\(appearance)-\(matrix)"
        capture.lifetime = .keepAlways
        add(capture)
        try app.performAccessibilityAudit { issue in
            // Keep every native finding and record the element alongside it.
            // XCTest otherwise reports the same generic message for each label.
            if let node = issue.element {
                let detail = [issue.compactDescription, node.identifier, node.label, String(describing: node.frame)]
                    .joined(separator: " · ")
                XCTContext.runActivity(named: detail) { _ in }
            }
            return false
        }
    }

    private func checkTarget(_ control: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(control.isHittable, control.identifier)
        XCTAssertFalse(control.label.isEmpty, control.identifier)
        let visible = app.windows.firstMatch.frame.intersection(control.frame)
        XCTAssertGreaterThanOrEqual(visible.width, 44, control.identifier)
        XCTAssertGreaterThanOrEqual(visible.height, 44, control.identifier)
    }
}

/// The same synthetic workload as the native screen review. The route driver
/// waits for a screenshot acknowledgement, leaving the page interactive.
@MainActor
final class BriefingJourneyUITests: XCTestCase {
    private func open(_ route: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-UI_TESTING", "-DISABLE_ANIMATIONS", "-SKIP_ONBOARDING", "-DISABLE_CLOUD_SYNC",
            "-DISABLE_LLM", "-RESET_APP_STATE", "-LIFEBOARD_TEST_EVA_ACTIVATION_COMPLETED",
            "-LIFEBOARD_TEST_SEED_ESTABLISHED_WORKSPACE", "-LIFEBOARD_TEST_SEED_HABIT_BOARD_WORKSPACE",
            "-LIFEBOARD_ENABLE_LIFE_OS_FOUNDATION", "-LIFEBOARD_ENABLE_PREMIUM_IA_V5",
            "-LIFEBOARD_ENABLE_TRACK_FOUNDATIONS_V2", "-LIFEBOARD_ENABLE_JOURNAL_V1",
            "-LIFEBOARD_ENABLE_PLANNING_CORE_V1", "-LIFEBOARD_ENABLE_LIFE_OS_UNIFIED_PRESENTATION_V2",
            "-LIFEBOARD_ENABLE_FOCUS_EXECUTION_V2", "-LIFEBOARD_REVIEW=\(route)"
        ]
        app.launch()
        return app
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testMorningExpandsDeadlinesAndReturnsFromTheCalendar() {
        let app = open("morning")
        defer { app.terminate() }
        let deadlines = app.buttons["briefing.all.deadlines"].firstMatch
        XCTAssertTrue(deadlines.waitForExistence(timeout: 24))
        let timeline = app.descendants(matching: .any)["briefing.timeline"].firstMatch
        XCTAssertTrue(timeline.exists)
        deadlines.tap()
        XCTAssertTrue(deadlines.label.localizedCaseInsensitiveContains("Show less"))
        capture(app, "morningExpanded")
        deadlines.tap()
        XCTAssertTrue(deadlines.label.localizedCaseInsensitiveContains("See all"))
        timeline.tap()
        let back = app.buttons["Back to Morning"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 6))
        capture(app, "morningEvents")
        back.tap()
        XCTAssertTrue(deadlines.waitForExistence(timeout: 6))
        app.buttons["briefing.options"].firstMatch.tap()
        let customize = app.buttons["Customize briefing"].firstMatch
        XCTAssertTrue(customize.waitForExistence(timeout: 6))
        customize.tap()
        XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: 6))
        capture(app, "customizeBriefing")
    }

    func testHomeDeadlineIsCompactUntilOpenedAndPlansOnce() {
        let app = open("home")
        defer { app.terminate() }
        let toggle = app.buttons["home.deadlines.toggle"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 24))
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'home.deadline.'"))
        XCTAssertEqual(rows.count, 1)
        let plans = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'deadline.plan.'"))
        XCTAssertEqual(plans.count, 0)
        // The task above this row grows as the launch fixture loads.
        // Let the row settle before sending one tap, just as for the ritual.
        let deadline = Date().addingTimeInterval(6)
        var lastFrame = CGRect.zero
        var steadySince = Date()
        while Date() < deadline {
            let frame = toggle.exists && toggle.isHittable ? toggle.frame : .zero
            if frame != lastFrame {
                lastFrame = frame
                steadySince = Date()
            }
            if !frame.isEmpty, app.frame.contains(frame), Date().timeIntervalSince(steadySince) >= 0.4 { break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        guard toggle.isHittable, !lastFrame.isEmpty, lastFrame == toggle.frame,
              Date().timeIntervalSince(steadySince) >= 0.4 else { return XCTFail("Deadline control did not settle") }
        toggle.tap()
        XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 6))
        rows.firstMatch.tap()
        let plan = plans.firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 6))
        capture(app, "homeExpanded")
        plan.tap()
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 8))
        XCTAssertEqual(rows.count, 1)
        capture(app, "homePlanned")
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        XCTAssertFalse(undo.exists)
    }
}

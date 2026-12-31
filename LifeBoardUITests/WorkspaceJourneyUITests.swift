import XCTest

/// Runs on one device, with a clean local store per journey.
@MainActor
final class WorkspaceJourneyUITests: XCTestCase {
    private let app = XCUIApplication()

    private func start(_ root: String, extra: [String] = [], night: Bool = false) {
        continueAfterFailure = false
        var args = ["-RESET_APP_STATE", "-UI_TESTING", "-DISABLE_ANIMATIONS", "-DISABLE_CLOUD_SYNC", "-DISABLE_LLM"]
        if root != "onboarding" {
            args += ["-SKIP_ONBOARDING", "-LIFEBOARD_TEST_EVA_ACTIVATION_COMPLETED",
                     "-LIFEBOARD_TEST_SEED_ESTABLISHED_WORKSPACE", "-LIFEBOARD_ENABLE_LIFE_OS_FOUNDATION",
                     "-LIFEBOARD_ENABLE_PREMIUM_IA_V5", "-LIFEBOARD_ENABLE_JOURNAL_V1",
                     "-LIFEBOARD_ENABLE_TRACK_FOUNDATIONS_V2", "-LIFEBOARD_ENABLE_PLANNING_CORE_V1",
                     "-LIFEBOARD_ENABLE_LIFE_OS_UNIFIED_PRESENTATION_V2", "-LIFEBOARD_INITIAL_DESTINATION=\(root)"]
        }
        if night {
            var calendar = Calendar(identifier: .gregorian)
            let zone = TimeZone.knownTimeZoneIdentifiers.first {
                guard let tz = TimeZone(identifier: $0) else { return false }
                calendar.timeZone = tz
                return calendar.component(.hour, from: Date()) == 22
            }
            app.launchEnvironment["TZ"] = zone
            args += ["-LIFEBOARD_CELESTIAL_PHASE=night", "-LIFEBOARD_VISUAL_APPEARANCE=dark", "-AppleInterfaceStyle", "Dark"]
        }
        app.launchArguments = args + extra
        app.launch()
        let anchor = root == "onboarding" ? "onboarding.lifeweave.intent.clarityToday"
            : extra.contains("-LIFEBOARD_TEST_OPEN_SETTINGS") ? "settings.search.field" : "foundation.more.\(root)"
        require(id(anchor), timeout: 45)
    }

    private var all: XCUIElementQuery { app.descendants(matching: .any) }
    private func id(_ key: String) -> XCUIElement { all.matching(identifier: key).firstMatch }
    private func prefix(_ key: String) -> XCUIElementQuery {
        all.matching(NSPredicate(format: "identifier BEGINSWITH %@", key))
    }
    private func words(_ part: String) -> XCUIElement {
        all.matching(NSPredicate(format: "label CONTAINS[c] %@", part)).firstMatch
    }

    @discardableResult
    private func require(_ element: XCUIElement, timeout: TimeInterval = 9,
                         file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        if !element.exists && !element.waitForExistence(timeout: timeout) {
            shot("Missing element at line \(line)")
            XCTFail("Missing \(element)", file: file, line: line)
        }
        return element
    }

    private func press(_ key: String, file: StaticString = #filePath, line: UInt = #line) {
        tapWhenReady(id(key), file: file, line: line)
    }

    private func tapWhenReady(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        require(element, file: file, line: line)
        // A sheet can expose controls before it finishes presenting. Avoid scrolling
        // the page behind a sheet while the control is still becoming available.
        let ready = NSPredicate(format: "hittable == YES AND enabled == YES")
        if !element.isHittable || !element.isEnabled {
            let first = XCTNSPredicateExpectation(predicate: ready, object: element)
            if XCTWaiter.wait(for: [first], timeout: 1) != .completed {
                if !element.isHittable && element.frame.midY > app.frame.midY { app.swipeUp() }
                let settled = XCTNSPredicateExpectation(predicate: ready, object: element)
                XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 5), .completed,
                               "Could not activate \(element)", file: file, line: line)
            }
        }
        XCTAssertTrue(element.isEnabled && element.isHittable, element.identifier, file: file, line: line)
        element.tap()
    }

    private func shot(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    func testE08HomeHeaderAndWelcomeBackUndo() {
        start("home")
        defer { app.terminate() }
        require(id("home.hero"), timeout: 25)
        let now = Date()
        let heading = require(id("foundation.rootTitle"))
        XCTAssertEqual(heading.label, now.formatted(.dateTime.weekday(.wide)))
        let date = now.formatted(.dateTime.month(.wide).day())
        let context = require(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", date)).firstMatch)
        XCTAssertLessThan(heading.frame.midY, context.frame.midY)
        XCTAssertLessThanOrEqual(context.frame.height, 28, "Home date must fit on a single line")
        for control in ["openEva", "search", "more"] {
            let target = require(id("foundation.\(control).home"))
            XCTAssertFalse(heading.frame.intersects(target.frame))
            XCTAssertFalse(context.frame.intersects(target.frame))
        }
        XCTAssertFalse(words("overlap").exists, "The established workspace has no overlapping events")
        shot("E08 Home date and controls")
        app.terminate()
        start("home", extra: ["-LIFEBOARD_TEST_SEED_RESCUE_WORKSPACE", "-LIFEBOARD_FORCE_WELCOME_BACK"])
        let review = require(id("home.welcomeBack.oneByOne"), timeout: 25)
        let count = require(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[1-9][0-9]* tasks? from earlier")).firstMatch)
        let original = count.label
        let number = Int(original.split(separator: " ").first ?? "") ?? 0
        XCTAssertGreaterThan(number, 1)
        XCTAssertEqual(require(id("home.welcomeBack.keep")).label, "Keep")
        XCTAssertEqual(review.label, "Review tasks")
        let habit = id("home.welcomeBack.habit")
        if habit.exists { XCTAssertFalse(habit.label.isEmpty) }
        shot("E08 Earlier tasks and choices")
        tapWhenReady(review)
        let choices = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "home.review.move."))
        require(choices.firstMatch)
        XCTAssertEqual(choices.count, number)
        let movedID = choices.firstMatch.identifier
        tapWhenReady(choices.firstMatch)
        require(app.staticTexts["Moved to Someday"].firstMatch)
        let undo = require(id("home.review.undo"))
        require(app.staticTexts["\(number - 1) tasks from earlier"].firstMatch)
        shot("E08 Someday receipt")
        tapWhenReady(undo)
        require(app.staticTexts[original].firstMatch)
        press("home.welcomeBack.oneByOne")
        require(id(movedID))
        XCTAssertEqual(choices.count, number)
    }

    func testE09WeekShowsTodayAndOneReview() {
        // Seed prior-week records and unfinished work even early in a new week.
        start("plan", extra: ["-LIFEBOARD_TEST_SEED_INSIGHTS_HISTORY", "-LIFEBOARD_TEST_SEED_RESCUE_WORKSPACE"])
        defer { app.terminate() }
        press("plan.lens.Week")
        let today = require(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'plan.week.' AND label BEGINSWITH 'Today'")).firstMatch)
        XCTAssertTrue(today.isHittable, "Today must be visible before any scrolling")
        let doors = app.buttons.matching(NSPredicate(format: "label IN %@", ["Review week", "Plan week"]))
        let door = require(doors.firstMatch)
        XCTAssertEqual(doors.count, 1)
        XCTAssertEqual(door.identifier, "plan.week.openWorkspace")
        shot("E09 Week at entry")
        XCTAssertEqual(door.label, "Review week", "The seeded week has history to review")
        tapWhenReady(door)
        let line = require(prefix("weekly.line.").firstMatch, timeout: 18)
        XCTAssertFalse(line.label.isEmpty)
        XCTAssertEqual(require(id("weekly.more")).value as? String, "collapsed")
        XCTAssertFalse(id("weekly.more.lessons").exists)
        shot("E09 Look back with More folded")
        // The surrounding navigation route supplies the footer identifier.
        require(app.buttons["Next"].firstMatch).tap()
        let bulk = require(app.buttons["All next week"].firstMatch)
        XCTAssertEqual(bulk.label, "All next week")
        XCTAssertTrue(bulk.isEnabled)
        require(words("unfinished"))
        shot("E09 Sort unfinished work")
    }

    func testE10InboxFilesDatedCaptureInOneTapAndUndoes() {
        start("plan", extra: ["-LIFEBOARD_TEST_SEED_INBOX_CAPTURES"])
        defer { app.terminate() }
        press("plan.lens.Inbox")
        // The first widget capture has a planned date and no separate deadline.
        let capture = app.staticTexts.matching(NSPredicate(
            format: "identifier == 'plan.inbox.row.A1B2C3D4-0001-4000-8000-00000000FEED' AND label == 'Email the studio'"
        )).firstMatch
        require(capture, timeout: 18)
        // SwiftUI may expose the container identifier on every deck action.
        // Check the single File action only on the exact capture verified above.
        let files = app.buttons.matching(NSPredicate(format: "label == 'File'"))
        let file = require(files.firstMatch)
        XCTAssertEqual(files.count, 1)
        XCTAssertTrue(file.isEnabled)
        let facts = require(words("Proposed date Tomorrow"))
        XCTAssertTrue(facts.label.contains("duration 45 min"))
        XCTAssertTrue(facts.label.contains("3:00") || facts.label.contains("15:00"))
        shot("E10 Dated capture")
        tapWhenReady(file)
        require(words("Filed · Tomorrow"))
        let undo = require(app.buttons["Undo"].firstMatch)
        XCTAssertFalse(capture.exists)
        require(words("2 captures"))
        shot("E10 Filed with Undo")
        tapWhenReady(undo)
        require(capture)
        require(file)
        require(words("3 captures"))
        XCTAssertTrue(require(words("Proposed date Tomorrow")).label.contains("duration 45 min"))
        shot("E10 Restored pending capture")
    }

    func testF07JournalSaveDeleteUndoRestoreAndBrowseAtNight() {
        start("journal", night: true)
        defer { app.terminate() }
        let line = "The garden opened early"
        let field = require(id("journal.today.write"), timeout: 20)
        field.tap()
        field.typeText(line)
        press("journal.today.save")
        require(words("Entry saved"))
        require(app.buttons["Undo"].firstMatch)
        shot("F07 Night journal saved")
        dismissReceipt()
        for round in 1...2 {
            // The timestamp opens the individual entry's menu. Long pressing
            // the selectable prose instead opens the system copy menu.
            let timestamp = require(prefix("journal.day.entry.").firstMatch)
            timestamp.press(forDuration: 0.85)
            let remove = app.buttons["Delete entry"].firstMatch
            if !remove.exists && !remove.waitForExistence(timeout: 1.5) {
                press("journal.day.menu")
                require(app.buttons["Edit"].firstMatch).tap()
                require(app.buttons["Entry actions"].firstMatch).tap()
            }
            // UIKit publishes a context menu's actions before its opening
            // animation settles, especially when reopened straight after Undo.
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == YES"), object: require(remove))
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 4), .completed)
            remove.tap()
            XCTAssertTrue(remove.waitForNonExistence(timeout: 4))
            require(words("Entry deleted"))
            let undo = require(app.buttons["Undo"].firstMatch)
            XCTAssertFalse(app.staticTexts[line].firstMatch.exists)
            shot("F07 Entry removed \(round)")
            if round == 1 {
                undo.tap()
                require(app.staticTexts[line].firstMatch)
            } else {
                dismissReceipt()
            }
        }
        press("foundation.more.journal")
        let trash = require(app.buttons["Recently deleted · 1"].firstMatch)
        XCTAssertEqual(trash.label, "Recently deleted · 1")
        shot("F07 Recently deleted count")
        tapWhenReady(trash)
        let restore = require(app.buttons["Restore"].firstMatch)
        XCTAssertEqual(restore.label, "Restore")
        require(words(line))
        tapWhenReady(restore)
        require(words("Entry restored"))
        XCTAssertTrue(restore.waitForNonExistence(timeout: 5))
        shot("F07 Restored from trash")
        require(app.buttons["Close"].firstMatch).tap()
        require(app.staticTexts[line].firstMatch)
        let dayMenu = require(app.buttons["Day actions"].firstMatch)
        XCTAssertEqual(dayMenu.label, "Day actions")
        tapWhenReady(dayMenu)
        let deletion = app.buttons["Delete day"].firstMatch
        if !deletion.exists && !deletion.waitForExistence(timeout: 1.5) {
            // A closing sheet may absorb the first tap.
            dayMenu.tap()
        }
        require(deletion)
        let keep = app.buttons["Keep from Eva"].firstMatch
        if keep.exists {
            keep.tap()
            require(id("journal.day.exclusionBadge"))
            shot("F07 Day excluded from Eva")
        } else {
            // No cloud grant is seeded. Never grant access to make a test pass.
            require(words("Eva can’t read your journal"))
            shot("F07 Journal already private")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.12)).tap()
        }
        press("journal.section.Library")
        require(id("journal.library.search"))
        require(id("journal.library.when"))
        shot("F07 Library search and dates")
        press("journal.section.Calendar")
        press("journal.calendar.month")
        require(id("journal.monthPicker.previousYear"))
        XCTAssertEqual(prefix("journal.monthPicker.month.").count, 12)
        shot("F07 Month picker")
        require(app.buttons["Close"].firstMatch).tap()
        press("journal.calendar.previousMonth")
        press("journal.calendar.day.12")
        require(words("What happened that day?"))
        shot("F07 Empty past day offers writing")
    }

    private func dismissReceipt() {
        let dismiss = id("lifeboard.receipt.dismiss")
        if dismiss.exists { dismiss.tap() }
        else if app.buttons["Dismiss"].firstMatch.exists { app.buttons["Dismiss"].firstMatch.tap() }
        else { XCTAssertTrue(app.buttons["Undo"].firstMatch.waitForNonExistence(timeout: 12)) }
    }

    func testF08SettingsSearchNotificationFooterAndPages() {
        start("home", extra: ["-LIFEBOARD_TEST_OPEN_SETTINGS"])
        defer { app.terminate() }
        let search = id("settings.search.field")
        let categories = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'settings.category.'"))
        require(id("settings.category.advanced"))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == 'Settings'")).count, 1)
        XCTAssertEqual(categories.count, 9)
        XCTAssertFalse(words("Calendar & Health").exists)
        let titles = ["Eva", "Notifications", "Calendar", "Health", "Plan & areas", "Look & feel", "Privacy & data", "Help", "Advanced"]
        for (row, title) in zip(categories.allElementsBoundByIndex, titles) {
            XCTAssertTrue(row.label.contains(title), row.label)
            let fact = row.label.replacingOccurrences(of: title, with: "").trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            XCTAssertFalse(fact.isEmpty && (row.value as? String ?? "").isEmpty, "Missing summary on \(title)")
        }
        shot("F08 Nine Settings categories")
        search.tap()
        search.typeText("quiet")
        let quiet = require(id("settings.notifications.quietHours.row"))
        XCTAssertTrue(quiet.label.contains("Quiet hours"))
        shot("F08 Search for quiet")
        tapWhenReady(quiet)
        let footer = require(id("settings.notifications.quietHours.footer"))
        if !search.exists || !search.isHittable {
            require(app.navigationBars["Notifications"].firstMatch)
        } else {
            // The selected page replaces the detail pane and the hub stays visible.
            require(app.navigationBars["Settings"].firstMatch)
        }
        XCTAssertTrue(footer.label.contains("reminders still arrive") || footer.label.contains("any notifications yet"))
        shot("F08 Quiet hours exceptions")
        backToSettings()
        if id("settings.search.clear").exists { press("settings.search.clear") }
        press("settings.category.eva")
        let runs = require(words("Where Eva runs"))
        XCTAssertLessThan(runs.frame.minY, require(id("settings.eva.cloud")).frame.minY)
        shot("F08 Where Eva runs")
        backToSettings()
        press("settings.category.privacyAndData")
        require(id("settings.privacy.journal"))
        require(id("settings.privacy.evaSharing"))
        require(id("settings.privacy.evaChats"))
        shot("F08 Privacy controls")
        backToSettings()
        press("settings.category.advanced")
        require(id("settings.advanced.models"))
        require(id("settings.advanced.instructions"))
        require(id("settings.advanced.connections"))
        shot("F08 Advanced controls")
    }

    private func backToSettings() {
        let search = id("settings.search.field")
        if !search.exists || !search.isHittable { tapWhenReady(app.navigationBars.buttons.firstMatch) }
        require(search)
    }

    func testF09OnboardingKeepsAnswersAndStartsWithRealTask() {
        start("onboarding")
        defer { app.terminate() }
        let base = "onboarding.lifeweave."
        let primary = base + "primary"
        XCTAssertFalse(id(primary).exists)
        press(base + "intent.clarityToday")
        require(id(base + "step.lifeAreas"))
        press(base + "back")
        require(id(base + "step.arrival"))
        XCTAssertEqual(require(id(primary)).label, "Continue")
        shot("F09 Answer retained after Back")
        press(primary)
        press(base + "area.work-career")
        press(base + "area.health-self")
        press(primary)
        let field = require(id(base + "capture.field"))
        let title = "Send the launch handoff"
        field.tap()
        field.typeText(title + " Friday 3pm")
        let parsed = require(id(base + "capture.understood")).label
        let weekday = Calendar.current.component(.weekday, from: Date())
        XCTAssertTrue(parsed.contains("Fri") || (weekday == 5 && parsed.contains("Tomorrow")) || (weekday == 6 && parsed.contains("Today")), parsed)
        XCTAssertTrue(parsed.contains("3:00") && parsed.contains("PM") || parsed.contains("15:00"), parsed)
        shot("F09 Friday at three")
        press(primary)
        require(id(base + "step.reveal"), timeout: 25)
        require(id("onboarding.habit.read"))
        require(id("onboarding.habit.planTomorrow"))
        press("onboarding.habit.walk")
        XCTAssertTrue(require(id("onboarding.habit.added")).label.contains("Walk"))
        XCTAssertEqual(require(id("onboarding.habit.undo")).label, "Undo")
        shot("F09 Starter habit and Undo")
        press(primary)
        // The background and interactive card share an identifier. Only the
        // interactive card contains the newly saved task.
        let hero = require(app.otherElements.matching(identifier: "home.hero").containing(
            NSPredicate(format: "identifier BEGINSWITH 'home.task.' AND label CONTAINS[c] %@", title)
        ).firstMatch, timeout: 35)
        let task = require(app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'home.task.' AND label CONTAINS[c] %@", title
        )).firstMatch)
        let circle = require(app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'home.taskCheckbox.' AND label == %@", title
        )).firstMatch)
        XCTAssertEqual(circle.identifier, task.identifier.replacingOccurrences(of: "home.task.", with: "home.taskCheckbox."))
        let start = require(hero.buttons["Start"].firstMatch)
        for button in [task, circle, start] {
            XCTAssertTrue(hero.frame.contains(CGPoint(x: button.frame.midX, y: button.frame.midY)))
            XCTAssertTrue(button.isHittable && button.isEnabled)
        }
        shot("F09 First task on Home with Start")
    }

    func testF10NewHabitLogInHistoryAndInsightsAtNight() {
        start("track", extra: ["-LIFEBOARD_TEST_SEED_INSIGHTS_HISTORY"], night: true)
        defer { app.terminate() }
        let ring = require(all.matching(NSPredicate(
            format: "identifier BEGINSWITH 'home.habitsToday.ring.' AND label == 'Walk after lunch'"
        )).firstMatch, timeout: 30)
        XCTAssertFalse((ring.value as? String ?? "").hasPrefix("Done"))
        tapWhenReady(ring)
        require(all.matching(NSPredicate(format: "identifier == %@ AND value BEGINSWITH 'Done'", ring.identifier)).firstMatch)
        shot("F10 Walk logged tonight")
        press("track.lens.history")
        let entry = require(all.matching(NSPredicate(
            format: "identifier BEGINSWITH 'track.history.' AND label CONTAINS 'Walk after lunch' AND label CONTAINS 'Habit' AND label CONTAINS 'Done'"
        )).firstMatch, timeout: 18)
        let today = require(app.staticTexts["Today"].firstMatch)
        XCTAssertGreaterThanOrEqual(entry.frame.midY, today.frame.midY)
        XCTAssertTrue(entry.isHittable)
        shot("F10 Walk in Today history")
        press("foundation.more.track")
        let insights = require(app.buttons["Insights"].firstMatch)
        XCTAssertEqual(insights.label, "Insights")
        tapWhenReady(insights)
        let why = require(id("insights.interpretation.why"), timeout: 20)
        XCTAssertEqual(why.label, "Why?")
        XCTAssertEqual(why.value as? String, "Collapsed")
        XCTAssertTrue(require(id("insights.interpretation.claim")).label.contains("of 7 days"))
        XCTAssertFalse(id("insights.overview.quietToday").exists)
        shot("F10 Insights with a record today")
        tapWhenReady(why)
        let evidence = require(id("insights.why"))
        XCTAssertEqual(why.value as? String, "Expanded")
        let rows = evidence.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS 'of 7 days'"))
        require(rows.firstMatch)
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue((rows.firstMatch.value as? String ?? "").contains(":"), "Counted weekdays should be named")
        shot("F10 Counted weekdays")
    }

    func testF11ReviewOneLocalStepAndUndoFromTheSameTask() throws {
        start("home")
        defer { app.terminate() }
        let task = require(app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'home.task.' AND label CONTAINS[c] 'Archive brief'"
        )).firstMatch, timeout: 30)
        let homeID = task.identifier
        tapWhenReady(task)
        let title = app.textFields["task.editor.title"].firstMatch
        XCTAssertEqual(require(title).value as? String, "Archive brief")
        let removeButtons = app.buttons.matching(NSPredicate(format: "label == 'Remove step'"))
        let row = removeButtons.firstMatch
        XCTAssertFalse(row.exists)
        press("task.editor.eva.step")
        let wording = require(id("task.editor.eva.wording"))
        let suggestion = try XCTUnwrap(wording.value as? String)
        XCTAssertEqual(suggestion, "Find the latest version of brief")
        XCTAssertFalse(id("task.editor.eva.undo").exists)
        shot("F11 One suggested step before approval")
        press("task.editor.eva.approve")
        let undo = require(id("task.editor.eva.undo"))
        require(app.staticTexts["Step added"].firstMatch)
        require(app.buttons[suggestion].firstMatch)
        XCTAssertEqual(removeButtons.count, 1)
        shot("F11 Approved step and Undo")
        tapWhenReady(undo)
        XCTAssertTrue(row.waitForNonExistence(timeout: 8))
        XCTAssertFalse(app.buttons[suggestion].firstMatch.exists)
        tapWhenReady(app.navigationBars.firstMatch.buttons.element(boundBy: 0))
        XCTAssertTrue(title.waitForNonExistence(timeout: 8))
        press(homeID)
        XCTAssertEqual(require(title).value as? String, "Archive brief")
        require(id("task.editor.eva.step"))
        XCTAssertFalse(row.exists)
        XCTAssertFalse(app.buttons[suggestion].firstMatch.exists)
        shot("F11 Same task after Undo and reopen")
    }

    func testF11EvaOpenersFitWithinChat() {
        start("home")
        defer { app.terminate() }
        press("foundation.openEva.home")
        let container = require(id("chat.emptyState.container"), timeout: 25)
        let field = require(app.textFields["eva.structured.composer"].firstMatch)
        XCTAssertEqual(field.placeholderValue, "Ask Eva")
        XCTAssertTrue(field.isHittable)
        let chips = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chat.starter.'"))
        require(chips.firstMatch)
        let bounds = app.frame
        let title = require(app.staticTexts["Eva"].firstMatch)
        let facts = app.staticTexts.matching(identifier: "chat.emptyState.facts")
        require(facts.firstMatch)
        XCTAssertEqual(facts.count, 1)
        XCTAssertEqual(facts.firstMatch.label, "6 tasks left")
        XCTAssertLessThanOrEqual(facts.count + chips.count, 2)
        XCTAssertFalse(id("chat.emptyState.title").exists, "The header already names Eva")
        XCTAssertLessThan(title.frame.midY, container.frame.midY)
        XCTAssertLessThan(container.frame.midY, field.frame.midY)
        for chip in chips.allElementsBoundByIndex {
            XCTAssertFalse(chip.label.isEmpty)
            XCTAssertGreaterThanOrEqual(chip.frame.minX, bounds.minX)
            XCTAssertLessThanOrEqual(chip.frame.maxX, bounds.maxX)
            XCTAssertLessThanOrEqual(chip.frame.maxY, field.frame.minY)
            XCTAssertTrue(chip.isHittable)
        }
        shot("F11 Eva fact and complete starter group")
        // Model-disabled run. Verify the input locally without requesting a reply.
        field.tap()
        field.typeText("What is next")
        XCTAssertTrue((field.value as? String ?? "").contains("What is next"))
        shot("F11 Eva draft without sending")
    }
}

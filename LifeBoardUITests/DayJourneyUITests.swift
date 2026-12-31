import UIKit
import XCTest

/// E1–E7 exercise the production screens and their real save/Undo paths.
/// All records come from the UI-test workspace or are created through the UI.
@MainActor
final class DayJourneyUITests: XCTestCase {
    private let app = XCUIApplication()
    private let established = "-LIFEBOARD_TEST_SEED_ESTABLISHED_WORKSPACE"
    private let overload = "-LIFEBOARD_TEST_SEED_OVERLOADED_DAY"
    private let homeTaskPrefix = "home.task."
    private let fitPrefix = "plan.fit.destination."

    func testE01StartTheDayAndUndo() throws {
        launch([established, "-LIFEBOARD_TEST_SEED_DAY_OPEN", "-LIFEBOARD_FORCE_DAY_OPEN"])
        defer { app.terminate() }
        let door = button("home.dayRitual")
        expect("Home counts today’s open tasks") {
            door.exists && door.label.contains("Start the day") && door.label.contains("tasks")
        }
        let homeCount = try XCTUnwrap(numbers(door.label).first)
        capture("E01-01-Home-before-start")
        door.tap()
        let count = require(element("dayOpen.count"))
        XCTAssertTrue(text("Must do").exists)
        let tally = numbers(count.label)
        XCTAssertEqual(tally, [3, homeCount])
        let rows = buttons(prefix: "dayOpen.proposal.")
        let first = require(rows.firstMatch)
        let chosenID = String(first.identifier.dropFirst("dayOpen.proposal.".count))
        XCTAssertEqual(rows.matching(NSPredicate(format: "selected == YES")).count, 3)
        // SwiftUI gives the pinned action the scroll view’s dayClose.root
        // identifier. Its label stays specific even as the count changes.
        let commit = require(app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Start the day · ")
        ).firstMatch)
        XCTAssertTrue(commit.label.contains("Start the day · 3 tasks"), commit.label)
        visible(commit)
        capture("E01-02-Must-do-three-picked")

        first.tap()
        expect("The toggle updates both the counter and the action") {
            count.label == "2 of \(homeCount)" && commit.label.contains("2 tasks")
        }
        first.tap()
        expect("Restoring the selection returns three picks") {
            count.label == "3 of \(homeCount)" && commit.label.contains("3 tasks")
        }
        commit.tap()
        let undo = require(undoButton)
        require(text("Day started · 3 tasks"))
        let hero = require(nowTask)
        XCTAssertEqual(hero.identifier, homeTaskPrefix + chosenID)
        XCTAssertTrue(hero.isHittable, "The first confirmed task should be on Home")
        visible(require(button("Start")))
        capture("E01-03-Start-receipt-and-next-task")
        undo.tap()
        expect("Undo clears the receipt and the three-pick commitment") {
            !undo.exists && door.exists && door.label.contains("\(homeCount) tasks")
        }
        door.tap()
        require(commit)
        XCTAssertFalse(element("dayOpen.started").exists)
        XCTAssertEqual(numbers(require(element("dayOpen.count")).label), [3, homeCount])
        capture("E01-04-Restored-proposal")
    }

    func testE02CloseTheDayRelaunchAndUndo() throws {
        launch([established, "-LIFEBOARD_TEST_SEED_DAY_CLOSE", "-LIFEBOARD_FORCE_DAY_CLOSE"])
        defer { app.terminate() }
        let door = require(button("home.dayRitual"), timeout: 15)
        XCTAssertTrue(door.label.contains("Close"), door.label)
        tapSettledRitual(door)
        let facts = require(element("dayClose.facts"))
        let left = try XCTUnwrap(numbers(require(element("dayClose.deck.left")).label).first)
        XCTAssertGreaterThanOrEqual(left, 3)
        XCTAssertTrue(facts.label.contains("\(left) left"), facts.label)
        XCTAssertFalse(text("Calendar not connected").exists)
        let close = require(button("Close the day"))
        visible(close)
        let choices = buttons(prefix: "dayClose.direction.")
        XCTAssertEqual(choices.count, 4)
        for (id, label) in [("tomorrow", "Tomorrow"), ("someday", "Someday"),
                            ("doneAnyway", "Already done"), ("release", "Let it go")] {
            XCTAssertTrue(require(button("dayClose.direction." + id)).label.contains(label))
        }
        require(button("dayClose.deck.allToTomorrow"))
        capture("E02-01-Open-deck-and-pinned-close")
        button("dayClose.direction.doneAnyway").tap()
        expect("One decision leaves the next task and one fewer choice") {
            self.element("dayClose.deck.left").label.contains("\(left - 1) left") && facts.label.contains("1 done")
        }
        XCTAssertEqual(choices.count, 4)
        button("dayClose.deck.bringBack").tap()
        require(button("dayClose.deck.allToTomorrow")).tap()
        require(element("dayClose.deck.settled"))
        XCTAssertEqual(choices.count, 0)
        visible(close)
        close.tap()
        let summary = "Day closed · \(left) moved"
        require(text(summary))
        visible(require(button("dayClose.undo")))
        capture("E02-02-Closed-with-one-undo")
        let done = require(button("Done"))
        done.tap()
        expect("Done returns to Home before the app quits") {
            door.exists && door.isHittable && !done.exists
        }

        // FORCE_DAY_CLOSE overrides even a saved .rest stage. Read the ledger
        // in a new process without that override, reset, or any workspace seed.
        app.terminate()
        launch([], reset: false)
        expect("Home restores the saved close and its time", timeout: 15) {
            door.exists && door.label.contains("Day closed") && door.label.contains(":")
        }
        capture("E02-03-Persisted-Home-row")
        tapSettledRitual(door)
        require(text(summary))
        require(button("dayClose.undo")).tap()
        expect("Undo restores all the original cards") {
            let line = self.element("dayClose.deck.left")
            return line.exists && self.numbers(line.label).first == left && !self.button("dayClose.undo").exists
        }
        capture("E02-04-Reopened-deck")
    }

    func testE03MakeTodayFitOneReceiptAndUndo() throws {
        launch([established, overload])
        defer { app.terminate() }
        let over = require(button("home.header.daySize"))
        XCTAssertTrue(over.label.localizedCaseInsensitiveContains("over"), over.label)
        capture("E03-01-Day-over-capacity")
        over.tap()
        require(text("Make today fit"))
        let remainder = require(element("plan.fit.remainder"))
        let rows = buttons(prefix: fitPrefix)
        require(rows.firstMatch)
        let original = Set(rows.allElementsBoundByIndex.map(\.identifier))
        let launchID = fitPrefix + "D1000000-0000-0000-0000-000000000001"
        let priceID = fitPrefix + "D1000000-0000-0000-0000-000000000002"
        XCTAssertTrue(original.isSuperset(of: [launchID, priceID]))
        XCTAssertTrue(rows.allElementsBoundByIndex.allSatisfy { !self.value($0).isEmpty })
        require(button("plan.fit.keepOne"))
        // Reconstruct the full original work amount before removing a large
        // item. The draft may initially have placed one or both on Tomorrow.
        for id in [launchID, priceID] { setDestination(id, to: "Today") }
        let before = remainder.label
        XCTAssertTrue(before.localizedCaseInsensitiveContains("over"), before)
        capture("E03-02-Original-remainder")
        setDestination(priceID, to: "Tomorrow")
        expect("Moving the five-hour task changes the projected end") { remainder.label != before }
        let apply = require(button("plan.fit.apply"))
        XCTAssertTrue(apply.label.contains("Move"), apply.label)
        capture("E03-03-Changed-remainder")
        tapInView(apply)
        let undo = require(undoButton)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Undo'")).count, 1)
        capture("E03-04-One-move-receipt")
        undo.tap()
        expect("Undo restores the over-capacity row") { !undo.exists && over.exists && over.isHittable }
        over.tap()
        require(button(priceID))
        let restored = Set(rows.allElementsBoundByIndex.map(\.identifier))
        XCTAssertEqual(restored, original)
        capture("E03-05-Every-task-restored")
        button("plan.fit.close").tap()
        app.terminate()
        launch([established, overload], plan: true)
        require(button("plan.header.makeItFit")).tap()
        require(text("Make today fit"))
        require(button(launchID))
        require(button(priceID))
        require(element("plan.fit.remainder"))
        capture("E03-06-Plan-opens-the-same-sheet")
    }

    func testE04CaptureChipsBatchAndTimedReminder() throws {
        launch([established])
        defer { app.terminate() }
        let field = openComposer()
        let call = "Call mom tomorrow 3pm remind me"
        field.typeText(call)
        let when = require(element("lifeThread.interpretation.chip.when"))
        let reminder = require(element("lifeThread.interpretation.chip.reminder"))
        XCTAssertTrue(when.label.contains("Tomorrow"), when.label)
        XCTAssertTrue(hasThreePM(when.label), when.label)
        XCTAssertTrue(reminder.label.contains("Reminder"), reminder.label)
        capture("E04-01-Parsed-date-and-reminder")
        // ValueChip deliberately combines the two touch targets for VoiceOver.
        // Touch the centre of its trailing 44-point clear button.
        when.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -22, dy: 0)).tap()
        expect("Clearing the chip preserves the exact text") { !when.exists && self.value(field) == call }
        capture("E04-02-Cleared-date-intact-words")

        // A fixed Friday becomes “Tomorrow” on Thursdays. Choose a weekday
        // far enough away to exercise the abbreviated weekday presentation.
        let due = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 3, to: Date()))
        let english = Locale(identifier: "en_US")
        let weekday = due.formatted(.dateTime.weekday(.wide).locale(english))
        let shortDay = due.formatted(.dateTime.weekday(.abbreviated).locale(english))
        replace(field, with: "Send report by \(weekday)")
        require(text("Due \(shortDay)"))
        XCTAssertFalse(when.exists, "A deadline is not a planned date")
        capture("E04-03-Deadline-only")
        replace(field, with: "Stretch every")
        let repeatGap = require(text("Repeat not set"))
        capture("E04-04-Incomplete-repeat")
        replace(field, with: "Call Tom")
        expect("The new interpretation replaces the repeat warning") {
            !repeatGap.exists && self.element("lifeThread.interpretation.accept").exists
        }
        XCTAssertFalse(when.exists, "Tom is a name")
        capture("E04-05-Name-without-a-date")

        // A typed Return intentionally sends one item. Paste the two lines
        // together to exercise ReturnKeyPolicy's independent batch path.
        clear(field)
        UIPasteboard.general.string = "Buy milk\nPay rent tomorrow"
        field.press(forDuration: 0.65)
        let paste = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == 'Paste' OR identifier == 'Paste'")
        ).firstMatch
        require(paste).tap()
        require(button("lifeThread.split")).tap()
        let add = require(button("capture.batch.add"))
        XCTAssertTrue(add.label.contains("Add 2"), add.label)
        let entries = app.textFields.matching(identifier: "capture.batch.row.text")
        XCTAssertEqual(entries.count, 2)
        XCTAssertTrue(value(entries.element(boundBy: 0)).contains("Buy milk"))
        XCTAssertTrue(value(entries.element(boundBy: 1)).contains("Pay rent"))
        capture("E04-06-Review-two-rows")
        add.tap()
        let added = require(text("Added 2 tasks"))
        let undo = require(undoButton)
        capture("E04-07-Added-two-one-undo")
        undo.tap()
        expect("The batch receipt goes away on Undo") { !added.exists && !undo.exists }

        let composer = openComposer()
        composer.typeText(call)
        require(when)
        require(reminder)
        require(button("lifeThread.composer.send")).tap()
        require(text("Call mom", prefix: "Added"))
        let facts = require(text("Tomorrow", also: "Reminder"))
        XCTAssertTrue(hasThreePM(facts.label), facts.label)
        capture("E04-08-Saved-time-and-reminder")

        // Confirm both deletions against a freshly loaded task list. The
        // independently saved reminder serves as a positive control.
        app.terminate()
        launch([], reset: false, plan: true)
        openBacklog()
        require(buttons(prefix: "plan.task.").firstMatch)
        let search = require(app.textFields["plan.backlog.search"].firstMatch)
        search.tap()
        search.typeText("Call mom")
        let callRow = require(taskNamed("Call mom"))
        for deleted in ["Buy milk", "Pay rent"] {
            replace(search, with: deleted)
            expect("Search settles for \(deleted)") {
                !callRow.exists && !self.taskNamed(deleted).exists && self.buttons(prefix: "plan.task.").count == 0
            }
        }
        capture("E04-09-Batch-removed-after-relaunch")
    }

    func testE05EditorStepsWrapAndNotePersistence() throws {
        launch([established])
        defer { app.terminate() }
        let home = require(buttons(prefix: homeTaskPrefix).firstMatch)
        let id = home.identifier
        XCTAssertNil(home.label.range(of: #"\b\d{1,2}:\d{2}\b"#, options: .regularExpression),
                     "Day-only work must not introduce midnight")
        home.tap()
        let title = require(app.textFields["task.editor.title"].firstMatch)
        let taskName = value(title)
        XCTAssertFalse(taskName.isEmpty)
        let chips = ["when", "deadline", "duration", "reminder", "repeat", "project"]
        var origins: [CGFloat] = []
        for field in chips {
            let chip = require(element("task.editor.chip." + field))
            let frame = chip.frame
            XCTAssertGreaterThanOrEqual(frame.minX, app.frame.minX - 1)
            XCTAssertLessThanOrEqual(frame.maxX, app.frame.maxX + 1, "\(field) clips at the right edge")
            origins.append(frame.midY)
        }
        if app.frame.width < 500 {
            XCTAssertGreaterThan((origins.max() ?? 0) - (origins.min() ?? 0), 24)
        }
        require(element("task.editor.more"))
        capture("E05-01-Wrapped-values-and-reminder")
        let notes = app.textFields["task.editor.notes"].firstMatch
        let note = "Call before lunch"
        replace(require(notes), with: note)
        backFromEditor()
        require(button(id)).tap()
        expect("The saved note belongs to the same task") {
            title.exists && self.value(title) == taskName && notes.exists && self.value(notes) == note
        }
        capture("E05-02-Note-after-reopen")
        clear(notes)
        backFromEditor()
        require(button(id)).tap()
        require(notes)
        XCTAssertTrue(value(notes).isEmpty || value(notes) == "Notes", "Clearing must survive a second reopen")
        let step = "Check meeting time"
        tapInView(require(button("task.editor.subtask.add")))
        let name = require(app.textFields["task.editor.subtask.name"].firstMatch)
        name.tap()
        name.typeText(step + "\n")
        require(button(step))
        capture("E05-03-Added-step")
        backFromEditor()
        require(button(id)).tap()
        require(button(step))
        XCTAssertTrue(value(notes).isEmpty || value(notes) == "Notes")
        capture("E05-04-Clear-and-step-persist")
    }

    func testE06PlanDayZoomOverlapFreeTimeAndBacklog() throws {
        launch([established, overload, "-LIFEBOARD_TEST_SEED_PLAN_OVERLAP"], plan: true)
        defer { app.terminate() }
        showCanvas()
        let header = require(element("plan.header.day"))
        XCTAssertFalse(header.label.contains("\n"))
        XCTAssertLessThanOrEqual(header.frame.height, 48)
        let scale = require(element("plan.canvas.zoom"))
        let initial = try XCTUnwrap(numbers(value(scale)).first)
        let clash = require(canvasItem("plan.canvas.overlaps", label: "Overlap:"))
        XCTAssertTrue(clash.label.contains("Overlap:"), clash.label)
        XCTAssertTrue(clash.label.contains("Draft the launch brief") && clash.label.contains("Review pricing options"))
        let a = require(canvasItem("plan.canvas.block.D1100000-0000-0000-0000-000000000001", label: "Draft the launch brief,"))
        let b = require(canvasItem("plan.canvas.block.D1100000-0000-0000-0000-000000000002", label: "Review pricing options,"))
        tapInView(clash)
        require(text("Draft the launch brief", also: "Review pricing options", prefix: "Draft the launch brief")).tap()
        expect("Both cards occupy the same time, in separate columns") {
            let first = a.frame, second = b.frame
            return first.width > 0 && second.width > 0 &&
                min(first.maxY, second.maxY) > max(first.minY, second.minY) &&
                (first.maxX <= second.minX + 1 || second.maxX <= first.minX + 1)
        }
        capture("E06-01-One-overlap-two-lanes")
        let spacing = abs(a.frame.minY - b.frame.minY)
        require(button("plan.more")).tap()
        require(button("plan.canvas.zoomOut"))
        require(button("plan.canvas.zoomIn")).tap()
        expect("Zoom changes both the level and the distance between block starts") {
            self.numbers(self.value(scale)).first == initial + 1 && abs(a.frame.minY - b.frame.minY) > spacing + 0.5
        }
        capture("E06-02-Zoomed-hour-height")
        button("plan.more").tap()
        require(button("plan.canvas.zoomOut")).tap()
        expect("Zoom out restores the original level") { self.numbers(self.value(scale)).first == initial }

        app.terminate()
        launch([established], plan: true)
        showCanvas()
        let anytime = buttons(prefix: "plan.day.anytime.")
        require(anytime.firstMatch)
        for chip in anytime.allElementsBoundByIndex {
            XCTAssertGreaterThanOrEqual(chip.frame.minX, -1)
            XCTAssertLessThanOrEqual(chip.frame.maxX, app.frame.maxX + 1)
        }
        if app.frame.width < 500 {
            XCTAssertTrue(require(button("plan.day.anytime.more")).label.contains("more anytime"))
        }
        capture("E06-03-Anytime-overflow")
        let allBlocks = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'plan.canvas.block.' OR (identifier == 'plan.day.canvas' AND label CONTAINS ' to ' AND NOT label BEGINSWITH 'Free time,')"
        ))
        let blocksBefore = allBlocks.count
        let openTime = require(app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'plan.canvas.freeWindow.' OR label BEGINSWITH 'Free time,'"
        )).firstMatch)
        tapVisibleTime(openTime, below: anytime.firstMatch)
        let range = require(element("plan.openTime.range"))
        XCTAssertGreaterThanOrEqual(numbers(range.label).count, 2, range.label)
        require(button("plan.openTime.add"))
        capture("E06-04-Preview-before-creation")
        require(button("plan.openTime.cancel")).tap()
        expect("Cancel leaves the block count unchanged") { !range.exists && allBlocks.count == blocksBefore }
        openBacklog()
        let tasks = buttons(prefix: "plan.task.")
        let firstID = require(tasks.firstMatch).identifier
        let filters = [("Context", "Personal"), ("Readiness", "Blocked"), ("Energy", "High energy"),
                       ("Duration", "Over 1 hr"), ("Project", "No project")]
        for (kind, option) in filters {
            require(button("plan.backlog.filter")).tap()
            require(button(kind)).tap()
            require(button(option)).tap()
            let remove = require(button("plan.backlog.filter.remove." + kind.lowercased()))
            XCTAssertTrue(remove.label.contains(option), remove.label)
            expect("The \(kind) filter excludes the original task") { !self.button(firstID).exists }
            capture("E06-Filter-" + kind)
            remove.tap()
            require(button(firstID))
        }
    }

    func testE07FinishFocusKeepOpenAndReturnHome() throws {
        launch([established])
        defer { app.terminate() }
        let row = require(nowTask)
        let id = row.identifier
        let originalLabel = row.label
        row.tap()
        let title = require(app.textFields["task.editor.title"].firstMatch)
        expect("The editor loads the task from Now") {
            let name = self.value(title)
            return !name.isEmpty && originalLabel.contains(name)
        }
        let name = value(title)
        // This fixture has no estimate. Give it a real one in the editor
        // so the task can compare both planned and recorded time.
        let estimate = require(element("task.editor.chip.duration"))
        estimate.tap()
        tapInView(require(button("task.editor.estimate.30")))
        expect("The editor retains the estimate") { estimate.label.contains("30 min") }
        backFromEditor()
        // An estimate can reorder Now. A matching task in Today’s list
        // alone doesn't prove that Start acts on that task.
        try showInNow(id)
        capture("E07-00-Estimated-task-in-Now")
        require(button("Start")).tap()
        let dial = require(element("focus.surface.dial"))
        require(app.staticTexts[name].firstMatch)
        let ends = require(text("ends "))
        XCTAssertTrue(ends.label.contains(":"), ends.label)
        visible(require(button("focus.surface.finish")))
        capture("E07-01-Countdown-and-task")
        let pause = require(button("focus.surface.pauseResume"))
        pause.tap()
        expect("Pause offers Resume") { pause.label.contains("Resume") }
        pause.tap()
        expect("The dial is running again") { pause.label.contains("Pause") }
        // TaskFocusTime suppresses durations under 30 seconds. Observe a real
        // running session through that threshold, without changing the clock.
        // The accessible countdown rounds to the nearest minute. It only
        // changes after half a minute, even though the digits tick each second.
        let initial = try XCTUnwrap(numbers(value(dial)).first)
        XCTAssertTrue(value(dial).contains("left"))
        RunLoop.current.run(until: Date().addingTimeInterval(31))
        expect("The timer is advancing") {
            guard let current = self.numbers(self.value(dial)).first else { return false }
            return current < initial
        }
        require(button("focus.surface.finish")).tap()
        let question = require(element("focus.finish.title"), timeout: 8)
        XCTAssertTrue(question.label.contains("?"), question.label)
        let done = require(button("focus.finish.markDone"))
        let keep = require(button("focus.finish.keepOpen"))
        visible(question)
        visible(done)
        visible(keep)
        XCTAssertTrue(done.label.contains("Mark done"))
        XCTAssertTrue(keep.label.contains("Keep it open"))
        capture("E07-02-Visible-finish-question")
        keep.tap()
        expect("Keep it open resolves the question") { !keep.exists }
        let close = button("focus.surface.close")
        if close.exists { close.tap() } else { require(button("focus.surface.done")).tap() }
        require(button("foundation.more.home"))
        XCTAssertFalse(element("plan.header").exists)
        if !button(id).exists { try showInNow(id) }
        let sameTask = require(button(id))
        XCTAssertTrue(sameTask.label.contains(name))
        capture("E07-03-Return-to-the-same-Home-task")
        sameTask.tap()
        let time = require(element("task.editor.focus-time"))
        XCTAssertTrue(time.label.contains("30 min planned") && time.label.contains("focused"), time.label)
        capture("E07-04-Planned-and-recorded-focus")
    }

    // MARK: - Journey operations

    /// During launch, accessibility can expose a row before its final layout.
    /// Confirm the target is stable and reachable, then send exactly one tap.
    private func tapSettledRitual(_ row: XCUIElement) {
        var previous: CGRect?
        expect("Ritual row stays in place and accepts a tap") {
            guard row.exists, row.isHittable else {
                previous = nil
                return false
            }
            let frame = row.frame
            defer { previous = frame }
            return frame == previous && self.app.frame.contains(frame)
        }
        visible(row)
        row.tap()
    }

    private func launch(_ arguments: [String], reset: Bool = true, plan: Bool = false) {
        continueAfterFailure = false
        app.launchArguments = [
            "-UI_TESTING", "-SKIP_ONBOARDING", "-DISABLE_CLOUD_SYNC", "-LIFEBOARD_TEST_EVA_ACTIVATION_COMPLETED",
            "-LIFEBOARD_ENABLE_LIFE_OS_FOUNDATION", "-LIFEBOARD_ENABLE_PREMIUM_IA_V5",
            "-LIFEBOARD_ENABLE_PLANNING_CORE_V1", "-LIFEBOARD_ENABLE_TRACK_FOUNDATIONS_V2",
            "-LIFEBOARD_ENABLE_LIFE_OS_UNIFIED_PRESENTATION_V2", "-LIFEBOARD_ENABLE_HOME_LOOP_SPINE_V1",
            "-LIFEBOARD_ENABLE_DAY_OPEN_COMMIT_V1", "-LIFEBOARD_ENABLE_DAY_CLOSE_V1",
            "-LIFEBOARD_ENABLE_FOCUS_EXECUTION_V2", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ] + arguments
        if reset { app.launchArguments.append("-RESET_APP_STATE") }
        if plan { app.launchArguments.append("-LIFEBOARD_INITIAL_DESTINATION=plan") }
        // UI_TESTING disables app motion. UIKit's global animation switch also
        // disables the swipe machinery on older simulator runtimes.
        app.launchEnvironment["PERFORMANCE_TEST"] = "1"
        app.launch()
        let anchor = plan ? "plan.header" : "home.header"
        let firstScreen = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier IN %@", [anchor, "onboarding.lifeweave.flow"])
        ).firstMatch
        require(firstScreen, timeout: 45)
        if firstScreen.identifier == "onboarding.lifeweave.flow" {
            app.terminate()
            app.launch()
        }
        require(element(anchor), timeout: 45)
    }

    private func setDestination(_ id: String, to destination: String) {
        let row = require(button(id))
        guard value(row) != destination else { return }
        tapInView(row)
        require(button(destination)).tap()
        expect("The destination changes to \(destination)") { self.value(row) == destination }
    }

    /// The day opens at the current hour. Its free interval can start
    /// under the drawer before breakfast or above the viewport at night.
    /// Hit the exposed part of the interval, never the overlaid drawer.
    private func tapVisibleTime(_ window: XCUIElement, below chips: XCUIElement) {
        let drawer = require(element("plan.day.unscheduled.drawer"))
        let origin = app.coordinate(withNormalizedOffset: .zero)
        for _ in 0..<12 {
            let top = chips.frame.maxY + 22
            let bottom = drawer.frame.minY - 12
            guard bottom - top > 44 else { return XCTFail("No visible timeline between the chips and drawer") }
            let viewport = CGRect(x: 0, y: top, width: app.frame.width, height: bottom - top)
            let interval = window.frame
            let visible = viewport.intersection(interval)
            if visible.height > 28, visible.width > 44 {
                origin.withOffset(CGVector(dx: visible.midX, dy: visible.midY)).tap()
                return
            }

            let later = interval.midY > viewport.midY
            let x = app.frame.midX
            let start = origin.withOffset(CGVector(dx: x, dy: later ? bottom : top))
            let end = origin.withOffset(CGVector(dx: x, dy: later ? top : bottom))
            start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.25)
        }
        XCTFail("The free interval never became reachable above the drawer")
    }

    private func showCanvas() {
        let toggle = button("plan.day.presentation.toggle")
        if !element("plan.day.canvas").exists, toggle.exists && toggle.label.contains("timeline") { toggle.tap() }
        require(element("plan.day.canvas"))
    }

    private func openBacklog() {
        require(button("plan.lens.Backlog")).tap()
        require(app.textFields["plan.backlog.search"].firstMatch)
    }

    private func backFromEditor() {
        let title = app.textFields["task.editor.title"].firstMatch
        let back = app.navigationBars.firstMatch.buttons.element(boundBy: 0)
        require(back).tap()
        expect("Back closes the editor") { !title.exists }
    }

    private func openComposer() -> XCUIElement {
        let field = app.textFields["home.lifeThread.composer"].firstMatch
        if !field.exists && element("lifeThread.composer.orb").exists { element("lifeThread.composer.orb").tap() }
        require(field).tap()
        return field
    }

    private func replace(_ field: XCUIElement, with text: String) {
        clear(field)
        field.typeText(text)
        expect("Replacement text is preserved") { self.value(field) == text }
    }

    private func clear(_ field: XCUIElement) {
        field.tap()
        let old = value(field)
        if old.isEmpty || old == field.placeholderValue { return }
        field.typeKey("a", modifierFlags: .command)
        field.typeText(XCUIKeyboardKey.delete.rawValue)
        let rest = value(field)
        // A software-only keyboard can swallow the hardware selection command.
        if !rest.isEmpty && rest != field.placeholderValue && rest != "Notes" {
            field.press(forDuration: 0.6)
            let select = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Select All'")).firstMatch
            if select.waitForExistence(timeout: 1.5) { select.tap() }
            else { field.typeKey("a", modifierFlags: .command) }
            field.typeText(XCUIKeyboardKey.delete.rawValue)
        }
        expect("The field clears") {
            let result = self.value(field)
            return result.isEmpty || result == field.placeholderValue || result == "Notes"
        }
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: - Queries and timing

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func button(_ name: String) -> XCUIElement { app.buttons[name].firstMatch }

    private var nowTask: XCUIElement {
        app.otherElements.matching(identifier: "home.hero").buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", homeTaskPrefix)
        ).firstMatch
    }

    private func showInNow(_ id: String) throws {
        if require(nowTask).identifier == id { return }
        let pager = require(button("home.now.pager"))
        let count = try XCTUnwrap(numbers(value(pager)).last)
        for _ in 1..<max(1, count) {
            let previous = nowTask.identifier
            pager.tap()
            expect("The pager advances to another Now card") {
                self.nowTask.exists && self.nowTask.identifier != previous
            }
            if nowTask.identifier == id { return }
        }
        diagnose("Edited task missing from Now")
        XCTFail("Could not find \(id) in \(count) Now cards")
    }

    private var undoButton: XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'lifeboard.receipt.undo' OR label == 'Undo'")).firstMatch
    }

    private func buttons(prefix: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    }

    // SwiftUI can propagate the timeline’s parent identifier over its cards.
    private func canvasItem(_ id: String, label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ OR (identifier == 'plan.day.canvas' AND label BEGINSWITH %@)", id, label
        )).firstMatch
    }

    private func text(_ word: String, also: String? = nil, prefix: String? = nil) -> XCUIElement {
        var parts = [NSPredicate(format: "label CONTAINS[c] %@", word)]
        if let also { parts.append(NSPredicate(format: "label CONTAINS[c] %@", also)) }
        if let prefix { parts.append(NSPredicate(format: "label BEGINSWITH[c] %@", prefix)) }
        return app.descendants(matching: .any).matching(NSCompoundPredicate(andPredicateWithSubpredicates: parts)).firstMatch
    }

    private func taskNamed(_ name: String) -> XCUIElement {
        buttons(prefix: "plan.task.").matching(NSPredicate(format: "label CONTAINS[c] %@", name)).firstMatch
    }

    private func numbers(_ label: String) -> [Int] { label.split { !$0.isNumber }.compactMap { Int($0) } }

    private func hasThreePM(_ label: String) -> Bool {
        let time = label.replacingOccurrences(of: "\u{202f}", with: " ").uppercased()
        return time.contains("3:00 PM") || time.contains("15:00")
    }

    private func value(_ item: XCUIElement) -> String { item.value as? String ?? "" }

    private func visible(_ item: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let rect = item.frame
        XCTAssertTrue(item.isHittable, "Unreachable \(item.identifier)", file: file, line: line)
        XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(rect), "Clipped \(rect)", file: file, line: line)
        let dock = button("foundation.destination.home")
        if dock.exists && dock.isHittable {
            XCTAssertLessThanOrEqual(rect.maxY, dock.frame.minY + 1, "Dock overlap", file: file, line: line)
        }
    }

    private func tapInView(_ item: XCUIElement) {
        for _ in 0..<4 {
            if item.isHittable { item.tap(); return }
            if item.frame.midY < app.frame.midY { app.swipeDown() } else { app.swipeUp() }
        }
        XCTAssertTrue(item.isHittable, "Could not reach \(item.identifier)")
        item.tap()
    }

    @discardableResult
    private func require(
        _ item: XCUIElement, timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line
    ) -> XCUIElement {
        if !item.exists && !item.waitForExistence(timeout: timeout) {
            diagnose("Missing element at line \(line)")
            XCTFail("Expected \(item)", file: file, line: line)
        }
        return item
    }

    private func expect(
        _ message: String, timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line,
        _ condition: () -> Bool
    ) {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if condition() { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.09))
        } while Date() < deadline
        diagnose("Timeout at line \(line)")
        XCTFail(message, file: file, line: line)
    }

    private func diagnose(_ title: String) {
        capture(title)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = title + " hierarchy"
        tree.lifetime = .keepAlways
        add(tree)
    }
}

import XCTest

@MainActor
final class TrackingJourneyUITests: XCTestCase {
    private let app = XCUIApplication()
    private let breakfast = "Drink water after breakfast"
    private let ringPrefix = "home.habitsToday.ring."

    func testTabletRotationKeepsTrackAndOpensAdjacentDestinations() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Requires iPad")
        let device = XCUIDevice.shared
        defer {
            device.orientation = .portrait
            app.terminate()
        }
        device.orientation = .portrait
        try launchTrack(amounts: true)
        let signal = try required(id("track.signals.add"), "Track signal controls")
        let habits = try required(ring(breakfast), "Habit before rotation")
        device.orientation = .landscapeLeft
        try eventually("Track stays visible in landscape", limit: 30) {
            self.app.frame.width > self.app.frame.height && signal.exists && habits.exists
        }
        capture("Tablet-Track")
        try tap("foundation.expanded.destination.home")
        try required(id("home.header"), "Home after rotating")
        capture("Tablet-Home")
        try tap("foundation.expanded.destination.plan")
        try required(id("plan.header"), "Plan after rotating")
        capture("Tablet-Plan")
        try tap("foundation.expanded.destination.journal")
        try tap("journal.section.Calendar")
        try required(id("journal.calendar.grid"), "Selected month")
        capture("Tablet-Calendar")
        device.orientation = .portrait
        try eventually("Calendar remains selected in portrait", limit: 30) {
            self.app.frame.width < self.app.frame.height && self.id("journal.calendar.grid").exists
        }
        capture("Tablet-Calendar-Portrait")
    }

    func testTrackSignalCanBeAddedAndInspected() throws {
        try launchTrack()
        try reveal(id("track.signals.add"), "Add signal").tap()
        try tap("track.signals.add.steps")
        try reveal(id("track.signal.steps"), "Steps").tap()
        try required(id("track.signals.pin"), "Pin to Home")
        try tap("track.signals.save")
        try required(id("track.signal.steps"), "Steps stays on Track")
    }

    func testF01() throws {
        try launchTrack(amounts: true)
        let check = ring(breakfast)
        let water = ring("Water")
        try expectValue(check, "Not done")
        for title in [breakfast, "Choose tomorrow's top priority before bed", "No phone in bed", "Water"] {
            let row = try required(habitName(title), title)
            let fact = row.label.dropFirst(title.count).trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
            XCTAssertFalse(fact.isEmpty, "\(title) is missing its fact")
            XCTAssertFalse(fact.contains(" · "), "Multiple facts under \(title): \(fact)")
        }
        try reveal(check, breakfast).tap()
        try expectValue(check, "Done")
        let undo = try required(id("lifeboard.receipt.undo"), "Undo check-in")
        // UIKit can flatten the receipt's SwiftUI container. Inspect the actual
        // text and Undo frames so a clipped message cannot pass.
        let message = try required(textContaining("\(breakfast) done · 1-day streak"), "Check-in receipt text")
        let dock = try required(id("foundation.destination.track"), "Track dock")
        let bounds = app.frame.insetBy(dx: -1, dy: -1)
        let dockTop = dock.frame.minY
        XCTAssertTrue(undo.isHittable)
        for item in [message, undo] {
            let frame = item.frame
            XCTAssertFalse(frame.isEmpty)
            XCTAssertTrue(bounds.contains(frame), "Clipped receipt content \(frame)")
            XCTAssertLessThanOrEqual(frame.maxY, dockTop + 1, "Receipt overlaps dock")
        }
        capture("F01 Check-in above dock")
        undo.tap()
        try expectValue(check, "Not done")
        try expectValue(water, "0 of 8 glasses")
        // A tap only adds one glass, so reaching eight proves the hold completed.
        try reveal(water, "Water").press(forDuration: 1.15)
        try expectValue(water, "8 of 8 glasses")
        try tap("lifeboard.receipt.undo")
        try expectValue(water, "0 of 8 glasses")
        for count in 1...8 {
            water.tap()
            try expectValue(water, "\(count) of 8 glasses")
        }
        capture("F01 Eight glasses at target")
        // A stray tap at target cannot add or undo a glass.
        water.tap()
        try tapButton("Cancel")
        try expectValue(water, "8 of 8 glasses")
        water.tap()
        try tapButton("Change to 7")
        try expectValue(water, "7 of 8 glasses")
        XCTAssertFalse(textContaining("9 of 8").exists)
    }

    func testF02() throws {
        try launchTrack(board: true)
        for (key, title) in [("day", "Day"), ("week", "Week"), ("graph", "Graph")] {
            let lens = try required(id("habitBoard.lens.\(key)"), title)
            XCTAssertEqual(lens.label, title)
            XCTAssertTrue(app.frame.contains(lens.frame), title)
        }
        try tap("habitBoard.lens.week")
        let range = try required(id("habitBoard.rangeTitle"), "Week range")
        let current = range.label
        XCTAssertNil(current.range(of: #"\b[12]\d{3}\b"#, options: .regularExpression))
        let score = try required(textContaining("due days"), "Weekly score")
        XCTAssertNotNil(score.label.range(of: #"\d+ of [1-9]\d* due days"#, options: .regularExpression))
        let row = try required(prefixed("habitBoard.row.").firstMatch, "First habit")
        let suffix = String(row.identifier.dropFirst("habitBoard.row.".count))
        let headers = prefixed("habitBoard.dayHeader.").allElementsBoundByIndex
        let cells = prefixed("habitBoard.cell.\(suffix).").allElementsBoundByIndex.sorted { $0.identifier < $1.identifier }
        XCTAssertEqual(headers.count, 7)
        XCTAssertEqual(cells.count, 7)
        let screen = app.frame
        for item in headers + cells + [row] {
            let bounds = item.frame
            XCTAssertGreaterThan(bounds.width, 0)
            XCTAssertGreaterThanOrEqual(bounds.minX, screen.minX - 1)
            XCTAssertLessThanOrEqual(bounds.maxX, screen.maxX + 1)
        }
        for past in cells.dropLast() {
            XCTAssertEqual(past.value as? String, "Not started yet", past.label)
        }
        XCTAssertEqual(cells.last?.value as? String, "Open today")
        capture("F02 Full seven-day board")
        try tap("habitBoard.window.previous")
        try eventually("Previous week") { range.label != current }
        try tap("habitBoard.window.next")
        try eventually("Return to this week") { range.label == current }
        try reveal(textContaining("Darker means a longer streak"), "Streak legend")
        for title in ["Done", "Small", "Covered", "Day off", "Open today", "Not logged"] {
            XCTAssertTrue(textContaining(title).exists, "Missing legend entry \(title)")
        }
        capture("F02 Legend words")
    }

    func testF03() throws {
        try launchTrack()
        let create = try required(id("track.habits.new"), "New habit on Track")
        try eventually("Track finished loading the empty habit card") {
            self.id("track.habits.empty").exists && create.isHittable && self.app.frame.contains(create.frame)
        }
        create.tap()
        let name = try required(self.app.textFields["addHabit.nameField"], "Name")
        XCTAssertGreaterThan(prefixed("addHabit.template.").count, 1)
        XCTAssertTrue(app.staticTexts["How often"].exists)
        for option in ["Every day", "Some days", "A week", "A month", "Every few days"] {
            XCTAssertTrue(button(option).exists, option)
        }
        try reveal(button("A week"), "Weekly frequency").tap()
        let count = try required(id("addHabit.frequency.count"), "Weekly count")
        XCTAssertTrue(count.label.contains("3") || (count.value as? String) == "3" || textContaining("3 a week").exists)
        // A binary habit has no smaller amount. Show the switch with a timed
        // target, then return to a simple weekly Walk.
        try tap("addHabit.amount")
        try tapButton("Time")
        try reveal(id("addHabit.small"), "Small version")
        capture("F03 Small version for a timed habit")
        try tap("addHabit.amount")
        try tapButton("Just done")
        try tap("addHabit.reminder")
        try required(id("addHabit.reminder.time"), "Reminder clock")
        try tap("addHabit.more")
        try reveal(id("addHabit.daysOff"), "Days off")
        capture("F03 Weekly habit options")
        try reveal(name, "Habit name", towardTop: true).tap()
        name.typeText("Walk")
        try tap("addHabit.createButton")
        let permission = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.matching(
            NSPredicate(format: "label IN %@", ["Don’t Allow", "Don't Allow"])
        ).firstMatch
        if permission.waitForExistence(timeout: 2) { permission.tap() }
        try required(ring("Walk"), "Saved Walk")
        let walk = try loadedHabitName("Walk")
        XCTAssertTrue(walk.label.contains("0 of 3 this week"), walk.label)
        capture("F03 Walk saved with weekly progress")
    }

    func testF04() throws {
        try launchTrack(amounts: true)
        try openWaterHabit()
        let streak = try required(id("habitDetail.streak"), "Streak summary")
        XCTAssertTrue(streak.label.localizedCaseInsensitiveContains("streak"))
        streak.tap()
        try required(textContaining("How streaks work"), "Streak explanation")
        try required(textContaining("Open today"), "Today’s mark in the legend")
        let rules = [
            "Done and small days count. Days off are skipped.",
            "2 covers fill gaps. 7 days shown up earn one back.",
            "Back within 7 days, 2 in a row, reconnects a streak."
        ]
        for line in rules { try required(app.staticTexts[line], line) }
        try reveal(app.staticTexts[rules[2]], "Third streak rule")
        capture("F04 Rules and legend")
        try tap("habit.streak.close")
        let month = try reveal(id("habitDetail.month"), "Month title")
        let thisMonth = month.label
        try tap("habitDetail.month.previous")
        try eventually("Previous month") { month.label != thisMonth }
        let past = prefixed("habitDetail.cell.").matching(NSPredicate(format: "enabled == true")).firstMatch
        try reveal(past, "Past day").tap()
        try required(button("Not done"), "Past day menu")
        for option in ["Done", "Small", "Skipped", "Not done"] {
            XCTAssertTrue(button(option).exists, option)
        }
        capture("F04 Past day options")
        button("Not done").tap()
        try tap("habitDetail.month.next")
        try eventually("Current month") { month.label == thisMonth }
        try tap("habitDetail.detailsDisclosure")
        let reminder = try reveal(id("habitDetail.reminder"), "Reminder switch")
        let captureButton = try required(id("folio.dock.capture"), "Compact capture button")
        let dock = try required(id("LifeBoardCompactChrome"), "Bottom dock")
        XCTAssertTrue(captureButton.isHittable && dock.frame.contains(captureButton.frame))
        XCTAssertLessThanOrEqual(reminder.frame.maxY, dock.frame.minY, "Reminder must sit above Add")
        reminder.tap()
        let clock = try required(id("habitDetail.reminder.time"), "Single reminder time")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "habitDetail.reminder.time").count, 1)
        XCTAssertFalse(clock.label.contains("—") || textContaining("–—").exists)
        capture("F04 Single reminder")

        // Undo belongs to the detail page. Test it there, then repeat the pause
        // to verify the other destinations after leaving the page.
        try pauseWater()
        try tap("lifeboard.receipt.undo")
        try eventually("Pause undone") { self.id("habitDetail.pause").label.contains("Pause habit") }
        try back()
        try reveal(ring("Water"), "Water restored")
        capture("F04 Restored on Today")
        try openWaterHabit()
        try pauseWater()
        try back()
        try required(ring(breakfast), "Other habits remain")
        try eventually("Paused Water leaves Today") { !self.ring("Water").exists }
        capture("F04 Today without paused Water")
        try tap("home.habitsToday.board")
        try required(id("habitBoard.view"), "All habits")
        let paused = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Paused")).firstMatch
        try reveal(paused, "All habits paused section")
        if (paused.value as? String) != "expanded" { paused.tap() }
        let pausedWater = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Water")).firstMatch
        try reveal(pausedWater, "Water reachable in paused section")
        capture("F04 Paused Water in All habits")
        pausedWater.tap()
        try required(id("habitDetail.hero.ring"), "Reopened paused Water")
        try reveal(id("habitDetail.pause"), "Resume paused Water")
        try eventually("Water can be resumed") { self.id("habitDetail.pause").label.contains("Resume habit") }
    }

    func testF05() throws {
        try launchTrack()
        try tap("track.lens.areas")
        try required(id("track.areas"), "Areas grid")
        XCTAssertFalse(id("home.habitsToday").exists)
        XCTAssertFalse(id("track.today.care").exists)
        XCTAssertFalse(prefixed(ringPrefix).firstMatch.exists)
        // The third group is lazily created below the fold. Traverse all groups
        // in display order before returning to the top for the first log.
        let tileIDs = [
            "track.hydration", "track.areas.nutrition", "track.areas.fasting", "track.areas.sleep",
            "track.areas.mood", "track.areas.wellness", "track.module.behavior", "track.areas.health",
            "track.habits", "track.habits.resilience", "track.areas.routines", "track.areas.goals",
            "track.areas.notes", "track.areas.lifeMoments", "track.areas.starterPacks"
        ]
        capture("F05 Areas grid")
        for key in tileIDs {
            let tile = try reveal(id(key), key)
            let label = tile.label
            XCTAssertFalse(label.isEmpty, key)
            XCTAssertFalse(label.contains("—"), label)
            XCTAssertNil(label.range(of: #"(?<!\d)0%"#, options: .regularExpression), label)
            XCTAssertLessThanOrEqual(label.components(separatedBy: " · ").count, 2, label)
        }
        capture("F05 Areas lower tiles")
        try reveal(id("track.hydration"), "Water tile", towardTop: true).tap()
        try required(id("track.water.close"), "Water sheet")
        let first = try required(id("track.water.add.0"), "Repeat amount")
        XCTAssertNotNil(first.label.range(of: #"^Add \d+([.,]\d+)?\s*(mL|ml|oz|fl oz)"#, options: .regularExpression), first.label)
        let amount = String(first.label.dropFirst("Add ".count))
        let receipt = textContaining("Added \(amount) of water")
        first.tap()
        try required(receipt, "Water receipt with exact amount")
        XCTAssertTrue(first.isHittable, "Water sheet should remain open")
        XCTAssertTrue(id("lifeboard.receipt.undo").isHittable)
        try required(textContaining("Delete \(amount) at "), "Water log entry")
        capture("F05 Water logged")
        try tap("lifeboard.receipt.undo")
        try eventually("Water log undone") { !receipt.exists && !self.textContaining("Delete \(amount) at ").exists }
        try tap("track.water.close")

        try tap("track.areas.mood")
        try tap("track.mood.checkIns.log")
        try required(id("journal.mood.slider"), "Mood picker")
        try reveal(textContaining("More feelings"), "More feelings").tap()
        let mood = try reveal(id("journal.today.mood.tired"), "Tired")
        let moodName = mood.label
        mood.tap()
        try tap("journal.mood.review")
        XCTAssertFalse(id("track.mood.receipt").exists)
        try tap("journal.mood.save")
        try required(textContaining("\(moodName) · "), "Saved mood and time")
        try required(id("lifeboard.receipt.undo"), "Mood Undo")
        let energy = try required(button("Add energy"), "Energy follow-up")
        XCTAssertTrue(energy.isHittable)
        capture("F05 Saved mood and energy follow-up")
        try tap("track.mood.checkIns.close")

        try reveal(id("track.areas.goals"), "Goals tile").tap()
        try tap("goals.add")
        try enter("Read books", in: "track.goal.title")
        try enter("12", in: "track.goal.target")
        // The decimal keyboard covers More on a compact sheet.
        if app.keyboards.firstMatch.exists {
            try tapButton("Done")
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        }
        // Count goals offer +1. An amount goal exposes Set progress.
        try tap("track.goal.more")
        try reveal(button("Amount"), "Amount goal").tap()
        try tap("track.goal.commit")
        let goal = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Read books")).firstMatch
        try required(goal, "Saved goal")
        try reveal(goal, "Read books").tap()
        try required(id("goal.fact"), "Saved goal detail")
        let progress = try reveal(button("Set progress"), "Set progress")
        XCTAssertTrue(progress.isEnabled)
        XCTAssertFalse(textContaining("0% · confidence 0%").exists)
        XCTAssertFalse(textContaining("confidence 0%").exists)
        capture("F05 Set progress")
        try back()
        try required(id("goals.add"), "Goals list")
        try back()
        try reveal(id("track.areas.wellness"), "Weight tile", towardTop: true).tap()
        try tap("wellness.hero.action")
        let input = try required(app.textFields["wellness.capture.value"], "First weight")
        XCTAssertNil((input.value as? String ?? "").rangeOfCharacter(from: .decimalDigits))
        let save = try required(button("Save"), "Save first weight")
        XCTAssertFalse(save.isEnabled)
        capture("F05 Empty first weight")
    }

    func testF06() throws {
        try launchTrack()
        try tap("track.lens.areas")
        try tap("track.areas.routines")
        let daypart: String
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: daypart = "Morning"
        case 12..<17: daypart = "Afternoon"
        case 17..<21: daypart = "Evening"
        default: daypart = "Night"
        }
        try addRoutine("Work start", daypart: daypart)
        try addRoutine(daypart == "Evening" ? "Morning" : "Evening")
        try addRoutine("Workout")
        for (key, title) in [("now", "Now"), ("later", "Later"), ("anyTime", "Any time")] {
            let group = try reveal(id("routines.group.\(key)"), title)
            XCTAssertEqual(group.label, title)
        }
        let play = button("Start Work start")
        try reveal(play, "Work start play", towardTop: true)
        let suffix = play.identifier.dropFirst("track.routine.start.".count)
        let row = try required(id("track.routine.\(suffix)"), "Work start row")
        XCTAssertTrue(row.label.contains("Work start"))
        capture("F06 Grouped library")
        row.tap()
        try required(id("routine.primaryAction"), "Routine detail")
        XCTAssertTrue(textContaining("Clear your desk").exists)
        try back()
        try reveal(play, "Start Work start").tap()
        let header = id("track.routine.header")
        let full = id("track.routine.start.full")
        try eventually("Routine length or first step") { header.exists || full.exists }
        if full.exists { full.tap() }
        try required(header, "Routine player")
        let step = try required(id("track.routine.step"), "Step")
        XCTAssertTrue(step.label.contains("Clear your desk"), step.label)
        let before = header.label
        XCTAssertTrue(before.contains("1 of 3") && before.contains("Ends "), before)
        for key in ["done", "skip", "addMinute", "end"] {
            let control = try required(id("track.routine.\(key)"), key)
            XCTAssertTrue(control.isHittable && app.frame.contains(control.frame), key)
        }
        capture("F06 Timed step")
        try tap("track.routine.addMinute")
        try eventually("Added minute changes expected finish") { header.label != before && header.label.contains("Ends ") }
        try tap("track.routine.end")
        try required(button("End routine"), "Confirm ending")
        capture("F06 End requires confirmation")
        // A compact system confirmation can use tap-outside to cancel.
        if button("Keep going").exists {
            button("Keep going").tap()
        } else if button("Cancel").exists {
            button("Cancel").tap()
        } else {
            let endFrame = button("End routine").frame
            let y: CGFloat = endFrame.midY < app.frame.midY ? 0.82 : 0.18
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: y)).tap()
        }
        try eventually("Cancel keeps the current step") {
            !self.button("End routine").exists && header.exists && header.label.contains("1 of 3")
        }
        try tap("track.routine.skip")
        try eventually("Untimed check-in") { header.label.contains("2 of 3") }
        XCTAssertTrue(step.label.contains("Set today"), step.label)
        XCTAssertFalse(id("track.routine.skip").exists)
        XCTAssertFalse(id("track.routine.addMinute").exists)
        capture("F06 Required untimed step")
        XCTAssertFalse(id("track.routine.done").isEnabled)
        let answer = try required(id("track.routine.answer"), "Required answer")
        try reveal(answer, "Required answer").tap()
        answer.typeText("Write the brief")
        try eventually("Answer enables Finish step") { self.id("track.routine.done").isEnabled }
        try tap("track.routine.done")
        try eventually("Last step") { header.label.contains("3 of 3") }
        XCTAssertTrue(step.label.contains("Start focus"))
        try tap("track.routine.done")
        try required(textContaining("Routine done · "), "Completed run receipt")
        try required(textContaining("2 done, 1 skipped"), "Finished steps and skipped count")
        try eventually("Completed routine is no longer due") { !self.id("routines.group.now").exists && play.exists }
        XCTAssertTrue(id("routines.group.later").exists)
        capture("F06 Completed routine no longer due")
    }
}

private extension TrackingJourneyUITests {
    func launchTrack(amounts: Bool = false, board: Bool = false) throws {
        app.launchArguments = [
            "-RESET_APP_STATE", "-UI_TESTING", "-DISABLE_ANIMATIONS", "-SKIP_ONBOARDING",
            "-DISABLE_CLOUD_SYNC", "-DISABLE_LLM", "-LIFEBOARD_TEST_SEED_ESTABLISHED_WORKSPACE",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        if amounts || board { app.launchArguments.append("-LIFEBOARD_TEST_SEED_HABIT_BOARD_WORKSPACE") }
        if amounts { app.launchArguments.append("-LIFEBOARD_TEST_SEED_HABIT_AMOUNTS") }
        app.launchArguments.append(board ? "-LIFEBOARD_TEST_DEEP_LINK:lifeboard://habits" : "-LIFEBOARD_INITIAL_DESTINATION=track")
        app.launch()
        let root = id(board ? "habitBoard.view" : "track.lens.areas")
        if !root.waitForExistence(timeout: 45) {
            capture("Track cold launch failed")
            throw TrackingJourneyFailure(reason: "Missing Track root after 45 seconds")
        }
    }

    func id(_ key: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: key).firstMatch
    }

    func prefixed(_ prefix: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    }

    func textContaining(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func button(_ title: String) -> XCUIElement { app.buttons[title].firstMatch }

    func ring(_ title: String) -> XCUIElement {
        prefixed(ringPrefix).matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    func habitName(_ title: String) -> XCUIElement {
        id("home.habitsToday.row").buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@ AND NOT (identifier BEGINSWITH %@)", title, ringPrefix
        )).firstMatch
    }

    func eventually(_ reason: String, limit: TimeInterval = 5, _ check: () -> Bool) throws {
        let deadline = Date().addingTimeInterval(limit)
        repeat {
            if check() { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        } while Date() < deadline
        capture("Missing \(reason)")
        let hierarchy = XCTAttachment(string: app.debugDescription)
        hierarchy.name = "Missing \(reason) hierarchy"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        throw TrackingJourneyFailure(reason: reason)
    }

    @discardableResult
    func required(_ element: XCUIElement, _ reason: String) throws -> XCUIElement {
        try eventually(reason) { element.exists }
        return element
    }

    func expectValue(_ element: XCUIElement, _ value: String) throws {
        try eventually("Expected \(value)") { element.exists && element.value as? String == value }
    }

    @discardableResult
    func reveal(_ element: XCUIElement, _ name: String, towardTop: Bool = false) throws -> XCUIElement {
        for _ in 0..<6 {
            if element.exists && element.isHittable { return element }
            let up = element.exists ? element.frame.midY < app.frame.midY : towardTop
            if up { app.swipeDown(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
        }
        try eventually("\(name) on screen") { element.exists && element.isHittable }
        return element
    }

    func tap(_ key: String) throws {
        let element = try required(id(key), key)
        try reveal(element, key).tap()
    }

    func tapButton(_ name: String) throws {
        try required(button(name), name).tap()
    }

    func enter(_ text: String, in key: String) throws {
        let field = try required(app.textFields[key], key)
        try reveal(field, key).tap()
        field.typeText(text)
    }

    func back() throws {
        try required(app.navigationBars.buttons.firstMatch, "Back").tap()
    }

    // The ring and its adjacent name can appear in separate accessibility
    // snapshots. Swiping before the name arrives scrolls the row behind the header.
    func loadedHabitName(_ title: String) throws -> XCUIElement {
        let name = try required(habitName(title), "\(title) habit name")
        return try reveal(name, "\(title) habit name")
    }

    func openWaterHabit() throws {
        let progress = ring("Water")
        try expectValue(progress, "0 of 8 glasses")
        let name = try loadedHabitName("Water")
        // The shortcut above the habit list also says Water. Verify the name
        // we tap actually sits beside the seeded habit ring.
        XCTAssertLessThan(abs(name.frame.midY - progress.frame.midY), 24)
        name.tap()
        try expectValue(id("habitDetail.hero.ring"), "0 of 8 glasses")
    }

    func pauseWater() throws {
        try reveal(id("habitDetail.pause"), "Pause Water").tap()
        try required(button("This habit"), "Pause options")
        for option in ["This habit", "All habits", "For a week", "Until a date", "Until I resume"] {
            XCTAssertTrue(button(option).exists, option)
        }
        try tapButton("This habit")
        try tapButton("For a week")
        let resumes = try required(id("habit.pause.resumes"), "Return date for a one-week pause")
        XCTAssertTrue(resumes.label.hasPrefix("Resumes "))
        let day = String(resumes.label.dropFirst("Resumes ".count))
        XCTAssertFalse(day.isEmpty)
        capture("F04 One week pause")
        try tap("habit.pause.commit")
        try required(textContaining("Water paused until \(day)"), "One-week pause receipt with the same return date")
        try required(id("lifeboard.receipt.undo"), "Undo pause")
        try eventually("Pause saved") { self.id("habitDetail.pause").label.contains("Resume habit") }
        capture("F04 Pause receipt")
    }

    func addRoutine(_ name: String, daypart: String? = nil) throws {
        try tapButton("Add routine")
        try tap("track.routine.template")
        try tapButton(name)
        if let daypart {
            try reveal(id("routine.daypart"), "Time of day").tap()
            try tapButton(daypart)
        }
        try tap("track.routine.commit")
        try required(button("Start \(name)"), "Saved \(name)")
    }

    func capture(_ name: String) {
        let item = XCTAttachment(screenshot: app.screenshot())
        item.name = name
        item.lifetime = .keepAlways
        add(item)
    }
}

private struct TrackingJourneyFailure: Error, CustomStringConvertible {
    let reason: String
    var description: String { "Tracking journey failed: \(reason)" }
}

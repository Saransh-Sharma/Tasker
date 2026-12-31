import XCTest
@testable import LifeBoard

/// The planned day, the deadline and the reminder on the task page.
final class TaskEditorChipTests: XCTestCase {
    private let calendar = Calendar.current
    /// 9:00 AM today, so no case crosses midnight.
    private var now: Date { time(9) }

    /// A task saved with only a due day is stored with a start at that same
    /// midnight. It read "Today 12:00 AM".
    func testDayOnlyTaskShowsNoClockTime() {
        for (offset, name) in [(0, "Today"), (1, "Tomorrow"), (3, day(3).formatted(.dateTime.weekday(.abbreviated)))] {
            var draft = makeDraft()
            draft.scheduledStartAt = day(offset)
            draft.dueDate = day(offset)
            XCTAssertEqual(value("When", draft), name)
            XCTAssertNil(TaskEditorSchedule.timedStart(of: draft))

            // Changing or clearing the deadline must not turn the day into midnight.
            XCTAssertEqual(value("When", TaskEditorSchedule.settingDeadline(day(6), on: draft)), name)
            XCTAssertEqual(value("When", TaskEditorSchedule.settingDeadline(nil, on: draft)), name)
        }

        var planned = makeDraft()
        planned.planning.planningDay = PlanningDay(date: day(1))
        XCTAssertEqual(value("When", planned), "Tomorrow")
        XCTAssertNil(value("Deadline", planned), "A planned day is not a deadline")
    }

    func testATimedTaskNamesItsDayAndTime() throws {
        let draft = TaskEditorSchedule.setting(.timed(time(15, on: 1)), on: makeDraft(), now: now)
        let text = try XCTUnwrap(value("When", draft))
        XCTAssertTrue(text.hasPrefix("Tomorrow "))
        XCTAssertGreaterThan(text.count, "Tomorrow ".count)
        XCTAssertNil(draft.dueDate)
    }

    func testDayAndDeadlineAreSeparate() {
        var draft = TaskEditorSchedule.setting(.day(day(1)), on: makeDraft(), now: now)
        draft = TaskEditorSchedule.settingDeadline(day(4), on: draft)
        XCTAssertEqual(value("When", draft), "Tomorrow")
        XCTAssertEqual(value("Deadline", draft), "Due \(day(4).formatted(.dateTime.weekday(.abbreviated)))")

        let anytime = TaskEditorSchedule.setting(.anytime, on: draft, now: now)
        XCTAssertNil(value("When", anytime))
        XCTAssertEqual(anytime.dueDate, day(4))
    }

    func testAReminderSetFromATimeFollowsIt() {
        var draft = TaskEditorSchedule.setting(.timed(time(15, on: 1)), on: makeDraft(), now: now)
        draft = TaskEditorSchedule.settingReminder(.tenMinutesBefore, on: draft, now: now)
        XCTAssertEqual(draft.alertReminderTime, time(15, on: 1).addingTimeInterval(-600))

        draft = TaskEditorSchedule.settingDay(day(2), on: draft, now: now)
        XCTAssertEqual(draft.scheduledStartAt, time(15, on: 2), "Another day keeps the time of day")
        XCTAssertEqual(draft.alertReminderTime, time(15, on: 2).addingTimeInterval(-600))
        XCTAssertEqual(value("Reminder", draft)?.hasPrefix("Reminder "), true)

        // A reminder at a time of its own stays where it was put.
        draft.alertReminderTime = time(8, on: 1)
        XCTAssertEqual(TaskEditorSchedule.settingDay(day(3), on: draft, now: now).alertReminderTime, time(8, on: 1))
    }

    func testDurationMovesTheEndOfATimedTask() {
        let timed = TaskEditorSchedule.setting(.timed(time(15, on: 1)), on: makeDraft(), now: now)
        let longer = TaskEditorSchedule.settingDuration(90 * 60, on: timed)
        XCTAssertEqual(longer.scheduledEndAt, time(15, on: 1).addingTimeInterval(90 * 60))
        XCTAssertNil(TaskEditorSchedule.settingDuration(90 * 60, on: makeDraft()).scheduledEndAt)
    }

    func testFocusedTimeShowsBesideThePlannedDuration() {
        var draft = makeDraft()
        draft.estimatedDuration = 25 * 60
        XCTAssertNil(TaskEditorChipCopy.focusLine(for: draft), "The chip alone says the planned duration")
        XCTAssertEqual(value("Duration", draft), "25 min")

        draft.actualDuration = 40 * 60
        XCTAssertEqual(TaskEditorChipCopy.focusLine(for: draft), "25 min planned · 40 min focused")
    }

    func testReminderAndDeadlineAreAlwaysInTheRow() {
        XCTAssertEqual(TaskEditorChipCopy.fields, ["When", "Deadline", "Duration", "Reminder", "Repeat", "Project"])
    }

    // MARK: Helpers

    private func makeDraft() -> TaskEditorDraft {
        let id = UUID()
        return TaskEditorDraft(task: TaskDefinition(id: id, title: "Pay rent"), planning: PlanningTaskMetadata(taskID: id))
    }

    private func value(_ field: String, _ draft: TaskEditorDraft) -> String? {
        TaskEditorChipCopy.value(for: field, draft: draft, projectName: nil, tagNames: [], calendar: calendar, now: now)
    }

    private func day(_ offset: Int) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: Date())!)
    }

    private func time(_ hour: Int, on offset: Int = 0) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day(offset))!
    }
}

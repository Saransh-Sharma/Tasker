import Foundation
import LifeBoardDomain

/// What Eva's empty chat can truthfully say about today: one line, and up to
/// three openers that name the person's own records. Nothing to say is an
/// empty value, and the screen then shows nothing.
struct EvaEmptyStateFacts: Equatable {
    static let maxChips = 3
    static let empty = EvaEmptyStateFacts(line: nil, chips: [])

    let line: String?
    let chips: [EvaHomePromptChip]

    static func make(
        tasks: [TaskDefinition],
        events: [TaskerCalendarEventSnapshot],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> EvaEmptyStateFacts {
        let startOfToday = calendar.startOfDay(for: now)
        let open = tasks.filter { $0.isComplete == false && $0.habitDefinitionID == nil }
        let today = open
            .filter { task in
                guard let day = task.scheduledStartAt ?? task.dueDate else { return false }
                return calendar.isDate(day, inSameDayAs: now)
            }
            .sorted { goesFirst($0, $1, calendar: calendar) }
        let earlierCount = open.filter { task in
            guard let day = task.scheduledStartAt ?? task.dueDate else { return false }
            return day < startOfToday
        }.count
        let nextEvent = events
            .filter { event in
                event.isAllDay == false && event.startDate > now && calendar.isDate(event.startDate, inSameDayAs: now)
            }
            .min { $0.startDate < $1.startDate }
        let eventTime = nextEvent.map { clock($0.startDate, calendar: calendar) }

        var facts: [String] = []
        if today.isEmpty == false {
            facts.append(today.count == 1 ? String(localized: "1 task left") : String(localized: "\(today.count) tasks left"))
        }
        if let eventTime { facts.append(String(localized: "next event \(eventTime)")) }
        // The line opens with whichever fact is there.
        let line = facts.isEmpty ? nil : capitalizingFirstLetter(facts.joined(separator: " · "))

        var chips: [EvaHomePromptChip] = []
        if let eventTime {
            chips.append(chip(
                id: "facts_next_event",
                icon: "calendar",
                title: String(localized: "Plan around the \(eventTime) event"),
                // No clock time: the planner reads "2:00 PM event" as a task to add.
                submissionText: "Plan today around my next calendar event."
            ))
        }
        if let first = today.first {
            chips.append(chip(
                id: "facts_first_task",
                icon: "arrow.right.circle",
                title: String(localized: "Start with “\(first.title)”"),
                submissionText: startPrompt(for: first.title)
            ))
        }
        if earlierCount > 0 {
            chips.append(chip(
                id: "facts_earlier_tasks",
                icon: "calendar.badge.clock",
                title: earlierCount == 1
                    ? String(localized: "Move 1 task from earlier")
                    : String(localized: "Move \(earlierCount) tasks from earlier"),
                // "Past due" is how the planner finds earlier days; it proposes, never applies.
                submissionText: "Move my past due tasks to today"
            ))
        }
        return EvaEmptyStateFacts(line: line, chips: chips)
    }

    /// The day's own openers first, then any that onboarding staged.
    func openers(filledWith staged: [EvaStarterPrompt]) -> [EvaHomePromptChip] {
        let extra = staged.map { EvaHomePromptChip(id: $0.id, icon: "arrow.turn.down.right", prompt: $0) }
        return Array((chips + extra).prefix(Self.maxChips))
    }

    static func clock(_ date: Date, calendar: Calendar) -> String {
        date.formatted(Date.FormatStyle(
            date: .omitted, time: .shortened,
            locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone
        ))
    }

    /// Timed work in clock order, then the rest by priority.
    private static func goesFirst(_ lhs: TaskDefinition, _ rhs: TaskDefinition, calendar: Calendar) -> Bool {
        func start(_ task: TaskDefinition) -> Date {
            guard let start = task.scheduledStartAt,
                  TaskScheduleNormalizer.isDateOnly(start, calendar: calendar) == false else { return .distantFuture }
            return start
        }
        if start(lhs) != start(rhs) { return start(lhs) < start(rhs) }
        if lhs.priority.scorePoints != rhs.priority.scorePoints {
            return lhs.priority.scorePoints > rhs.priority.scorePoints
        }
        return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
    }

    /// A title such as "Move boxes at 3 PM" would read as an order to change
    /// something, so that task is asked about without its name.
    private static func startPrompt(for title: String) -> String {
        let named = "Help me start with “\(title)”."
        return EvaTurnRouter.route(for: named) == .chatAnswer ? named : "What should I focus on first today?"
    }

    private static func capitalizingFirstLetter(_ text: String) -> String {
        text.prefix(1).localizedUppercase + text.dropFirst()
    }

    private static func chip(id: String, icon: String, title: String, submissionText: String) -> EvaHomePromptChip {
        EvaHomePromptChip(id: id, icon: icon, prompt: EvaStarterPrompt(
            id: id, title: title, submissionText: submissionText, style: .naturalLanguage, isRecommended: false
        ))
    }
}

/// Reads today's open tasks and the calendars the person chose for Eva.
enum EvaEmptyStateFactsLoader {
    static func load(now: Date = Date(), calendar: Calendar = .current) async -> EvaEmptyStateFacts {
        async let tasks = openTasks(now: now, calendar: calendar)
        async let events = EvaTurnContextAssembler.calendarProjection(now: now).events
        return await EvaEmptyStateFacts.make(tasks: tasks, events: events, now: now, calendar: calendar)
    }

    private static func openTasks(now: Date, calendar: Calendar) async -> [TaskDefinition] {
        guard let repository = LLMContextRepositoryFactory.taskReadModelRepository,
              let endOfToday = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return [] }
        let query = TaskReadQuery(
            includeCompleted: false,
            dueDateEnd: endOfToday,
            sortBy: .dueDateAscending,
            limit: 512
        )
        return await withCheckedContinuation { continuation in
            repository.fetchTasks(query: query) { result in
                continuation.resume(returning: (try? result.get())?.tasks ?? [])
            }
        }
    }
}

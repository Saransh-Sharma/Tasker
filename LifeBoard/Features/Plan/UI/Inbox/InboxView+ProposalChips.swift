import SwiftUI

/// The day to do a capture and the day it is due, in the composer's chip words.
/// Both show whenever both will be saved.
struct InboxDateFacts: Equatable {
    let planned: String?
    let due: String?

    /// `isAllDay` describes the planned day, or the deadline when it is alone.
    init(planned: Date?, due: Date?, isAllDay: Bool, now: Date = Date(), calendar: Calendar = .current) {
        self.planned = planned.map {
            InterpretationChip.whenLabel($0, isAllDay: isAllDay, now: now, calendar: calendar)
        }
        self.due = due.map { due in
            let isDayOnly = calendar.startOfDay(for: due) == due || (planned == nil && isAllDay)
            return InterpretationChip.deadlineLabel(due, isAllDay: isDayOnly, now: now, calendar: calendar)
        }
    }

    init(_ parsed: ParsedCapture, now: Date = Date(), calendar: Calendar = .current) {
        self.init(planned: parsed.plannedDay, due: parsed.deadline, isAllDay: parsed.isAllDay, now: now, calendar: calendar)
    }

    /// A saved task. Midnight is how a day without a time is stored, and a
    /// deadline on that same day is the same fact, as `RowFact` reads both.
    init(existing task: InboxMergeDestinationSnapshot, now: Date = Date(), calendar: Calendar = .current) {
        let isDay = task.plannedDate.map { TaskScheduleNormalizer.isDateOnly($0, calendar: calendar) } ?? false
        self.init(
            planned: task.plannedDate,
            due: isDay && task.dueDate == task.plannedDate ? nil : task.dueDate,
            isAllDay: task.isAllDay || isDay,
            now: now,
            calendar: calendar
        )
    }

    /// "Tomorrow · Due Fri", or nil without a date.
    var text: String? {
        let facts = [planned, due].compactMap { $0 }
        return facts.isEmpty ? nil : facts.joined(separator: RowFact.separator)
    }
}

extension InboxView {
    /// The title as it would be filed: the parser strips the date phrase, so
    /// showing the raw text next to a date chip would misrepresent what filing
    /// this capture actually produces.
    func proposalTitle(for item: InboxItem) -> String {
        store.reviewDraft(for: item)?.title ?? item.title
    }

    /// Shown, never applied.
    ///
    /// The parser rewrites the title and assigns a date; before this the drain
    /// committed both silently, so a capture could acquire a due date the user
    /// never saw. These chips are the review step that makes the proposal
    /// visible and disagreeable-with.
    func reviewChips(for parsed: ParsedCapture) -> some View {
        // Two rows rather than one: scheduling on top, classification beneath.
        // A single HStack of up to six chips truncates at accessibility text
        // sizes, and DESIGN.md's rule is to stack metadata before truncating
        // content that carries meaning.
        let dates = InboxDateFacts(parsed)
        return VStack(alignment: .leading, spacing: 4) {
            OptionFlow(spacing: 8) {
                if let planned = dates.planned { chip(planned, symbol: "calendar") }
                if let due = dates.due { chip(due, symbol: "calendar.badge.exclamationmark") }
                if let duration = parsed.duration {
                    chip(Self.durationLabel(duration), symbol: "timer")
                }
                if parsed.repeatPattern != nil {
                    chip("Repeats", symbol: "arrow.triangle.2.circlepath")
                }
                if let priority = parsed.priority {
                    chip(priority.displayName, symbol: "flag")
                }
            }
            HStack(spacing: 8) {
                if let project = parsed.projectName {
                    chip(project, symbol: "folder")
                }
                if let context = parsed.context {
                    chip(context, symbol: "mappin.and.ellipse")
                }
                ForEach(parsed.tags, id: \.self) { tag in
                    chip(tag, symbol: "number")
                }
            }
            if let matched = parsed.matchedText {
                chip("from “\(matched)”", symbol: "text.magnifyingglass")
            }
        }
        .padding(.top, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Self.proposalAccessibilityLabel(parsed))
    }

    private static func durationLabel(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        guard minutes >= 60 else { return "\(minutes) min" }
        let hours = minutes / 60
        let remainder = minutes % 60
        return remainder == 0 ? "\(hours) hr" : "\(hours) hr \(remainder) min"
    }

    /// One sentence covering every proposal, ending in the fact that matters
    /// most: none of it has been applied yet.
    private static func proposalAccessibilityLabel(_ parsed: ParsedCapture) -> String {
        var parts: [String] = []
        let dates = InboxDateFacts(parsed)
        if let planned = dates.planned { parts.append("date \(planned)") }
        if let due = dates.due { parts.append(due) }
        if let duration = parsed.duration { parts.append("duration \(durationLabel(duration))") }
        if parsed.repeatPattern != nil { parts.append("repeating") }
        if let priority = parsed.priority { parts.append("priority \(priority.displayName)") }
        if let project = parsed.projectName { parts.append("project \(project)") }
        if let context = parsed.context { parts.append("context \(context)") }
        if parsed.tags.isEmpty == false {
            parts.append("tags \(ListFormatter.localizedString(byJoining: parsed.tags))")
        }
        guard parts.isEmpty == false else { return "Nothing proposed" }
        return "Proposed \(ListFormatter.localizedString(byJoining: parts)). Not yet applied."
    }

    private func chip(_ text: String, symbol: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
            Text(text)
        }
        .font(.caption2)
        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            Capsule().fill(Color.lifeboard.surfaceSecondary)
        )
    }
}

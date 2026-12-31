import Foundation

/// Reads an answer's sources back out of what was handed to the model, so the
/// source line and the request cannot disagree. The model never writes it.
enum EvaSourceReader {
    // MARK: - Cloud: the sections of the request

    /// - Parameter calendarRowIDs: ids for the calendar rows, in order. The
    ///   rows themselves carry none, and these are never sent.
    static func items(
        in sections: [EvaCloudContextSection],
        calendarRowIDs: [String] = [],
        calendar: Calendar = .current
    ) -> [EvaSourceItem] {
        let sectionKinds = Set(sections.map(\.category))
        return sections.flatMap { section -> [EvaSourceItem] in
            switch section.category {
            case .planning:
                return planningItems(section.payload, hasHabitSection: sectionKinds.contains(.habits))
            case .capacity:
                return [EvaSourceItem(kind: .workingHours, id: "workingHours")]
            case .dayLoop:
                return [EvaSourceItem(kind: .dayCloses, id: "dayCloses")]
            case .retrospective:
                return [EvaSourceItem(kind: .weeklyReview, id: "weeklyReview")]
            case .calendar:
                return records(section.payload).enumerated().map { index, row in
                    EvaSourceItem(
                        kind: .event,
                        id: index < calendarRowIDs.count ? calendarRowIDs[index] : "event-\(index)",
                        title: string(row["title"])
                    )
                }
            case .goals: return counted(.goal, section.payload)
            case .habits: return counted(.habit, section.payload)
            case .knowledge: return counted(.note, section.payload)
            case .personalMemory: return counted(.memory, section.payload)
            case .lifeMoments: return counted(.lifeMoment, section.payload)
            case .journal:
                return unique(records(section.payload).compactMap { row in
                    guard let id = string(row["reference"]) ?? string(row["id"]) else { return nil }
                    return EvaSourceItem(
                        kind: .journalDay, id: id, day: dayKey(iso: string(row["occurredAt"]), calendar: calendar)
                    )
                })
            case .health:
                return unique(records(section.payload).compactMap { row in
                    string(row["reference"]).map { EvaSourceItem(kind: .healthDay, id: $0, day: healthDay($0)) }
                })
            }
        }
    }

    private static func planningItems(_ payload: EvaJSONValue, hasHabitSection: Bool) -> [EvaSourceItem] {
        guard case .object(let object) = payload else { return [] }
        let tasks = records(object["tasks"]).compactMap { row in
            string(row["id"]).map { EvaSourceItem(kind: .task, id: $0, title: string(row["title"])) }
        }
        let projects = counted(.project, object["projects"])
        let lifeAreas = counted(.lifeArea, object["lifeAreas"])

        // The rendered text beside the records names tasks too, and on a turn
        // that fell back it is all that was sent.
        let texts = ["slashCommandState", "renderedOverview"].compactMap { string(object[$0]) }
        let written = textItems(in: texts.joined(separator: "\n\n"))
        let known = Set(tasks.compactMap(\.title))
        var items = tasks
        items += written.filter { $0.kind == .task && known.contains($0.title ?? "") == false }
        items += projects.isEmpty ? written.filter { $0.kind == .project } : projects
        items += lifeAreas.isEmpty ? written.filter { $0.kind == .lifeArea } : lifeAreas
        if hasHabitSection == false { items += written.filter { $0.kind == .habit } }
        return items
    }

    // MARK: - On this device: the prompt

    /// Reads the finished prompt, after every trim, not the parts it was made
    /// from: what a budget cut out was not read.
    static func items(
        inPrompt prompt: String,
        evidence: EvaAuthorizedEvidenceContext,
        memories: [String]
    ) -> [EvaSourceItem] {
        var items = textItems(in: prompt)
        items += evidenceItems(in: prompt, evidence: evidence)
        items += memoryItems(in: prompt, memories: memories)
        return items
    }

    private static func evidenceItems(in prompt: String, evidence: EvaAuthorizedEvidenceContext) -> [EvaSourceItem] {
        guard evidence.availability == .ready else { return [] }
        return unique(evidence.events.compactMap { event -> EvaSourceItem? in
            guard event.authorization == .authorized,
                  event.allowedDestinations.contains(.eva) else { return nil }
            let reference = "LB-\(event.sourceID.uuidString.prefix(8))"
            guard prompt.contains("[\(reference)]") else { return nil }
            let day = String(format: "%04d-%02d-%02d", event.localDay.year, event.localDay.month, event.localDay.day)
            return switch event.domain.lowercased() {
            case "journal":
                EvaSourceItem(kind: .journalDay, id: EvaSourceItem.textPrefix + day, day: day)
            case "mood", "medication", "care", "hydration", "body", "workout", "sleep", "movement":
                EvaSourceItem(kind: .healthDay, id: EvaSourceItem.textPrefix + day, day: day)
            case "lifemoment", "life_moment", "moment", "countdown":
                EvaSourceItem(kind: .lifeMoment, id: EvaSourceItem.textPrefix + reference)
            case "habit":
                EvaSourceItem(kind: .habit, id: EvaSourceItem.textPrefix + reference)
            case "goal":
                EvaSourceItem(kind: .goal, id: EvaSourceItem.textPrefix + reference)
            default:
                EvaSourceItem(kind: .log, id: EvaSourceItem.textPrefix + reference)
            }
        })
    }

    private static func memoryItems(in prompt: String, memories: [String]) -> [EvaSourceItem] {
        guard let start = prompt.range(of: "User-confirmed memory:") else { return [] }
        let rest = prompt[start.upperBound...]
        let block = rest.range(of: "\n\n").map { rest[..<$0.lowerBound] } ?? rest
        return memories.enumerated().filter { block.contains($0.element) }.map { index, _ in
            EvaSourceItem(kind: .memory, id: "\(EvaSourceItem.textPrefix)memory-\(index)")
        }
    }

    // MARK: - The rendered planning text

    private enum Block { case none, pinned, planning }

    /// The lists `LLMContextProjectionService.buildChatPlanningContext` and
    /// `ThreadContextAttachmentResolver.promptBlock` write.
    private static func textItems(in text: String) -> [EvaSourceItem] {
        var block = Block.none
        var list: String?
        var items: [EvaSourceItem] = []
        for rawLine in text.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line == "Pinned context:" || line == "Planning context:" {
                block = line == "Pinned context:" ? .pinned : .planning
                list = nil
            } else if line.hasPrefix("---") {
                block = .none
            } else if block != .none, line.hasPrefix("- ") {
                let entry = String(line.dropFirst(2))
                if let item = textItem(entry, block: block, list: &list) { items.append(item) }
            } else if block != .none, line.hasSuffix(":") {
                list = String(line.dropLast())
            }
        }
        return unique(items)
    }

    private static func textItem(_ entry: String, block: Block, list: inout String?) -> EvaSourceItem? {
        let name = entry.components(separatedBy: " | ").first ?? entry
        guard entry.isEmpty == false, entry != "none" else { return nil }
        func item(_ kind: EvaSourceItem.Kind) -> EvaSourceItem {
            EvaSourceItem(
                kind: kind,
                id: "\(EvaSourceItem.textPrefix)\(name)",
                title: kind == .task ? name : nil
            )
        }
        if block == .pinned {
            // "- Today: 4 tasks" opens the next pinned answer; the lines under
            // its headings are tasks.
            guard list != nil, entry.contains(" | ") || entry.contains(": ") == false else {
                list = nil
                return nil
            }
            return item(.task)
        }
        return switch list {
        case "Focus": item(.task)
        case "Habits": item(.habit)
        case "Projects": item(.project)
        case "Life areas": item(.lifeArea)
        default: nil
        }
    }

    // MARK: - Helpers

    /// "DAY-2026-12-03" is how a Health day is referred to.
    static func healthDay(_ reference: String) -> String? {
        reference.hasPrefix("DAY-") ? String(reference.dropFirst(4)) : nil
    }

    private static func dayKey(iso: String?, calendar: Calendar) -> String? {
        guard let iso, let date = try? Date(iso, strategy: .iso8601) else { return nil }
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    private static func counted(_ kind: EvaSourceItem.Kind, _ value: EvaJSONValue?) -> [EvaSourceItem] {
        unique(records(value).compactMap { row in
            (string(row["id"]) ?? string(row["reference"])).map { EvaSourceItem(kind: kind, id: $0) }
        })
    }

    private static func records(_ value: EvaJSONValue?) -> [[String: EvaJSONValue]] {
        guard case .array(let values)? = value else { return [] }
        return values.compactMap { value in
            if case .object(let row) = value { return row }
            return nil
        }
    }

    private static func string(_ value: EvaJSONValue?) -> String? {
        guard case .string(let text)? = value, text.isEmpty == false else { return nil }
        return text
    }

    private static func unique(_ items: [EvaSourceItem]) -> [EvaSourceItem] {
        var seen = Set<String>()
        return items.filter { seen.insert("\($0.kind.rawValue)|\($0.id)").inserted }
    }
}

import Foundation

/// One record that reached Eva for an answer, kept on this device so the
/// answer can say what it used.
///
/// Titles are kept for tasks and events only, and days for the journal and
/// Health. Everything else is an id to count.
struct EvaSourceItem: Codable, Equatable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case task
        case event
        case journalDay
        case healthDay
        case lifeMoment
        case memory
        case note
        case habit
        case goal
        case project
        case lifeArea
        case workingHours
        case weeklyReview
        case dayCloses
        /// A focus session, routine run or plan change read on this device.
        case log
    }

    let kind: Kind
    let id: String
    var title: String?
    /// "2026-12-03".
    var day: String?

    /// Marks an item read back from the prompt's text, which carries no ids.
    static let textPrefix = "text:"
}

extension EvaSourceItem {
    /// The key "Don't use" is stored under, or nil when the record has none:
    /// events travel without an id, and text on this device has no ids at all.
    var exclusionKey: (category: String, sourceID: String)? {
        guard id.hasPrefix(Self.textPrefix) == false, let section = kind.excludableSection else { return nil }
        return (section.rawValue, id)
    }
}

extension EvaSourceItem.Kind {
    /// The line of `EvaDisclosure.categories` this belongs under.
    var disclosure: EvaDisclosure.CategoryID {
        switch self {
        case .task, .project, .lifeArea: .work
        case .event: .calendar
        case .journalDay: .journal
        case .healthDay: .health
        case .lifeMoment: .lifeMoments
        case .memory: .memories
        case .note: .notes
        case .habit: .habits
        case .goal, .workingHours, .log: .plans
        case .weeklyReview, .dayCloses: .reviews
        }
    }

    var excludableSection: EvaCloudContextSection.Category? {
        switch self {
        case .task, .project, .lifeArea: .planning
        case .journalDay: .journal
        case .healthDay: .health
        case .lifeMoment: .lifeMoments
        case .memory: .personalMemory
        case .note: .knowledge
        case .habit: .habits
        case .goal: .goals
        case .event, .workingHours, .weeklyReview, .dayCloses, .log: nil
        }
    }

    func label(count: Int) -> String {
        let one = count == 1
        return switch self {
        case .task: one ? String(localized: "1 task") : String(localized: "\(count) tasks")
        case .event: one ? String(localized: "1 event") : String(localized: "\(count) events")
        case .journalDay: one ? String(localized: "1 journal day") : String(localized: "\(count) journal days")
        case .healthDay: one ? String(localized: "1 Health day") : String(localized: "\(count) Health days")
        case .lifeMoment: one ? String(localized: "1 life moment") : String(localized: "\(count) life moments")
        case .memory: one ? String(localized: "1 memory") : String(localized: "\(count) memories")
        case .note: one ? String(localized: "1 note") : String(localized: "\(count) notes")
        case .habit: one ? String(localized: "1 habit") : String(localized: "\(count) habits")
        case .goal: one ? String(localized: "1 goal") : String(localized: "\(count) goals")
        case .project: one ? String(localized: "1 project") : String(localized: "\(count) projects")
        case .lifeArea: one ? String(localized: "1 life area") : String(localized: "\(count) life areas")
        case .log: one ? String(localized: "1 log") : String(localized: "\(count) logs")
        case .workingHours: String(localized: "Working hours")
        case .weeklyReview: String(localized: "Weekly review")
        case .dayCloses: String(localized: "Day closes")
        }
    }
}

/// One category of an answer's sources, titled as the consent sheet titles it.
struct EvaSourceGroup: Identifiable, Equatable {
    let category: EvaDisclosure.Category
    let items: [EvaSourceItem]

    var id: EvaDisclosure.CategoryID { category.id }
}

extension EvaContextReceiptSnapshot {
    /// Answers saved before items were kept still have their record ids.
    /// Tasks, projects and life areas shared one list then, so those are not
    /// counted as any one of them.
    var sourceItems: [EvaSourceItem] {
        if let items { return items }
        return categories.flatMap { receipt -> [EvaSourceItem] in
            guard let section = EvaCloudContextSection.Category(rawValue: receipt.category),
                  let kind = Self.legacyKind(for: section) else { return [] }
            return receipt.sourceIDs.map { id in
                EvaSourceItem(kind: kind, id: id, day: kind == .healthDay ? EvaSourceReader.healthDay(id) : nil)
            }
        }
    }

    /// The categories of this request, in the consent sheet's order. The
    /// question itself is always one of them.
    var sourceGroups: [EvaSourceGroup] {
        let items = sourceItems
        let sections = categories.compactMap { EvaCloudContextSection.Category(rawValue: $0.category) }
        let present = Set(sections.map(EvaDisclosure.categoryID(for:)))
            .union(items.map(\.kind.disclosure))
            .union([.conversation])
        return EvaDisclosure.categories.filter { present.contains($0.id) }.map { category in
            EvaSourceGroup(category: category, items: items.filter { $0.kind.disclosure == category.id })
        }
    }

    private static func legacyKind(for section: EvaCloudContextSection.Category) -> EvaSourceItem.Kind? {
        switch section {
        case .goals: .goal
        case .habits: .habit
        case .calendar: .event
        case .journal: .journalDay
        case .health: .healthDay
        case .lifeMoments: .lifeMoment
        case .personalMemory: .memory
        case .knowledge: .note
        case .planning, .capacity, .dayLoop, .retrospective: nil
        }
    }
}

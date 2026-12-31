import Foundation

/// Everything that may leave the phone when Eva runs in the cloud, in the
/// words a person reads before saying yes.
///
/// The consent sheet, Settings and "What Eva used" all draw this one list.
/// Both mappings below are exhaustive switches, so a new kind of section or a
/// new route does not compile until it has a line here.
enum EvaDisclosure {
    /// Raise this when the list names something it did not name before. People
    /// who agreed to an older list see the sheet once more, with their
    /// switches as they left them, and nothing is sent until they agree.
    ///
    /// 1 named questions, life areas, tasks and plans. 2 is the full list.
    static let revision = 2

    enum CategoryID: String, CaseIterable, Sendable {
        case conversation
        case work
        case plans
        case habits
        case calendar
        case notes
        case openedNotes
        case reviews
        case journal
        case health
        case lifeMoments
        case memories
    }

    struct Category: Identifiable, Equatable, Sendable {
        let id: CategoryID
        let title: String
        /// The switch in the way. Nil for what every request may include.
        let grant: EvaConsentPolicy.Grant?
    }

    static var categories: [Category] {
        [
            Category(id: .conversation, title: String(localized: "Your questions and recent chat"), grant: nil),
            Category(id: .work, title: String(localized: "Life areas, projects and tasks"), grant: nil),
            Category(id: .plans, title: String(localized: "Plans, goals and working hours"), grant: nil),
            Category(id: .habits, title: String(localized: "Habits"), grant: nil),
            Category(id: .calendar, title: String(localized: "Calendar, next 8 days"), grant: nil),
            Category(id: .notes, title: String(localized: "Matching notes"), grant: nil),
            // Note actions send the whole note, so it is named, not cut short.
            Category(id: .openedNotes, title: String(localized: "Notes you open with Eva"), grant: nil),
            Category(id: .reviews, title: String(localized: "Weekly reviews and day closes"), grant: nil),
            Category(id: .journal, title: String(localized: "Journal, matching excerpts"), grant: .journal),
            Category(id: .health, title: String(localized: "Health, daily summaries"), grant: .health),
            Category(id: .lifeMoments, title: String(localized: "Life moments"), grant: .lifeMoments),
            Category(id: .memories, title: String(localized: "Memories"), grant: .personalMemory),
        ]
    }

    static var alwaysIncluded: [Category] { categories.filter { $0.grant == nil } }
    static var choices: [Category] { categories.filter { $0.grant != nil } }

    static func title(for grant: EvaConsentPolicy.Grant) -> String {
        choices.first { $0.grant == grant }?.title ?? ""
    }

    // MARK: - What a request holds

    static func categoryID(for section: EvaCloudContextSection.Category) -> CategoryID {
        switch section {
        case .planning: .work
        case .capacity, .goals: .plans
        case .habits: .habits
        case .calendar: .calendar
        case .knowledge: .notes
        case .dayLoop, .retrospective: .reviews
        case .journal: .journal
        case .health: .health
        case .lifeMoments: .lifeMoments
        case .personalMemory: .memories
        }
    }

    /// What travels in a route's message text, outside its context sections.
    static func messageCategories(for route: EvaCloudRoute) -> Set<CategoryID> {
        switch route {
        case .chat, .shortcutsAnswer, .plan, .planRepair, .capture, .navigation,
             .universalInputClassification, .memoryCandidate, .journalAnswer, .debugSmoke:
            [.conversation]
        case .fieldSuggestion:
            // A task title and its project's name, sent only when asked for.
            [.conversation, .work]
        case .topThree, .taskBreakdown:
            [.work]
        case .dailyBrief, .dynamicChips:
            [.work, .habits]
        case .knowledgeAnswer:
            [.openedNotes]
        }
    }

    static func categoryIDs(for route: EvaCloudRoute) -> Set<CategoryID> {
        messageCategories(for: route)
            .union(EvaContextRouteManifest.categories(for: route).map(categoryID(for:)))
    }

    // MARK: - The journal lock

    /// A locked journal is locked for Eva too, whatever its switch says.
    static func isJournalLocked(
        policy: JournalPrivacyPolicy = JournalPrivacyPolicyPersistence.load(
            from: JournalPrivacyPolicyPersistence.sharedDefaults
        )
    ) -> Bool {
        JournalEvaGate.resolve(policy: policy, hasCloudJournalGrant: true) == .locked
    }

    /// A row that reads "Locked" shows no switch, so confirming the sheet is
    /// not a yes to the journal.
    static func grantsToConfirm(
        _ selected: Set<EvaConsentPolicy.Grant>,
        isJournalLocked: Bool
    ) -> Set<EvaConsentPolicy.Grant> {
        isJournalLocked ? selected.subtracting([.journal]) : selected
    }
}

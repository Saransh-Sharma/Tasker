import Foundation
import LifeBoardDomain

struct ProjectSearchSource: SearchSource {
    let kind = SearchKind.project
    let projects: @Sendable () async throws -> [Project]
    /// Open tasks by project; nil when they couldn’t be read, which hides the count.
    let openTasks: @Sendable () async -> [UUID: Int]?

    func hits(for query: SearchQuery) async throws -> [SearchHit] {
        let found = try await projects().compactMap { project -> (project: Project, rank: SearchRank)? in
            guard project.isArchived == false,
                  let rank = query.rank(title: project.name, body: [project.projectDescription]) else { return nil }
            return (project, rank)
        }
        guard found.isEmpty == false else { return [] }
        let counts = await openTasks()
        return found.map { project, rank in
            SearchHit(
                kind: .project,
                recordID: project.id.uuidString,
                title: project.name,
                fact: SearchFacts.project(openTasks: counts.map { $0[project.id] ?? 0 }),
                rank: rank,
                route: .project(project.id)
            )
        }
    }
}

struct MomentSearchSource: SearchSource {
    let kind = SearchKind.moment
    let moments: @Sendable () async throws -> [LifeMoment]

    func hits(for query: SearchQuery) async throws -> [SearchHit] {
        try await moments().compactMap { moment in
            // A sensitive moment is found by its name, never by its note.
            let body = moment.sensitivity == .privateSensitive ? nil : moment.note
            guard let rank = query.rank(title: moment.title, body: [body]) else { return nil }
            return SearchHit(
                kind: .moment,
                recordID: moment.id.uuidString,
                title: moment.title,
                fact: SearchFacts.moment(daysAway: moment.calendarDaysUntilNextOccurrence(from: Date())),
                rank: rank,
                route: .lifeMoments(.moment(moment.id))
            )
        }
    }
}

extension SearchHit {
    /// The Settings row this hit stands for.
    var settingsRow: SettingsRowEntry? {
        guard kind == .setting else { return nil }
        return (SettingsRowCatalog.pages + SettingsRowCatalog.all).first {
            SearchHit.id(kind: .setting, recordID: $0.id) == id
        }
    }
}

/// Settings rows, matched by the same catalog the Settings screen searches.
struct SettingSearchSource: SearchSource {
    let kind = SearchKind.setting

    func hits(for query: SearchQuery) async throws -> [SearchHit] {
        SettingsRowCatalog.search(query.text, facts: [:]).map { row in
            SearchHit(
                kind: .setting,
                recordID: row.id,
                title: row.title,
                // A first-level row is its own page.
                fact: row.title == row.page.title ? nil : row.page.title,
                rank: query.rank(title: row.title) ?? .body,
                route: .settingsDetail(row.destination)
            )
        }
    }
}

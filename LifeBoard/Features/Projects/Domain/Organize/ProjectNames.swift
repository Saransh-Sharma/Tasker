import Foundation

enum ProjectOrganizeError: Error, Equatable {
    case emptyName
    case nameTaken
    case notFound
    /// This build has no store for sections.
    case unavailable
}

/// How sections, tags and templates are named and compared.
enum ProjectNames {
    private static let templateSuffix = " Template"

    static func clean(_ name: String) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.isEmpty == false else { throw ProjectOrganizeError.emptyName }
        return name
    }

    /// As the stores compare: case and accents do not make a new name.
    static func matches(_ lhs: String, _ rhs: String) -> Bool { folded(lhs) == folded(rhs) }

    /// The name itself, or "Launch 2" when it is in use.
    static func free(_ name: String, taken: [String]) -> String {
        let taken = Set(taken.map(folded))
        guard taken.contains(folded(name)) else { return name }
        var number = 2
        while taken.contains(folded("\(name) \(number)")) { number += 1 }
        return "\(name) \(number)"
    }

    /// Projects and templates share one list of names, so a template needs its own.
    static func template(for project: String, taken: [String]) -> String {
        free(project.hasSuffix(templateSuffix) ? project : project + templateSuffix, taken: taken)
    }

    /// The name offered for a project made from a template.
    static func project(from template: String, taken: [String] = []) -> String {
        free(template.replacingOccurrences(of: templateSuffix, with: ""), taken: taken)
    }

    private static func folded(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}

/// One answer from a completion-based repository.
func repositoryValue<Value: Sendable>(
    _ request: @Sendable (@escaping @Sendable (Result<Value, any Error>) -> Void) -> Void
) async throws -> Value {
    try await withCheckedThrowingContinuation { continuation in
        request { continuation.resume(with: $0) }
    }
}

import Foundation

public final class ManageTagsUseCase: @unchecked Sendable {
    private let repository: TagRepositoryProtocol

    /// Initializes a new instance.
    public init(repository: TagRepositoryProtocol) {
        self.repository = repository
    }

    /// Executes list.
    public func list(completion: @escaping @Sendable (Result<[TagDefinition], Error>) -> Void) {
        repository.fetchAll(completion: completion)
    }

    /// Executes create.
    public func create(name: String, color: String?, icon: String?, completion: @escaping @Sendable (Result<TagDefinition, Error>) -> Void) {
        let tag = TagDefinition(name: name, color: color, icon: icon)
        repository.create(tag, completion: completion)
    }

    /// Executes delete.
    public func delete(id: UUID, completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        repository.delete(id: id, completion: completion)
    }

    /// Puts a deleted tag back under its own id. When a tag by that name has
    /// been made since, that one comes back instead.
    public func restore(_ tag: TagDefinition, completion: @escaping @Sendable (Result<TagDefinition, Error>) -> Void) {
        repository.create(tag, completion: completion)
    }

    /// Renames in place, so every task keeps the tag.
    public func rename(id: UUID, to name: String) async throws -> TagDefinition {
        let name = try ProjectNames.clean(name)
        let tags: [TagDefinition] = try await repositoryValue { repository.fetchAll(completion: $0) }
        guard let current = tags.first(where: { $0.id == id }) else { throw ProjectOrganizeError.notFound }
        guard current.name != name else { return current }
        if tags.contains(where: { $0.id != id && ProjectNames.matches($0.name, name) }) {
            throw ProjectOrganizeError.nameTaken
        }

        let saved = try await save(current, named: name)
        guard saved.name != name else { return saved }
        // The store ignores case and accents when it looks for a name, finds
        // this same tag and keeps the old spelling. Go by way of a free name.
        _ = try await save(current, named: ProjectNames.free(name, taken: tags.map(\.name)))
        do {
            return try await save(current, named: name)
        } catch {
            _ = try await save(current, named: current.name)
            throw error
        }
    }

    private func save(_ tag: TagDefinition, named name: String) async throws -> TagDefinition {
        var changed = tag
        changed.name = name
        let request = changed
        let saved: TagDefinition = try await repositoryValue { repository.create(request, completion: $0) }
        guard saved.id == tag.id else { throw ProjectOrganizeError.nameTaken }
        return saved
    }
}

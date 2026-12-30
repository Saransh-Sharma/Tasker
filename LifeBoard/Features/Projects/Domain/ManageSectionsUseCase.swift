import Foundation

public final class ManageSectionsUseCase: @unchecked Sendable {
    private let repository: SectionRepositoryProtocol

    /// Initializes a new instance.
    public init(repository: SectionRepositoryProtocol) {
        self.repository = repository
    }

    /// Executes list.
    public func list(projectID: UUID, completion: @escaping @Sendable (Result<[ProjectSectionDefinition], Error>) -> Void) {
        repository.fetchSections(projectID: projectID, completion: completion)
    }

    /// Executes create.
    public func create(projectID: UUID, name: String, sortOrder: Int = 0, completion: @escaping @Sendable (Result<ProjectSectionDefinition, Error>) -> Void) {
        let section = ProjectSectionDefinition(projectID: projectID, name: name, sortOrder: sortOrder)
        repository.create(section, completion: completion)
    }

    /// Executes rename.
    public func rename(id: UUID, projectID: UUID, name: String, completion: @escaping @Sendable (Result<ProjectSectionDefinition, Error>) -> Void) {
        repository.fetchSections(projectID: projectID) { result in
            switch result {
            case .success(let sections):
                guard var target = sections.first(where: { $0.id == id }) else {
                    completion(.failure(NSError(domain: "ManageSectionsUseCase", code: 404)))
                    return
                }
                target.name = name
                target.updatedAt = Date()
                self.repository.update(target, completion: completion)
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    /// Deletes the section only. Its tasks still name it: see
    /// `ProjectOrganizeUseCase.deleteSection`, which moves them out first.
    public func delete(id: UUID, completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        repository.delete(id: id, completion: completion)
    }

    /// Puts a deleted section back under its own id.
    public func restore(_ section: ProjectSectionDefinition, completion: @escaping @Sendable (Result<ProjectSectionDefinition, Error>) -> Void) {
        repository.create(section, completion: completion)
    }
}

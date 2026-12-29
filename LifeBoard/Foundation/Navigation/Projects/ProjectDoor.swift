import SwiftUI

/// Opens a project's page. The shell hands it to screens under Features/,
/// which cannot see the router.
@MainActor
struct ProjectDoor {
    let router: AppRouter
    /// Nil opens in the tab on screen, so Back returns to where it was tapped.
    var destination: Destination?
    /// Runs first, for a screen with unsaved words.
    var saveFirst: (@MainActor () async -> Void)?

    func open(_ projectID: UUID) async {
        await saveFirst?()
        router.push(.project(projectID), in: destination)
    }
}

extension EnvironmentValues {
    @Entry var projectDoor: ProjectDoor? = nil
}

import LifeBoardDomain
import UIKit

extension DataControlSource {
    /// Over the app's open stores; nil while there are none.
    static func app() -> DataControlSource? {
        guard let container = (UIApplication.shared.delegate as? AppDelegate)?.persistentContainer else { return nil }
        return live(container: container, isSyncedStoreOpen: AppDelegate.isWriteClosed == false)
    }
}

/// Takes every window back to the launch screen over a new, empty store.
@MainActor
enum FirstRunRestart {
    static func start(keepsSyncedStore: Bool) async {
        guard let app = UIApplication.shared.delegate as? AppDelegate else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0.delegate as? SceneDelegate }
        for scene in scenes {
            let router = scene.foundationCoordinator.router
            Destination.allCases.forEach { router.popToRoot(in: $0) }
            router.select(.home)
            scene.window?.rootViewController?.dismiss(animated: false)
            let blank = UIViewController()
            blank.view.backgroundColor = SemanticColorTokens.foundationCanvas
            scene.window?.rootViewController = blank
        }
        // Screens save as they close, and navigation writes itself down a
        // moment later. Whatever they wrote goes too.
        try? await Task.sleep(for: .milliseconds(500))
        try? await LiveWipe.clearFiles(keepsSyncedStore: keepsSyncedStore)
        PreferenceEraser.erase(domains: PreferenceEraser.liveDomains())

        let mode = app.retryPersistentStoreBootstrap()
        scenes.forEach { $0.renderRoot(for: mode) }
    }
}

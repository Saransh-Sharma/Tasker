import SwiftUI

/// `AppRoute.search`: one field over everything in the app.
struct SearchRouteView: View {
    let router: AppRouter
    @Environment(\.search) private var capability
    @State private var model: SearchModel?

    var body: some View {
        ZStack {
            Color.clear
            if let model {
                SearchScreen(model: model, onOpen: { open($0, from: model) })
            }
        }
        .onAppear(perform: start)
        .onChange(of: router.isJournalAccessUnlocked) { _, _ in model?.journalAccessChanged() }
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { router.pop() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("search.cancel")
            }
        }
    }

    private func start() {
        if let model {
            // Back from a record, which may have changed.
            model.refresh()
            return
        }
        let router = self.router
        model = SearchModel(
            service: capability?.makeService(),
            isJournalLocked: { Self.isJournalLocked(router) },
            unlock: { await Self.unlockJournal(router) }
        )
    }

    private func open(_ hit: SearchHit, from model: SearchModel) {
        guard model.didOpen(hit) else { return }
        Haptic.pick.play()
        // A setting is a row on its page; the page goes to it.
        if let row = hit.settingsRow { SettingsRowReveal.shared.request(row) }
        router.push(hit.route)
    }

    private static func isJournalLocked(_ router: AppRouter) -> Bool {
        JournalPrivacyPolicyPersistence
            .load(from: JournalPrivacyPolicyPersistence.sharedDefaults)
            .requiresAuthentication && router.isJournalAccessUnlocked == false
    }

    /// The journal’s own gate, so search opens it the same way the journal does.
    private static func unlockJournal(_ router: AppRouter) async -> Bool {
        let privacy = JournalPrivacyController()
        await privacy.authenticateIfNeeded()
        guard privacy.state == .unlocked else { return false }
        router.journalDidUnlock()
        return true
    }
}

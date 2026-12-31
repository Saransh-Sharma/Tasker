#if DEBUG && targetEnvironment(simulator)
import SwiftUI
import LifeBoardDomain

/// Test-only tour of the app's own navigation routes. A screenshot is taken
/// by simctl after each acknowledgement. Never reachable in a device build.
struct ScreenReviewDriver: ViewModifier {
    let runtime: FoundationCoordinator
    let destination: Destination
    let startSession: @MainActor (UUID) async -> Bool
    @State private var presented: ReviewSheet?
    @MainActor private static var began = false

    struct ReviewSheet: Identifiable { let id: String }

    @ViewBuilder func body(content: Content) -> some View {
        if destination == .home,
           ProcessInfo.processInfo.arguments.contains("-UI_TESTING"),
           ProcessInfo.processInfo.arguments.contains("-DISABLE_CLOUD_SYNC"),
           let flag = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("-LIFEBOARD_REVIEW=") }) {
            content
                .sheet(item: $presented) { sheet in
                    if let kind = BriefingKind(rawValue: sheet.id) {
                        BriefingCard(kind: kind)
                    } else {
                        NavigationStack { BriefingVoiceSettings() }
                    }
                }
                .onAppear {
                    guard !Self.began else { return }
                    Self.began = true
                    let routes = flag.dropFirst("-LIFEBOARD_REVIEW=".count).split(separator: ",").map(String.init)
                    // Tab changes unmount Home. The tour must outlive the first tab.
                    _Concurrency.Task { @MainActor in await tour(routes) }
                }
        } else {
            content
        }
    }

    private func tour(_ routes: [String]) async {
        let ready = URL.cachesDirectory.appending(path: "review-ready.txt")
        let router = runtime.router
        do {
            try await _Concurrency.Task.sleep(for: .seconds(3))
            for route in routes {
                if presented != nil {
                    presented = nil
                    try await _Concurrency.Task.sleep(for: .milliseconds(700))
                }
                if let root = Destination(rawValue: route) {
                    router.popToRoot(in: root)
                    router.activateRoot(root)
                } else if route == "activeFocus", let id = HomeProductionEvidenceProfile.reviewTask {
                    guard await startSession(id) else { assertionFailure("Failed to start sample session"); return }
                } else if BriefingKind(rawValue: route) != nil || route == "voice" {
                    router.popToRoot(in: .home)
                    router.activateRoot(.home)
                    try await _Concurrency.Task.sleep(for: .milliseconds(650))
                    presented = ReviewSheet(id: route)
                } else {
                    HomeProductionEvidenceProfile.open(route == "weekView" ? "week" : route, date: HomeReferenceClock.now, runtime: runtime)
                }
                try await _Concurrency.Task.sleep(for: .seconds(route == routes.first ? 8 : 2))
                try Data(route.utf8).write(to: ready, options: .atomic)
                for _ in 0..<450 {
                    if !FileManager.default.fileExists(atPath: ready.path) { break }
                    try await _Concurrency.Task.sleep(for: .milliseconds(200))
                }
            }
        } catch is CancellationError {
            return
        } catch {
            assertionFailure("Screen review could not publish its current route.")
        }
    }
}
#endif

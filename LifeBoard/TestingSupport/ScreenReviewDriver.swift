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
                    } else if sheet.id == "sidekick" {
                        FolioSidekickPicker()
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

    private static let homeReviews: Set<String> = [
        "H01", "H05", "H06", "H07", "H08", "H09", "H10", "gallery", "layouts", "widgetEdit", "moodDial"
    ]
    private static let planReviews: Set<String> = [
        "inbox", "agenda", "workingHours", "makeItFit", "projects", "projectTemplates",
        "taskLibrary", "planBlock", "focusSetup", "backlogQuick", "backlogBlocked"
    ]

    /// Use the same routes and permission checks as a tap. Unavailable and
    /// empty results are intentional. The tour never creates a missing record.
    private func openLeaf(_ route: String) -> Bool {
        let router = runtime.router
        let missing = HomeProductionEvidenceProfile.missingID
        switch route {
        case "weeklyOverdue": router.openLeaf(.weeklyPlanningWorkspace(.overdue), in: .plan)
        case "journalSearch": router.openProtectedJournalRoute(.journalSearch)
        case "journalReflection": router.openProtectedJournalRoute(.weeklyReflection(HomeReferenceClock.now))
        case "notesSearch": router.openLeaf(.notesLibrary(.search("brief")), in: .journal)
        case "recentMeal": router.openLeaf(.nutrition(.recentMeal), in: .track)
        case "logMeal": router.openLeaf(.nutrition(.logMeal), in: .track)
        case "addMoment": router.openLeaf(.lifeMoments(.add), in: .track)
        case "morningRoutine": router.openLeaf(.routines(.daypart(.morning)), in: .track)
        case "eveningRoutine": router.openLeaf(.routines(.daypart(.evening)), in: .track)
        case "missingTask": router.openLeaf(.taskDetail(missing), in: .plan)
        case "missingProject": router.openLeaf(.project(missing), in: .plan)
        case "missingSession": router.openLeaf(.focusSession(missing), in: .plan)
        case "missingMoment": router.openLeaf(.lifeMoments(.moment(missing)), in: .track)
        case "missingEvidence": router.openLeaf(.insightEvidence(missing), in: .insights)
        case "searchHabit":
            // The existing search fixture assigns this ID to its lapsed habit.
            guard ProcessInfo.processInfo.arguments.contains("-LIFEBOARD_TEST_SEED_SEARCH_WORKSPACE"),
                  let id = UUID(uuidString: "40000000-0000-0000-0000-000000000006") else { return false }
            router.openLeaf(.habitDetail(id), in: .track)
        default:
            if let collection = KnowledgeNoteCollection.allCases.first(where: { route == "notes-" + $0.rawValue }) {
                router.openLeaf(.notesLibrary(.collection(collection)), in: .journal)
            } else if let kind = BodyMetricKind.allCases.first(where: { route == "metric-" + $0.rawValue }) {
                router.openLeaf(.wellness(.bodyMetric(kind)), in: .track)
            } else if let domain = HealthInsightDomain.allCases.first(where: { route == "insight-" + $0.rawValue }) {
                router.openLeaf(.healthInsight(domain), in: .insights)
            } else {
                return false
            }
        }
        return true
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
                var reviewCaptureID: UUID?
                if ["signalPicker", "signalOrder", "signalEdit"].contains(route) {
                    router.popToRoot(in: .track)
                    router.activateRoot(.track)
                    try await _Concurrency.Task.sleep(for: .milliseconds(950))
                    NotificationCenter.default.post(name: Notification.Name("FolioReviewSignal"), object: route)
                } else if Self.homeReviews.contains(route) || route.hasPrefix("preset-") {
                    router.popToRoot(in: .home)
                    router.activateRoot(.home)
                    try await _Concurrency.Task.sleep(for: .milliseconds(650))
                    NotificationCenter.default.post(name: Notification.Name("FolioReviewContext"), object: route)
                } else if Self.planReviews.contains(route) {
                    router.popToRoot(in: .plan)
                    router.activateRoot(.plan)
                    try await _Concurrency.Task.sleep(for: .milliseconds(900))
                    NotificationCenter.default.post(name: Notification.Name("FolioReviewPlan"), object: route)
                } else if let kind = CaptureKind.allCases.first(where: { route == "capture-" + $0.rawValue }) {
                    let request = CaptureRequest(kind: kind, source: .shell)
                    guard runtime.captureRouter.activeRequest == nil else { return }
                    if kind == .journal && !router.isJournalAccessUnlocked {
                        router.openProtectedJournalRoute(.journalSearch)
                    } else {
                        router.popToRoot(in: .home)
                        router.activateRoot(.home)
                        try await _Concurrency.Task.sleep(for: .milliseconds(650))
                        if runtime.captureRouter.request(request) { reviewCaptureID = request.id }
                    }
                } else if let root = Destination(rawValue: route) {
                    router.popToRoot(in: root)
                    router.activateRoot(root)
                } else if route == "activeFocus", let id = HomeProductionEvidenceProfile.reviewTask {
                    guard await startSession(id) else { assertionFailure("Failed to start sample session"); return }
                } else if BriefingKind(rawValue: route) != nil || route == "voice" || route == "sidekick" {
                    router.popToRoot(in: .home)
                    router.activateRoot(.home)
                    try await _Concurrency.Task.sleep(for: .milliseconds(650))
                    presented = ReviewSheet(id: route)
                } else if !openLeaf(route) {
                    HomeProductionEvidenceProfile.open(route == "weekView" ? "week" : route, date: HomeReferenceClock.now, runtime: runtime)
                }
                try await _Concurrency.Task.sleep(for: .seconds(route == routes.first ? 8 : 2))
                try Data(route.utf8).write(to: ready, options: .atomic)
                for _ in 0..<450 {
                    if !FileManager.default.fileExists(atPath: ready.path) { break }
                    try await _Concurrency.Task.sleep(for: .milliseconds(200))
                }
                if let id = reviewCaptureID, runtime.captureRouter.activeRequest?.id == id {
                    runtime.captureRouter.cancelActiveRequest()
                    try await _Concurrency.Task.sleep(for: .milliseconds(750))
                }
                if ["signalPicker", "signalOrder", "signalEdit"].contains(route) {
                    NotificationCenter.default.post(name: Notification.Name("FolioReviewSignal"), object: "dismiss")
                    try await _Concurrency.Task.sleep(for: .milliseconds(800))
                }
                if route == "moodDial" {
                    NotificationCenter.default.post(name: Notification.Name("FolioReviewContext"), object: "dismiss")
                    try await _Concurrency.Task.sleep(for: .milliseconds(800))
                }
                if Self.planReviews.contains(route) {
                    NotificationCenter.default.post(name: Notification.Name("FolioReviewPlan"), object: "dismiss")
                    try await _Concurrency.Task.sleep(for: .milliseconds(750))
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

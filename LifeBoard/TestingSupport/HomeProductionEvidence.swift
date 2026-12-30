import Foundation
import SwiftUI
import SwiftData
import UIKit

#if DEBUG
/// Explicit production evidence profile. No synthetic view replaces a route.
/// Canonical repositories are reset/seeded by the existing UI-test launch gate.
@MainActor
enum HomeProductionEvidenceProfile {
    static var enabled: Bool { HomeReferenceClock.isProductionEvidenceEnabled }
    static var projectID: UUID?
    static var reviewTask: UUID?
    // Exercise restoration after a record was removed. These captures never
    // represent a populated detail and must be labelled as such in the index.
    static let missingID = UUID(uuidString: "E7300000-0000-4000-8000-000000000001")!
    static let date = HomeReferenceClock.productionEvidenceDate // 2026-09-15 09:00 UTC
    static var arrangement: String { ProcessInfo.processInfo.environment["LIFEBOARD_EVIDENCE_ARRANGEMENT"] ?? "mixed" }
    static var route: String { ProcessInfo.processInfo.environment["LIFEBOARD_EVIDENCE_ROUTE"] ?? "home" }
    static var layout: DashboardLayoutValue {
        let pairs: [(DashboardWidgetKind, WidgetSizePreset)]
        switch arrangement {
        case "paired": pairs = [(.care, .standard), (.routines, .standard)]
        case "solitary": pairs = [(.care, .standard)]
        case "actions": pairs = [(.care, .wide), (.scheduleCapacity, .wide), (.progressReflection, .wide), (.journal, .wide)]
        case "materials": pairs = [(.bodyMetric, .compact), (.tasks, .standard), (.journal, .wide)]
        default: pairs = [(.care, .standard), (.routines, .standard), (.tasks, .wide), (.journal, .tall)]
        }
        let placements = pairs.enumerated().map { index, item in
            var placement = DashboardWidgetPlacementValue(
                id: UUID(uuidString: String(format: "E7100000-0000-4000-8000-%012d", index + 1))!,
                widgetKind: item.0.rawValue, semanticSize: item.1, ordinal: index)
            placement.updateHomeConfiguration {
                $0.placement.ownership = .pinned
                $0.placement.sectionOverride = arrangement == "closed" && item.0 == .tasks ? .today : .userSpace
                $0.placement.smartSlot = nil
            }
            return placement
        }
        return DashboardLayoutValue(id: UUID(uuidString: "E7100000-0000-4000-8000-000000000000")!,
            mode: arrangement == "lowEnergy" ? .lowEnergy : .smart, isDefault: false,
            createdAt: date, updatedAt: date, placements: HomeGridPackingService.normalized(placements))
    }
    static var placementDescriptors: [[String: String]] {
        layout.placements.map { placement in
            [
                "id": placement.id.uuidString,
                "widgetKind": placement.widgetKind,
                "semanticSize": placement.semanticSize.rawValue,
                "ownership": placement.ownership.rawValue
            ]
        }
    }
    static func activate(runtime: FoundationCoordinator) {
        guard enabled else { return }
        runtime.preferences.daypartSelection = .morning
        runtime.router.dashboardMode = arrangement == "lowEnergy" ? .lowEnergy : .smart
        open(route, date: date, runtime: runtime)
    }

    static func open(_ route: String, date: Date, runtime: FoundationCoordinator) {
        let router = runtime.router
        switch route {
        case "search": router.openLeaf(.search, in: .home)
        case "plan": router.activateRoot(.plan)
        case "track": router.activateRoot(.track)
        case "insights": router.activateRoot(.insights)
        case "eva", "evaIntro", "evaHistory":
            router.activateRoot(.eva)
            if route == "evaHistory" {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2))
                    NotificationCenter.default.post(name: .toggleChatHistory, object: nil)
                }
            }
        case "settings": router.openLeaf(.settings, in: .eva)
        case "tokens": router.openLeaf(.tokenGallery, in: .eva)
        case "reference": router.openLeaf(.referenceDashboard, in: .eva)
        case "project": router.openLeaf(.project(projectID ?? missingID), in: .plan)
        case "focus": router.openLeaf(.focusSession(nil), in: .plan)
        case "notes": router.openLeaf(.notesLibrary(.library(.init())), in: .home)
        case "reflection": router.openProtectedJournalRoute(.weeklyReflection(date), in: .home)
        case "missingJournalDay": router.openProtectedJournalRoute(.journalDay(missingID), in: .home)
        case "missingNote": router.openLeaf(.note(missingID), in: .home)
        case "missingFolder": router.openLeaf(.knowledgeFolder(missingID), in: .home)
        case "missingHabit": router.openLeaf(.habitDetail(missingID), in: .track)
        case "missingTracker": router.openLeaf(.trackerDetail(missingID), in: .track)
        case "missingGoal": router.openLeaf(.goal(missingID), in: .track)
        case "missingRoutine": router.openLeaf(.routine(missingID), in: .track)
        case "task": router.openLeaf(.taskDetail(reviewTask ?? UUID(uuidString: "E7200000-0000-4000-8000-000000000001")!), in: .home)
        case "planDay": router.openLeaf(.planDay, in: .plan)
        case "backlog": router.openLeaf(.backlog, in: .plan)
        case "weeklyPlanner": router.openLeaf(.weeklyPlanner, in: .plan)
        case "weeklyWorkspace": router.openLeaf(.weeklyPlanningWorkspace(.week), in: .plan)
        case "habitBoard": router.openLeaf(.habitBoard, in: .track)
        case "healthInsight": router.openLeaf(.healthInsight(.activity), in: .insights)
        case "insightEvidence": router.openLeaf(.insightEvidence(nil), in: .insights)
        case "week": router.openLeaf(.planWeek, in: .plan)
        case "weeklyReview": router.openLeaf(.weeklyReview, in: .plan)
        case "focusHistory": router.openLeaf(.focusHistory, in: .plan)
        case "dayOpen": router.openLeaf(.dayOpen(date), in: .home)
        case "dayClose": router.openLeaf(.dayClose(date), in: .home)
        case "trackHistory": router.openLeaf(.trackHistory, in: .track)
        case "habitLibrary": router.openLeaf(.habitLibrary, in: .track)
        case "health": router.openLeaf(.health, in: .track)
        case "journal": router.openProtectedJournalRoute(.journalSearch, in: .home)
        case "care": router.openLeaf(.careLibrary, in: .track)
        case "routines": router.openLeaf(.routines(.library), in: .track)
        case "goals": router.openLeaf(.goals, in: .track)
        case "fasting": router.openLeaf(.fasting, in: .track)
        case "body": router.openLeaf(.wellness(.bodyMetric(.bodyMass)), in: .track)
        case "workout": router.openLeaf(.wellness(.workouts), in: .track)
        case "sleep": router.openLeaf(.wellness(.sleep), in: .track)
        case "movement": router.openLeaf(.wellness(.movement), in: .track)
        case "nutrition": router.openLeaf(.nutrition(.dailySummary), in: .track)
        case "moment": router.openLeaf(.lifeMoments(.overview), in: .track)
        case "capture":
            router.activateRoot(.home)
            runtime.captureRouter.request(kind: .task, source: .shell)
        case "home": router.activateRoot(.home)
        default:
            guard let detail = SettingsDetailRoute(rawValue: String(route.dropFirst("settings-".count))),
                  route.hasPrefix("settings-") else {
                assertionFailure("Unsupported evidence route")
                return
            }
            router.openLeaf(.settingsDetail(detail), in: .eva)
        }
        #if DEBUG
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            let destination = router.selectedDestination
            let stack = router.path(for: destination).map { String(describing: $0).prefix { $0 != "(" } }
            let payload: String
            switch router.path(for: destination).last {
            case .settingsDetail(let detail): payload = detail.rawValue
            case .wellness(.workouts): payload = "workout"
            case .wellness(.movement): payload = "movement"
            case .wellness(.sleep): payload = "sleep"
            case .wellness(.bodyMetric): payload = "body"
            case .healthInsight(let domain): payload = domain.rawValue
            case .project(let id): payload = id == projectID ? "seeded" : "missing"
            case .habitDetail(let id), .trackerDetail(let id), .goal(let id), .routine(let id),
                 .note(let id), .knowledgeFolder(let id), .journalDay(let id):
                payload = id == missingID ? "missing" : "present"
            default: payload = ""
            }
            let report: [String: String] = [
                "variant": payload,
                "requested": route, "root": destination.rawValue, "path": stack.joined(separator: "/"),
                "requestedTier": runtime.preferences.renderingTier.rawValue
            ]
            let url = URL.cachesDirectory.appending(path: "LifeBoard-route.json")
            try? JSONEncoder().encode(report).write(to: url, options: .atomic)
        }
        #endif
    }
}

private struct HomeProductionPlacementFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
struct HomeProductionPlacementEvidence: ViewModifier {
    let id: UUID
    func body(content: Content) -> some View {
        content.background {
            if HomeProductionEvidenceProfile.enabled {
                GeometryReader { geometry in
                    Color.clear.preference(key: HomeProductionPlacementFrames.self,
                        value: [id.uuidString: geometry.frame(in: .global)])
                }
            }
        }
    }
}
struct HomeProductionEvidenceModifier: ViewModifier {
    @Environment(\.colorScheme) private var appearance
    @Environment(\.lifeBoardAtmosphereSnapshot) private var atmosphere
    @State private var frames: [String: CGRect] = [:]
    @State private var cacheSnapshot = "{}"
    func body(content: Content) -> some View {
        content.onPreferenceChange(HomeProductionPlacementFrames.self) { frames = $0 }
            .overlay(alignment: .topLeading) {
                if HomeProductionEvidenceProfile.enabled {
                    GeometryReader { geometry in
                        Button {
                            if let data = try? JSONSerialization.data(withJSONObject: HomeSceneImageCache.shared.designEvidenceSnapshot, options: [.sortedKeys]) {
                                cacheSnapshot = String(data: data, encoding: .utf8) ?? "{}"
                            }
                        } label: { Color.clear.frame(width: 44, height: 44) }
                        .accessibilityIdentifier("home.evidence.cache")
                        .accessibilityLabel("Sample artwork cache")
                        .accessibilityValue(cacheSnapshot)
                        Color.clear.frame(width: 1, height: 1)
                            .accessibilityElement()
                            .accessibilityIdentifier("home.productionEvidence.geometry")
                            .accessibilityLabel("Production evidence geometry")
                            .accessibilityValue(metadata(geometry))
                    }
                }
            }
    }
    private func metadata(_ geometry: GeometryProxy) -> String {
        func rect(_ value: CGRect) -> [Double] { [value.minX, value.minY, value.width, value.height].map(Double.init) }
        let payload: [String: Any] = [
            "route": HomeProductionEvidenceProfile.route,
            "appearance": appearance == .dark ? "dark" : "light",
            "phase": atmosphere.phase.rawValue,
            "arrangement": HomeProductionEvidenceProfile.arrangement,
            "shellFrame": rect(geometry.frame(in: .global)),
            "contentBounds": rect(geometry.frame(in: .global)),
            "safeArea": [geometry.safeAreaInsets.top, geometry.safeAreaInsets.leading,
                geometry.safeAreaInsets.bottom, geometry.safeAreaInsets.trailing].map(Double.init),
            "placements": frames.mapValues(rect),
            "placementDescriptors": HomeProductionEvidenceProfile.placementDescriptors,
            "sourceTaskIDs": (1...6).map { String(format: "E7200000-0000-4000-8000-%012d", $0) },
            "sourceIdentityScope": "stable seeded repository identifiers",
            "fixtureDate": "2026-09-15T09:00:00Z",
            "clockScope": "all evidence-owned clocks fixed to the seeded morning fixture",
            "rendererRevision": ProcessInfo.processInfo.environment["LIFEBOARD_EVIDENCE_RENDERER_REVISION"] ?? "unrecorded"
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
            let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }
}

/// Monotonic within one active surface. Never carry Home time or a late
/// drawable callback into Eva, the settings inset or a resized viewport.
@MainActor
final class ScenicMeasurement {
    struct Target: Equatable {
        let asset: String
        let placement: AtmospherePlacement
        let inset: Bool
        let viewport: CGSize
        let scale: CGFloat
        let dark: Bool

        init(frame: ScenicFrame, viewport: CGSize, scale: CGFloat) {
            asset = frame.asset
            placement = frame.placement
            inset = frame.inset
            self.viewport = viewport
            self.scale = scale
            dark = frame.dark
        }
    }

    let target: Target
    let id = UUID()
    let probe = ScenicProbe()
    private var start: Double?
    private var frames = 0
    private var wasDetailed: Bool?
    private(set) var changes = 0
    private(set) var milestone = 0
    private static let thresholds = [0, 12, 21, 65, 90]

    init(target: Target) { self.target = target }

    private var nextFrame = 0

    func submission() -> ScenicProbe.Submission? {
        guard milestone < Self.thresholds.count else { return nil }
        nextFrame += 1
        _ = ScenicPulse.observe
        return .init(number: nextFrame, offered: CACurrentMediaTime(),
                     delivery: ScenicProbe.Delivery(pulse: ScenicPulse.current))
    }

    func completed(at time: Double, size: CGSize, cost: Double, detailed: Bool,
                   submission: ScenicProbe.Submission? = nil) {
        guard milestone < Self.thresholds.count else { return }
        if start == nil { start = time }
        let elapsed = time - (start ?? time)
        frames += 1
        probe.complete(at: time, cost: cost, detailed: detailed, submission: submission)
        let changed = wasDetailed.map { $0 != detailed } ?? false
        if changed { changes += 1 }
        wasDetailed = detailed
        let threshold = Self.thresholds[milestone]
        let reached = elapsed >= Double(threshold) && (frames >= 3 || HomeReferenceClock.freezesArtwork)
        guard reached || changed else { return }
        if reached { milestone += 1 }
        guard DepthPreview.collecting else { return }
        let state = ProcessInfo.processInfo
        let detail = "\(target.asset) \(Int(size.width))x\(Int(size.height)) frames=\(frames) elapsed=\(elapsed)" +
            " gpuSeconds=\(cost) scene=\(target.placement.rawValue) session=\(id.uuidString)" +
            " viewport=\(target.viewport.width)x\(target.viewport.height) scale=\(target.scale) dark=\(target.dark)" +
            " quality=\(detailed ? "full" : "reduced") changes=\(changes) thermal=\(state.thermalState.rawValue)" +
            " lowPower=\(state.isLowPowerModeEnabled) marker=\(reached ? threshold : -1)"
        DepthPreview.record(.frames, detail, inset: target.inset,
                            report: reached ? probe.pendingReport(until: threshold) : nil)
    }

    func interrupt(reason: String) {
        DepthPreview.record(.frames, "\(target.asset) interrupted=\(reason) scene=\(target.placement.rawValue) session=\(id.uuidString)",
                            inset: target.inset)
    }
}

@MainActor
enum DepthPreview: String {
    case glass, frames, panel, rendering
    static let enabled = ProcessInfo.processInfo.arguments.contains("-LIFEBOARD_PREVIEW_DEPTH")
    static let collecting = enabled || HomeReferenceClock.freezesArtwork || HomeReferenceClock.recordsMotion
    private static let launch = UUID().uuidString
    private static let writer = DispatchQueue(label: "LifeBoard.preview.receipts", qos: .utility)

    static func record(_ kind: DepthPreview, _ detail: String, inset: Bool = false,
                       report: (@Sendable () -> String)? = nil) {
        guard collecting else { return }
        let filename = "LifeBoard-\(inset ? "inset-" : "")\(kind.rawValue).txt"
        let url = URL.cachesDirectory.appending(path: filename)
        let identity = enabled || kind == .frames ? " launch=\(launch) pid=\(ProcessInfo.processInfo.processIdentifier)" : ""
        let timestamp = Date().timeIntervalSince1970
        // Serial writes prevent a delayed initial marker replacing a later one.
        writer.async {
            let proof = "\(detail)\(report?() ?? "")\(identity) \(timestamp)"
            try? proof.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
#endif

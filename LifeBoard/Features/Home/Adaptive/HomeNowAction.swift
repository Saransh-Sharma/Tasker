import SwiftUI
import LifeBoardDomain

/// What the Now card's button does for the hero it shows.
enum HomeNowAction: Equatable {
    /// No hero yet: capture something to do.
    case pick
    case startFocus(taskID: UUID)
    case openFocus(sessionID: UUID)
    case openRoutine(routineID: UUID)
    case openTrack
    case openPlan

    static func resolve(_ hero: AdaptiveHeroSnapshot?) -> HomeNowAction {
        guard let hero else { return .pick }
        switch hero.priority {
        case .activeFocus:
            return hero.sourceID.map { HomeNowAction.openFocus(sessionID: $0) } ?? .openPlan
        case .urgentPlannedWork, .generalFocus:
            // The "Pick what's next" hero names no task; Plan is where to choose one.
            return hero.sourceID.map { HomeNowAction.startFocus(taskID: $0) } ?? .openPlan
        case .timedRoutine:
            return hero.sourceID.map { HomeNowAction.openRoutine(routineID: $0) } ?? .openTrack
        case .safetySensitiveCare:
            return .openTrack
        case .fixedCommitment, .recovery:
            return .openPlan
        }
    }
}

/// Splits Home's hero and its provider suggestions between the Now card and
/// the Suggestions section, so nothing is lost and nothing appears twice.
struct HomeNowPresentation: Equatable {
    enum Lead: Equatable {
        case focusWidget
        case contextCard(HomeContextCandidate)
    }

    static let maximumSuggestions = 3

    let hero: AdaptiveHeroSnapshot?
    let candidates: [HomeContextCandidate]
    let lowEnergy: Bool

    /// The hero leads and a suggestion never replaces it. Two cases keep the
    /// context card: a dose, which has been through the sensitive-content
    /// filter only as a candidate, and Low Energy's own small step when there
    /// is no task to start or session to return to.
    var lead: Lead {
        guard let first = candidates.first else { return .focusWidget }
        switch HomeNowAction.resolve(hero) {
        case .startFocus, .openFocus:
            return .focusWidget
        case .pick:
            return .contextCard(first)
        case .openRoutine, .openTrack, .openPlan:
            return lowEnergy || hero?.priority == .safetySensitiveCare ? .contextCard(first) : .focusWidget
        }
    }

    /// Low Energy shows one step and no list, as its section budget says.
    var suggestions: [HomeContextCandidate] {
        guard lowEnergy == false else { return [] }
        let remaining: [HomeContextCandidate] = switch lead {
        case .contextCard: Array(candidates.dropFirst())
        case .focusWidget: candidates.filter { isAboutHero($0) == false }
        }
        return Array(remaining.prefix(Self.maximumSuggestions))
    }

    /// Whether the top card holds something to do, rather than asking for it.
    var hasNextStep: Bool {
        switch lead {
        case .contextCard: true
        case .focusWidget: hero.map { $0.id != HomeLifeOSProjectionStore.chooseFocusID } ?? false
        }
    }

    /// Which heroes also travel as context candidates: a dose, for the
    /// sensitive-content filter, and any hero in Low Energy, whose small step
    /// is built from it.
    static func heroBecomesCandidate(_ priority: AdaptiveHeroPriority, lowEnergy: Bool) -> Bool {
        lowEnergy || priority == .safetySensitiveCare
    }

    /// Providers name the same task, routine or event as "source:identifier",
    /// and Low Energy's small step, which outlasts a mode change until the next
    /// refresh, as "low-energy-small-action:hero".
    private func isAboutHero(_ candidate: HomeContextCandidate) -> Bool {
        guard let hero else { return false }
        if candidate.id == "planning-\(hero.id)" || candidate.id.hasSuffix(":\(hero.id)") { return true }
        return hero.sourceID.map { candidate.id.hasSuffix(":\($0.uuidString)") } ?? false
    }
}

extension AdaptiveHome {
    var nowPresentation: HomeNowPresentation {
        HomeNowPresentation(
            hero: lifeOSStore.heroSnapshot,
            candidates: store.contextSelection.candidates,
            lowEnergy: router.dashboardMode == .lowEnergy
        )
    }
}

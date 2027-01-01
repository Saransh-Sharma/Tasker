import Foundation
import LifeBoardDomain

/// The local assistant is independent of provider setup, consent and the profile.
/// One versioned value means previews and cancelled sheets never leak into Home.
struct FolioSidekickIdentity: Equatable, Sendable {
    struct Character: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let personality: String
        let colors: [String]
        let eyes: String
        let finish: String
        let legacy: AssistantMascotID?

        init(_ shape: String, _ name: String, _ personality: String, _ first: String,
             _ second: String, _ eyes: String, _ finish: String, _ legacy: AssistantMascotID? = nil) {
            id = shape
            self.name = name
            self.personality = personality
            colors = [first, second]
            self.eyes = eyes
            self.finish = finish
            self.legacy = legacy
        }
    }

    enum Reactions: String, CaseIterable, Sendable {
        case quiet, ambient, playful
    }

    static let preference = "lifeboard.sidekick.v1"
    static let didChange = Notification.Name("lifeboard.sidekick.didChange")
    static let finishes = ["gloss", "pearl", "matte", "plush", "crochet", "fuzz", "glass", "flat"]
    static let eyeStyles = ["pill", "dot", "oval", "tall", "big", "block"]

    // Keep this order in sync with BotijoPreviews.png. Rows are shapes, columns are finishes.
    static let cast: [Character] = [
        .init("flower", "Eva", "Steady", "peach", "tangerine", "pill", "gloss", .eva),
        .init("cloud", "Mist", "Gentle", "milk", "sky", "dot", "plush", .cloudlet),
        .init("pebble", "Finn", "Relaxed", "teal", "mint", "oval", "glass", .dude),
        .init("diamond", "Flint", "Direct", "cobalt", "sky", "block", "pearl", .elon),
        .init("star", "Friday", "Bright", "honey", "peach", "tall", "gloss", .friday),
        .init("triangle", "Dash", "Decisive", "cherry", "tangerine", "big", "matte", .johnny),
        .init("drop", "Muse", "Reflective", "lilac", "grape", "dot", "glass", .maddie),
        .init("squircle", "Clip", "Organized", "mint", "leaf", "pill", "matte", .paperclip),
        .init("cat", "Pip", "Playful", "bubblegum", "rose", "big", "plush", .punch),
        .init("bear", "Scout", "Practical", "honey", "tangerine", "dot", "crochet", .retriever),
        .init("hexagon", "Sato", "Step by step", "teal", "sky", "tall", "pearl", .sato),
        .init("egg", "Reed", "Selective", "milk", "peach", "pill", "pearl", .steve),
        .init("ghost", "Theo", "Action oriented", "grape", "lilac", "oval", "gloss", .theo),
        .init("bunny", "Sunny", "Encouraging", "honey", "rose", "big", "plush", .yesman),
        .init("circle", "Sol", "Calm", "honey", "tangerine", "dot", "gloss"),
        .init("pill", "Bean", "Warm", "rose", "peach", "tall", "fuzz"),
        .init("clover", "Fern", "Curious", "lime", "leaf", "oval", "pearl"),
        .init("heart", "Romy", "Kind", "rose", "cherry", "big", "glass")
    ]

    let character: Character
    var finish: String
    var eyes: String
    var reactions: Reactions
    var name: String { character.name }
    var shape: String { character.id }

    init(_ character: Character, reactions: Reactions = .ambient) {
        self.character = character
        finish = character.finish
        eyes = character.eyes
        self.reactions = reactions
    }

    static func legacy(_ id: AssistantMascotID) -> Self {
        Self(cast.first { $0.legacy == id } ?? cast[0])
    }

    static func confirmed(in defaults: UserDefaults = .standard) -> Self? {
        guard let fields = defaults.dictionary(forKey: preference),
              fields["version"] as? Int == 1,
              let character = cast.first(where: { $0.id == fields["shape"] as? String }) else { return nil }
        var selection = Self(character)
        if let finish = fields["finish"] as? String, finishes.contains(finish) { selection.finish = finish }
        if let eyes = fields["eyes"] as? String, eyeStyles.contains(eyes) { selection.eyes = eyes }
        selection.reactions = Reactions(rawValue: fields["reactions"] as? String ?? "") ?? .ambient
        return selection
    }

    static var current: Self {
        confirmed() ?? legacy(WorkspacePreferencesStore.shared.load().chiefOfStaffMascotID)
    }

    func confirm(in defaults: UserDefaults = .standard) {
        defaults.set(["version": 1, "shape": shape, "finish": finish, "eyes": eyes,
                      "reactions": reactions.rawValue] as [String: Any], forKey: Self.preference)
        if defaults === UserDefaults.standard {
            NotificationCenter.default.post(name: Self.didChange, object: nil)
        }
    }
}

/// Keep private text, health data and user-supplied strings outside the renderer.
struct FolioSidekickPose: Equatable, Sendable {
    static let states: Set<String> = [
        "idle", "awake", "listening", "thinking", "reading", "searching", "working", "writing",
        "waiting", "error", "warning", "offline", "sleeping", "angry", "sad", "happy", "love", "success", "excited"
    ]
    static let badges = [
        "question": "Awaiting a choice", "warning": "Check this conflict", "dot": "Listening",
        "success": "Completed", "error": "Unavailable", "info": "Details available",
        "exclamation": "Earlier tasks to review"
    ]

    let state: String
    let badge: String
    let gesture: String?
    let follows: Bool
    let animate: Bool

    init(state: String, badge: String, reactions: FolioSidekickIdentity.Reactions,
         isMood: Bool, motion: Bool, gesture: String? = nil) {
        let quiet = reactions == .quiet && !isMood
        let resolved = quiet ? "sleeping" : (Self.states.contains(state) ? state : "idle")
        self.state = resolved
        self.badge = isMood || resolved == "sleeping" || Self.badges[badge] == nil ? "none" : badge
        animate = motion && !quiet && !isMood
        follows = animate && resolved != "sleeping"
        if !animate {
            self.gesture = nil
        } else if let gesture, ["hop", "nod", "shake", "wink", "spin", "flip", "pop", "gasp", "sigh"].contains(gesture) {
            self.gesture = gesture
        } else {
            self.gesture = switch resolved {
            case "success": reactions == .playful ? "wink" : "nod"
            case "excited": reactions == .playful ? "flip" : "hop"
            case "error": "shake"
            default: nil
            }
        }
    }
}

enum FolioFeeling: Int, CaseIterable, Identifiable, Sendable {
    case awful, bad, fine, good, wonderful
    var id: Int { rawValue }
    var word: String {
        switch self {
        case .awful: String(localized: "Awful")
        case .bad: String(localized: "Bad")
        case .fine: String(localized: "Fine")
        case .good: String(localized: "Good")
        case .wonderful: String(localized: "Wonderful")
        }
    }
    // A stable prompt ID distinguishes the five-stop question from legacy moods.
    // The existing reason field remains available for a later follow-up.
    var promptID: String { ["mood.v1.awful", "mood.v1.bad", "mood.v1.fine", "mood.v1.good", "mood.v1.wonderful"][rawValue] }

    static func read(_ id: String?) -> Self? { allCases.first { $0.promptID == id } }

    static func word(for mood: JournalMood) -> String {
        allCases.first { $0.mood == mood }?.word ?? mood.displayName
    }

    var pose: String { ["angry", "sad", "idle", "happy", "love"][rawValue] }
    var mood: JournalMood { [JournalMood.angry, .sad, .none, .happy, .excited][rawValue] }
}

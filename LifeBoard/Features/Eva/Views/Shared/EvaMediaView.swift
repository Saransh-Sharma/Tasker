import Combine
import SwiftUI

#if os(iOS) || os(visionOS)
import Lottie
#elseif os(macOS)
import AppKit
#endif


struct AssistantMascotPersona: Identifiable, Equatable, Sendable {
    let id: AssistantMascotID
    let displayName: String
    let shortDescription: String
    let resourceFolderName: String?
    let usesSprites: Bool

    static let all: [AssistantMascotPersona] = [
        AssistantMascotPersona(id: .eva, displayName: "Eva", shortDescription: String(localized: "Clear, steady planning help."), resourceFolderName: nil, usesSprites: false),
        AssistantMascotPersona(id: .cloudlet, displayName: "Cloudlet", shortDescription: String(localized: "Light, simple prompts."), resourceFolderName: "Cloudlet", usesSprites: true),
        AssistantMascotPersona(id: .dude, displayName: "Dude", shortDescription: String(localized: "Relaxed and easygoing."), resourceFolderName: "Dude", usesSprites: true),
        AssistantMascotPersona(id: .elon, displayName: "Elon", shortDescription: String(localized: "Blunt, fast, first-principles."), resourceFolderName: "Elon", usesSprites: true),
        AssistantMascotPersona(id: .friday, displayName: "Friday", shortDescription: String(localized: "Bright and direct."), resourceFolderName: "Friday", usesSprites: true),
        AssistantMascotPersona(id: .johnny, displayName: "Johnny", shortDescription: String(localized: "High energy, decisive."), resourceFolderName: "Johnny", usesSprites: true),
        AssistantMascotPersona(id: .maddie, displayName: "Maddie", shortDescription: String(localized: "Thoughtful and reflective."), resourceFolderName: "Maddie", usesSprites: true),
        AssistantMascotPersona(id: .paperclip, displayName: "Paperclip", shortDescription: String(localized: "Tidy lists and loose ends."), resourceFolderName: "Paperclip", usesSprites: true),
        AssistantMascotPersona(id: .punch, displayName: "Punch", shortDescription: String(localized: "Playful help getting unstuck."), resourceFolderName: "Punch", usesSprites: true),
        AssistantMascotPersona(id: .retriever, displayName: "Retriever", shortDescription: String(localized: "Fetches your next task."), resourceFolderName: "Retriever", usesSprites: true),
        AssistantMascotPersona(id: .sato, displayName: "Sato", shortDescription: String(localized: "Turns complexity into next steps."), resourceFolderName: "Sato", usesSprites: true),
        AssistantMascotPersona(id: .steve, displayName: "Steve", shortDescription: String(localized: "Crisp, product-minded priorities."), resourceFolderName: "Steve", usesSprites: true),
        AssistantMascotPersona(id: .theo, displayName: "Theo", shortDescription: String(localized: "Turns ideas into action."), resourceFolderName: "Theo", usesSprites: true),
        AssistantMascotPersona(id: .yesman, displayName: "YesMan", shortDescription: String(localized: "Cheerful and encouraging."), resourceFolderName: "YesMan", usesSprites: true)
    ]

    static func persona(for id: AssistantMascotID) -> AssistantMascotPersona {
        all.first { $0.id == id } ?? all[0]
    }
}

struct AssistantIdentitySnapshot: Equatable {
    let mascotID: AssistantMascotID
    let persona: AssistantMascotPersona
    let sidekick: FolioSidekickIdentity?

    init(mascotID: AssistantMascotID) {
        self.mascotID = mascotID
        self.persona = AssistantMascotPersona.persona(for: mascotID)
        self.sidekick = .confirmed()
    }

    /// The persona the person chose, read where no `AssistantIdentityModel`
    /// is in scope. Copy names the assistant through this, never "EVA".
    static var current: AssistantIdentitySnapshot {
        AssistantIdentitySnapshot(mascotID: WorkspacePreferencesStore.shared.load().chiefOfStaffMascotID)
    }

    var displayName: String { sidekick?.name ?? persona.displayName }
    var uppercaseName: String { displayName.uppercased() }
    var askAction: String { "Ask \(displayName)" }
    var openAction: String { "Open \(displayName)" }
    var readyStatus: String { "\(displayName) is ready" }
}

final class AssistantIdentityModel: ObservableObject {
    @Published var snapshot: AssistantIdentitySnapshot

    private let workspacePreferencesStore: WorkspacePreferencesStore
    private var cancellable: AnyCancellable?

    init(workspacePreferencesStore: WorkspacePreferencesStore = .shared) {
        self.workspacePreferencesStore = workspacePreferencesStore
        self.snapshot = AssistantIdentitySnapshot(
            mascotID: workspacePreferencesStore.load().chiefOfStaffMascotID
        )
        self.cancellable = NotificationCenter.default.publisher(for: WorkspacePreferencesStore.didChangeNotification)
            .merge(with: NotificationCenter.default.publisher(for: FolioSidekickIdentity.didChange))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                guard let self else { return }
                if let preferences = notification.object as? WorkspacePreferences {
                    self.snapshot = AssistantIdentitySnapshot(mascotID: preferences.chiefOfStaffMascotID)
                } else {
                    self.snapshot = AssistantIdentitySnapshot(
                        mascotID: self.workspacePreferencesStore.load().chiefOfStaffMascotID
                    )
                }
            }
    }
}

enum AssistantIdentityText {
    static func snapshot(for id: AssistantMascotID) -> AssistantIdentitySnapshot {
        AssistantIdentitySnapshot(mascotID: id)
    }

    static func currentSnapshot() -> AssistantIdentitySnapshot {
        AssistantIdentitySnapshot(mascotID: WorkspacePreferencesStore.shared.load().chiefOfStaffMascotID)
    }

    static func displayName(for id: AssistantMascotID) -> String {
        AssistantMascotPersona.persona(for: id).displayName
    }

    static func displayName(for snapshot: AssistantIdentitySnapshot) -> String {
        snapshot.displayName
    }

    static func uppercaseName(for id: AssistantMascotID) -> String {
        displayName(for: id).uppercased()
    }

    static func uppercaseName(for snapshot: AssistantIdentitySnapshot) -> String {
        snapshot.uppercaseName
    }

    static func askAction(for id: AssistantMascotID) -> String {
        "Ask \(displayName(for: id))"
    }

    static func askAction(for snapshot: AssistantIdentitySnapshot) -> String {
        snapshot.askAction
    }

    static func openAction(for id: AssistantMascotID) -> String {
        "Open \(displayName(for: id))"
    }

    static func openAction(for snapshot: AssistantIdentitySnapshot) -> String {
        snapshot.openAction
    }

    static func readyStatus(for id: AssistantMascotID) -> String {
        "\(displayName(for: id)) is ready"
    }

    static func readyStatus(for snapshot: AssistantIdentitySnapshot) -> String {
        snapshot.readyStatus
    }

}

enum MascotAnimation: String, CaseIterable, Equatable, Sendable {
    case idle
    case runRight
    case runLeft
    case waving
    case jumping
    case failed
    case waiting
    case running
    case review

    var rowIndex: Int {
        switch self {
        case .idle: return 0
        case .runRight: return 1
        case .runLeft: return 2
        case .waving: return 3
        case .jumping: return 4
        case .failed: return 5
        case .waiting: return 6
        case .running: return 7
        case .review: return 8
        }
    }

    var frameCount: Int {
        switch self {
        case .idle: return 6
        case .runRight, .runLeft: return 8
        case .waving: return 4
        case .jumping: return 5
        case .failed: return 8
        case .waiting, .running, .review: return 6
        }
    }
}

enum EvaMediaAsset {
    static let introLottieName = "EvaLottie00-lite"
}

enum EvaMascotAsset: String, CaseIterable, Equatable {
    case neutral = "eva_neutral"
    case pointRight = "eva_point_right"
    case pointLeft = "eva_point_left"
    case celebration = "eva_celebration"
    case clipboard = "eva_clipboard"
    case calendar = "eva_calendar"
    case pencil = "eva_pencil"
    case thinking = "eva_thinking"
    case excited = "eva_excited"
    case focused = "eva_focused"
    case surprised = "eva_surprised"
    case sleepy = "eva_sleepy"
    case worried = "eva_worried"
    case meditate = "eva_meditate"
    case running = "eva_running"
    case sitting = "eva_sitting"
    case idea = "eva_idea"
    case peek = "eva_peek"
}

enum EvaMascotSize: Equatable {
    case avatar
    case chip
    case inline
    case card
    case hero
    case custom(CGFloat)

    var points: CGFloat {
        switch self {
        case .avatar:
            return 40
        case .chip:
            return 32
        case .inline:
            return 56
        case .card:
            return 104
        case .hero:
            return 184
        case .custom(let points):
            return points
        }
    }
}

enum EvaMascotPlacement: Equatable {
    case onboardingWelcome
    case onboardingNextStep
    case onboardingEvaValue
    case onboardingCaptureSetup
    case onboardingProcessing
    case onboardingCalendarPermission
    case onboardingNotificationPermission
    case onboardingSuccess
    case chatEmptyHeader
    case chatHelp
    case chatThinking
    case chiefOfStaffGuide
    case dayOverview
    case proposalReview
    case proposalApplied
    case homeEntry
    case focusRationale
    case homeInsight
    case homeOverload
    case calendarPlanning
    case calendarConflict
    case calendarRescheduleThinking
    case taskCapture
    case taskTriage
    case taskDeadlineRisk
    case habitEmpty
    case habitWin
    case habitRecovery
    case habitStreakWin
    case habitMilestone
    case weeklyReflection
    case weeklyChecklist
    case weeklySuggestion
    case weeklyComplete
    case restReminder
    case focusStart
    case focusNextAction
    case focusComplete
    case settingsIdentity
    case timelineEmptySchedule
    case timelineConflict
    case timelineFreeSlot
    case timelineStartPlan
    case featureDiscovery
}

enum EvaMascotPlacementResolver {
    static func asset(for placement: EvaMascotPlacement) -> EvaMascotAsset {
        switch placement {
        case .chatEmptyHeader, .homeEntry, .settingsIdentity:
            return .neutral
        case .onboardingWelcome, .habitEmpty:
            return .sitting
        case .onboardingNextStep:
            return .pointRight
        case .featureDiscovery:
            return .pointLeft
        case .chatHelp, .onboardingNotificationPermission:
            return .peek
        case .chatThinking, .onboardingProcessing, .calendarRescheduleThinking:
            return .thinking
        case .chiefOfStaffGuide, .proposalReview, .taskTriage, .weeklyChecklist, .onboardingEvaValue:
            return .clipboard
        case .dayOverview, .homeInsight, .weeklySuggestion:
            return .idea
        case .proposalApplied, .habitWin, .weeklyComplete, .focusComplete, .habitStreakWin:
            return .celebration
        case .onboardingSuccess, .habitMilestone:
            return .excited
        case .focusRationale, .focusNextAction:
            return .focused
        case .homeOverload, .habitRecovery, .taskDeadlineRisk:
            return .worried
        case .calendarPlanning, .onboardingCalendarPermission, .timelineEmptySchedule:
            return .calendar
        case .calendarConflict, .timelineConflict, .timelineFreeSlot:
            return .surprised
        case .taskCapture, .onboardingCaptureSetup:
            return .pencil
        case .weeklyReflection:
            return .meditate
        case .restReminder:
            return .sleepy
        case .focusStart, .timelineStartPlan:
            return .running
        }
    }

    static func animation(for placement: EvaMascotPlacement) -> MascotAnimation {
        switch placement {
        case .chatEmptyHeader, .homeEntry, .settingsIdentity, .onboardingWelcome, .habitEmpty, .restReminder:
            return .idle
        case .onboardingNextStep:
            return .runRight
        case .featureDiscovery:
            return .runLeft
        case .chatHelp, .onboardingNotificationPermission:
            return .waving
        case .proposalApplied, .habitWin, .weeklyComplete, .focusComplete, .habitStreakWin, .onboardingSuccess, .habitMilestone:
            return .jumping
        case .homeOverload, .habitRecovery, .taskDeadlineRisk:
            return .failed
        case .chatThinking, .onboardingProcessing, .calendarRescheduleThinking:
            return .waiting
        case .focusStart, .timelineStartPlan:
            return .running
        case .chiefOfStaffGuide, .proposalReview, .taskTriage, .weeklyChecklist, .onboardingEvaValue,
             .dayOverview, .homeInsight, .weeklySuggestion, .calendarPlanning, .onboardingCalendarPermission,
             .timelineEmptySchedule, .calendarConflict, .timelineConflict, .timelineFreeSlot, .taskCapture,
             .onboardingCaptureSetup, .weeklyReflection, .focusRationale, .focusNextAction:
            return .review
        }
    }
}

struct EvaMascotView: View {
    let asset: EvaMascotAsset
    let placement: EvaMascotPlacement?
    let mascotID: AssistantMascotID?
    let size: EvaMascotSize
    let decorative: Bool
    let accessibilityLabel: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sidekick = FolioSidekickIdentity.confirmed()
    @State private var selectedMascotID = WorkspacePreferencesStore.shared.load().chiefOfStaffMascotID

    init(
        _ asset: EvaMascotAsset,
        size: EvaMascotSize = .inline,
        decorative: Bool = true,
        accessibilityLabel: String = AssistantIdentityText.currentSnapshot().displayName,
        mascotID: AssistantMascotID? = nil
    ) {
        self.asset = asset
        self.placement = nil
        self.mascotID = mascotID
        self.size = size
        self.decorative = decorative
        self.accessibilityLabel = accessibilityLabel
    }

    init(
        placement: EvaMascotPlacement,
        size: EvaMascotSize = .inline,
        decorative: Bool = true,
        accessibilityLabel: String = AssistantIdentityText.currentSnapshot().displayName,
        mascotID: AssistantMascotID? = nil
    ) {
        self.asset = EvaMascotPlacementResolver.asset(for: placement)
        self.placement = placement
        self.mascotID = mascotID
        self.size = size
        self.decorative = decorative
        self.accessibilityLabel = accessibilityLabel
    }

    var body: some View {
        mascotBody
            .frame(width: size.points, height: size.points)
            .accessibilityHidden(decorative)
            .accessibilityLabel(accessibilityLabel)
            .onReceive(NotificationCenter.default.publisher(for: FolioSidekickIdentity.didChange)) { _ in
                sidekick = .confirmed()
            }
            .onReceive(NotificationCenter.default.publisher(for: WorkspacePreferencesStore.didChangeNotification)) { notification in
                guard mascotID == nil else { return }
                if let preferences = notification.object as? WorkspacePreferences {
                    selectedMascotID = preferences.chiefOfStaffMascotID
                } else {
                    selectedMascotID = WorkspacePreferencesStore.shared.load().chiefOfStaffMascotID
                }
            }
    }

    @ViewBuilder
    private var mascotBody: some View {
        let resolvedID = mascotID ?? selectedMascotID
        let persona = AssistantMascotPersona.persona(for: resolvedID)
        if sidekick != nil || FolioSidekickIdentity.legacy(resolvedID).name == persona.displayName {
            FolioSidekick(size: size.points, state: sidekickPose,
                          preview: sidekick == nil && mascotID != nil ? .legacy(resolvedID) : nil)
        } else if persona.usesSprites, let placement {
            MascotSpriteAnimationView(
                persona: persona,
                animation: EvaMascotPlacementResolver.animation(for: placement),
                animate: shouldAnimate(placement: placement)
            )
        } else if persona.usesSprites {
            MascotSpriteAnimationView(persona: persona, animation: .idle, animate: shouldAnimate(animation: .idle))
        } else {
            Image(asset.rawValue)
                .resizable()
                .interpolation(.high)
                .antialiased(true)
                .scaledToFit()
        }
    }

    private var sidekickPose: String {
        switch placement {
        case .focusComplete, .focusStart, .focusRationale, .focusNextAction, .restReminder: "sleeping"
        case .chatThinking, .onboardingProcessing, .calendarRescheduleThinking: "thinking"
        case .proposalApplied, .habitWin, .weeklyComplete: "success"
        case .onboardingSuccess, .habitMilestone, .habitStreakWin: "excited"
        case .calendarConflict, .timelineConflict, .homeOverload: "warning"
        case .proposalReview, .weeklyChecklist, .taskTriage: "reading"
        case .taskCapture: "writing"
        default: "idle"
        }
    }

    private func shouldAnimate(placement: EvaMascotPlacement) -> Bool {
        guard MotionOverride.resolve(reduceMotion) == false else { return false }
        let animation = EvaMascotPlacementResolver.animation(for: placement)
        if size.points >= EvaMascotSize.inline.points { return true }
        switch animation {
        case .waiting, .running, .review, .jumping, .failed:
            return true
        case .idle, .runRight, .runLeft, .waving:
            return false
        }
    }

    private func shouldAnimate(animation: MascotAnimation) -> Bool {
        guard MotionOverride.resolve(reduceMotion) == false else { return false }
        if size.points >= EvaMascotSize.inline.points { return true }
        return animation == .waiting || animation == .running
    }
}

struct MascotPersonaSelector: View {
    let selectedID: AssistantMascotID
    var title: String = String(localized: "Choose a persona")
    var subtitle: String = String(localized: "Changes the name and look app-wide.")
    var cardAccessibilityPrefix: String
    let onSelect: (AssistantMascotID) -> Void

    private let columns = [
        GridItem(.adaptive(minimum: 138), spacing: 12, alignment: .top)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.lifeboard(.bodyStrong))
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                Text(subtitle)
                    .font(.lifeboard(.caption1))
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(AssistantMascotPersona.all) { persona in
                    Button {
                        onSelect(persona.id)
                    } label: {
                        MascotPersonaChoiceContent(
                            persona: persona,
                            isSelected: persona.id == selectedID
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("\(cardAccessibilityPrefix).\(persona.id.rawValue)")
                    .accessibilityLabel(persona.displayName)
                    .accessibilityValue(persona.id == selectedID ? "selected" : "not selected")
                }
            }
        }
    }
}

private struct MascotPersonaChoiceContent: View {
    let persona: AssistantMascotPersona
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.lifeboard(.accentWash))
                    EvaMascotView(
                        placement: .settingsIdentity,
                        size: .custom(42),
                        accessibilityLabel: persona.displayName,
                        mascotID: persona.id
                    )
                }
                .frame(width: 52, height: 52)

                Spacer(minLength: 0)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .lifeboardFont(.title2)
                    .foregroundStyle(isSelected ? Color.lifeboard(.accentPrimary) : Color.lifeboard(.textTertiary))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(persona.displayName)
                    .font(.lifeboard(.bodyStrong))
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .lineLimit(1)
                Text(persona.shortDescription)
                    .font(.lifeboard(.caption2))
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 142, alignment: .topLeading)
        .background(Color.lifeboard(.surfaceSecondary), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(isSelected ? Color.lifeboard(.accentPrimary) : Color.lifeboard(.strokeHairline), lineWidth: isSelected ? 1.5 : 1)
        )
    }
}

#if os(iOS) || os(visionOS)
struct EvaLoopingLottieView: UIViewRepresentable {
    let animationName: String
    var play = true
    var quiet = false

    func makeUIView(context: Context) -> LottieAnimationView {
        let configuration = LottieConfiguration(renderingEngine: .coreAnimation)
        let animationView = LottieAnimationView(name: animationName, configuration: configuration)
        animationView.loopMode = .loop
        animationView.contentMode = .scaleAspectFit
        animationView.animationSpeed = quiet ? 0.5 : 1
        if play { animationView.play() }
        return animationView
    }

    func updateUIView(_ uiView: LottieAnimationView, context: Context) {
        uiView.animationSpeed = quiet ? 0.5 : 1
        if play && !uiView.isAnimationPlaying { uiView.play() }
        if !play && uiView.isAnimationPlaying { uiView.pause() }
    }

    static func dismantleUIView(_ uiView: LottieAnimationView, coordinator: ()) {
        uiView.stop()
    }
}
#endif

struct EvaLoopingLottieContainer: View {
    let size: CGFloat
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.lifeBoardRootActivity) private var activity
    @Environment(\.ambientActivityClock) private var clock
    @Environment(PresentationPreferences.self) private var preferences: PresentationPreferences?
    @State private var visible = true
    @State private var powerRevision = 0

    private var play: Bool {
        _ = powerRevision
        return visible && scenePhase == .active && activity.performsContinuousWork
            && clock?.isCovered != true && !HomeReferenceClock.freezesArtwork
            && AmbientRenderingPolicy.resolve(requestedTier: preferences?.renderingTier ?? .ambient2D,
                comfortProfile: preferences?.comfortProfile ?? .balanced,
                reduceMotion: reduceMotion).allowsIdleMotion
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .fill(EvaChatSunriseGlass.assistantSurface)
                .overlay(Circle().stroke(Color.lifeboard(.strokeHairline), lineWidth: 1))
            if reduceMotion {
                Image(systemName: "sparkles")
                    .font(.system(size: size * 0.3, weight: .medium))
                    .foregroundStyle(Color.lifeboard(.accentPrimary))
            } else {
                #if os(iOS) || os(visionOS)
                EvaLoopingLottieView(animationName: EvaMediaAsset.introLottieName,
                                     play: play, quiet: ProcessInfo.processInfo.isLowPowerModeEnabled || clock?.streaming == true)
                    .frame(width: size * 0.72, height: size * 0.72)
                #else
                Image(systemName: "sparkles")
                    .font(.system(size: size * 0.3, weight: .medium))
                    .foregroundStyle(Color.lifeboard(.accentPrimary))
                #endif
            }
        }
        // `EvaLoopingLottieView` is a `UIViewRepresentable`, and `LottieAnimationView`
        // reports the animation's natural size as its intrinsic size. That sized the
        // ZStack — and so the `Circle` behind it — to the artwork rather than to
        // `size`; the outer frame only *reported* `size`, because frames do not clip.
        // The result was a several-hundred-point disc drawn behind Eva's empty state.
        .frame(width: size, height: size).clipShape(Circle())
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in powerRevision &+= 1 }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in powerRevision &+= 1 }
    }
}

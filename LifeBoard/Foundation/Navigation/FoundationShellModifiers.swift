import SwiftUI
import SwiftData
import UIKit
import VisionKit

/// The shell's overlay layer plus the become-interactive announcement, lifted
/// out of `FoundationShell.body`.
///
/// Kept as one modifier in the original position so the chain's order is
/// unchanged — these sit between the sheet chain and the lifecycle observers,
/// and overlay order decides what draws on top.
/// The shell's presentation chain, lifted out of `FoundationShell.body`.
///
/// Every sheet, the scanner cover and the router alert, kept together and in the
/// original position. Presentation-modifier order decides which surface wins
/// when two are requested in the same runloop turn, so this block is moved
/// verbatim rather than regrouped.
struct ShellSheets: ViewModifier {
    let runtime: FoundationCoordinator
    let phaseIIRepository: any PhaseIIRepository
    let planningRepository: CoreDataPlanningRepository
    let trackFoundationRepository: CoreDataTrackFoundationRepository
    let routineLinkedMutationApplier: any RoutineLinkedMutationApplying
    let lifeBoardMutationCoordinator: MutationCoordinator
    let lifeThreadComposer: LifeThreadComposerCoordinator
    let capturePresentationBinding: Binding<Bool>
    let onAddCardToHome: (DashboardWidgetKind, WidgetSizePreset, Destination) -> Void
    let router: AppRouter
    @Binding var lifeBoardActionReceipt: ActionReceipt?
    @Binding var homeCardPlacementRequest: HomeCardPlacementRequest?
    @Binding var showsComposerAudioCapture: Bool
    @Binding var composerAudioStore: JournalStore?
    @Binding var showsDocumentScanner: Bool
    @Binding var scannedDraft: ScannedDraft?
    /// Builds the Eva root for the sheet; the shell owns the repositories.
    var makeEvaSheet: (EvaSheetRequest) -> AnyView = { _ in AnyView(EmptyView()) }
    @State private var showsContextualHealth = false
    @State private var focusesComposerAfterScan = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The Apple Health invitation belongs to the two roots that show health
    /// data, and only at the root, never over a pushed screen.
    private var showsHealthInvitation: Bool {
        guard PermissionPrimingCoordinator.shared.healthInvitation != nil else { return false }
        let root = router.selectedDestination
        guard root == .home || root == .track else { return false }
        return router.path(for: root).isEmpty
    }

    func body(content: Content) -> some View {
        @Bindable var router = router
        return content
            .sheet(isPresented: capturePresentationBinding) {
                PresentationScaffold(mode: .editor, readableWidth: 720) {
                    if let request = runtime.captureRouter.activeRequest {
                        CaptureSheet(
                            request: request,
                            phaseIIRepository: phaseIIRepository,
                            planningRepository: planningRepository,
                            trackFoundationRepository: trackFoundationRepository,
                            routineLinkedMutationApplier: routineLinkedMutationApplier,
                            mutationCoordinator: lifeBoardMutationCoordinator,
                            onReceipt: { receipt in lifeBoardActionReceipt = receipt },
                            onCaptureSaved: {
                                // Clear only the draft this capture came from; a
                                // draft typed since then stays.
                                guard let seedText = request.captureSeed?.rawText ?? request.prefilledText else { return }
                                let draft = lifeThreadComposer.draftText.trimmingCharacters(in: .whitespacesAndNewlines)
                                if draft == seedText.trimmingCharacters(in: .whitespacesAndNewlines) {
                                    lifeThreadComposer.dismissDraft()
                                }
                            },
                            onClose: { runtime.captureRouter.cancelActiveRequest() },
                            onOpenHabitBoard: {
                                runtime.captureRouter.completeActiveRequest()
                                runtime.router.push(.habitBoard, in: .track)
                            }
                        )
                    }
                }
            }
            .sheet(item: $homeCardPlacementRequest) { request in
                PresentationScaffold(mode: .utility, readableWidth: 640) {
                    if let descriptor = DefaultDashboardWidgetRegistry.shared.descriptor(for: request.kind) {
                        HomeCardPlacementSheet(
                            descriptor: descriptor,
                            destination: request.destination,
                            onCancel: { homeCardPlacementRequest = nil },
                            onAdd: { size in
                                homeCardPlacementRequest = nil
                                onAddCardToHome(request.kind, size, request.destination)
                            }
                        )
                    }
                }
            }
            .sheet(isPresented: $showsComposerAudioCapture, onDismiss: {
                if lifeThreadComposer.state == .recording { lifeThreadComposer.returnToEditing() }
            }) {
                PresentationScaffold(mode: .editor, readableWidth: 720) {
                    if let store = composerAudioStore {
                        NavigationStack {
                            JournalAudioCapture(
                            onSave: { path, duration, transcription in
                                if store.allDays.isEmpty { await store.load() }
                                return await store.appendAudio(
                                    relativePath: path,
                                    duration: duration,
                                    transcription: transcription
                                )
                            },
                            onTranscription: { path, text in
                                await store.updateAudioTranscription(relativePath: path, text: text)
                            },
                            onDiscard: { path in
                                await store.discardAudio(relativePath: path)
                            }
                        )
                            .navigationTitle("Voice note")
                            .navigationBarTitleDisplayMode(.inline)
                        }
                        .presentationDetents([.medium, .large])
                    } else {
                        // Without this the sheet presented completely empty with no
                        // way to tell whether it was broken or still working. The
                        // store is built synchronously in `beginComposerAudioCapture`,
                        // so reaching here means the state write had not landed when
                        // the sheet body first evaluated — recoverable, so it rebuilds
                        // the store rather than stranding the recording the user came
                        // here to make.
                        NavigationStack {
                            VStack(spacing: 12) {
                                ProgressView()
                                Text("Loading…")
                                    .font(.subheadline)
                                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .navigationTitle("Voice note")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button("Cancel") { showsComposerAudioCapture = false }
                                        .keyboardShortcut(.cancelAction)
                                }
                            }
                            .task {
                                guard composerAudioStore == nil else { return }
                                composerAudioStore = JournalStore(repository: phaseIIRepository)
                            }
                        }
                        .presentationDetents([.medium, .large])
                        .accessibilityLabel("Loading…")
                    }
                }
            }
            .fullScreenCover(isPresented: $showsDocumentScanner) {
                DocumentScannerView(
                    completion: { result in
                        showsDocumentScanner = false
                        switch result {
                        case .success(let draft): scannedDraft = draft
                        case .failure(let error):
                            lifeThreadComposer.endScanning()
                            router.activeAlert = .init(
                                title: "Couldn’t read scan",
                                message: error.localizedDescription
                            )
                        }
                    },
                    cancellation: {
                        showsDocumentScanner = false
                        lifeThreadComposer.endScanning()
                    }
                )
                .ignoresSafeArea()
            }
            // Every way out of the review ends the scan. "Use" asks for the
            // keyboard from `onDismiss`: a focus write while the sheet still
            // covers the composer was dropped.
            .sheet(item: $scannedDraft, onDismiss: {
                lifeThreadComposer.endScanning()
                if focusesComposerAfterScan {
                    focusesComposerAfterScan = false
                    lifeThreadComposer.requestFocus()
                }
            }) { draft in
                PresentationScaffold(mode: .editor, readableWidth: 720) {
                    ScanReviewView(
                        draft: draft,
                        onUse: { text in
                            lifeThreadComposer.draftText = text
                            focusesComposerAfterScan = true
                            scannedDraft = nil
                        },
                        onCancel: { scannedDraft = nil }
                    )
                }
            }
            .sheet(item: Binding(
                get: { PermissionPrimingCoordinator.shared.pendingPrompt },
                set: { if $0 == nil { PermissionPrimingCoordinator.shared.decline() } }
            )) { prompt in
                PermissionPrimingSheet(
                    prompt: prompt,
                    onGrant: { domains in
                        Task { await PermissionPrimingCoordinator.shared.grant(healthDomains: domains) }
                    },
                    onDecline: { PermissionPrimingCoordinator.shared.decline() }
                )
            }
            // Only on the roots that show health data (Home and Track), not
            // over every tab and pushed screen.
            .safeAreaInset(edge: .top) {
              VStack(spacing: 8) {
                // Read-only mode is rare and important: the one banner that
                // shows on every root, so no edit silently fails.
                ReadOnlyModeBanner(onDetails: {
                    router.push(.settingsDetail(.recovery), in: router.selectedDestination)
                })
                if showsHealthInvitation {
                    HStack(spacing: 12) {
                        Label("Show Apple Health data", systemImage: "heart.text.square")
                            .lifeboardFont(.bodyStrong)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Connect") {
                            PermissionPrimingCoordinator.shared.dismissHealthInvitation(declined: false)
                            showsContextualHealth = true
                        }
                        .lifeboardFont(.buttonSmall)
                        .frame(minHeight: 44)
                        Button {
                            PermissionPrimingCoordinator.shared.dismissHealthInvitation(declined: true)
                        } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                        .accessibilityLabel("Not now")
                    }
                    .padding(.leading, 16)
                    .padding(.vertical, 4)
                    .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
                    .padding(.horizontal)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("health.contextual.invitation")
                }
              }
            }
            .animation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion), value: showsHealthInvitation)
            .sheet(isPresented: $showsContextualHealth) {
                HealthConnectionSheet(context: .init(.health, from: .track))
            }
            .alert(item: $router.activeAlert) { alert in
                Alert(title: Text(alert.title), message: Text(alert.message), dismissButton: .default(Text("OK")))
            }
            // Appended after every other presentation on purpose: modifier
            // order decides which surface wins in the same runloop turn, and
            // Eva must never pre-empt a capture or a scanner already opening.
            .sheet(item: $router.evaSheetRequest) { request in
                EvaSheetHost(
                    request: request,
                    originTitle: router.selectedDestination.title,
                    onClose: { router.closeEva() },
                    content: { makeEvaSheet(request) }
                )
            }
    }
}

struct ShellOverlays: ViewModifier {
    let runtime: FoundationCoordinator
    let homeViewModel: HomeViewModel
    let dashboardLayoutRepository: any DashboardLayoutRepository
    let planningRepository: CoreDataPlanningRepository
    let visualFixture: VisualFixture?
    let onDismissRescue: () -> Void
    @Binding var homeCardReceipt: HomeCardPlacementReceipt?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func dismissHomeCardReceipt() {
        withAnimation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion)) {
            homeCardReceipt = nil
        }
    }

    func body(content: Content) -> some View {
        content
            .task {
                // Announce once the shell is genuinely on screen so first run can be
                // presented. Previously this depended on the legacy Home controller
                // reaching its tasks face, which never happens when the adaptive Home
                // is the root — onboarding simply never appeared.
                NotificationCenter.default.post(name: .lifeboardShellDidBecomeInteractive, object: nil)
            }
            .overlay(alignment: .top) {
                if let receipt = homeCardReceipt {
                    HomeCardPlacementReceiptView(
                        receipt: receipt,
                        onView: {
                            runtime.router.activateRoot(.home)
                        },
                        onUndo: {
                            Task { @MainActor in
                                do {
                                    try await dashboardLayoutRepository.saveHome(receipt.transaction.undoLayout)
                                } catch {
                                    // The card is still on Home; say so rather
                                    // than letting the Undo look like it worked.
                                    Haptic.fail.play()
                                    runtime.router.activeAlert = .init(
                                        title: "Couldn’t undo",
                                        message: String(localized: "Remove the card from Edit Home.")
                                    )
                                }
                            }
                        },
                        // `ReceiptBar` calls this after Undo and View too.
                        onDismiss: dismissHomeCardReceipt
                    )
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(20)
                }
            }
            .overlay {
                if homeViewModel.overdueRescueLaunchCoordinator.presentation != nil {
                    OverdueRescuePresentationHost(
                        coordinator: homeViewModel.overdueRescueLaunchCoordinator,
                        projectsByID: Dictionary(uniqueKeysWithValues: homeViewModel.projects.map { ($0.id, $0) }),
                        bottomInset: 0,
                        onRetry: {
                            guard let context = homeViewModel.overdueRescueLaunchCoordinator.presentation else { return }
                            homeViewModel.launchOverdueRescue(context)
                        },
                        onUpdate: { request, completion in
                            Task { @MainActor in
                                homeViewModel.updateTask(taskID: request.id, request: request, completion: completion)
                            }
                        },
                        onDelete: { taskID, completion in
                            Task { @MainActor in
                                homeViewModel.deleteTask(taskID: taskID, scope: .single, completion: completion)
                            }
                        },
                        onRestore: { task, completion in
                            Task { @MainActor in
                                homeViewModel.restoreDeletedTaskSnapshot(task, completion: completion)
                            }
                        },
                        onApply: { mutations, completion in
                            Task { @MainActor in
                                homeViewModel.applyRescuePlan(mutations: mutations, completion: completion)
                            }
                        },
                        onUndo: { completion in
                            Task { @MainActor in homeViewModel.undoRescueRun(completion: completion) }
                        },
                        onSavePlanningMetadata: { metadata, completion in
                            Task {
                                do {
                                    try await planningRepository.saveTaskMetadata(metadata)
                                    completion(.success(()))
                                } catch {
                                    completion(.failure(error))
                                }
                            }
                        },
                        onTrack: { action, metadata in
                            homeViewModel.trackHomeInteraction(action: action, metadata: metadata)
                        },
                        onDismiss: onDismissRescue
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.992)))
                    .zIndex(90)
                }
            }
            .overlay {
                if let visualFixture, visualFixture.state != .populated {
                    VisualFixtureSurface(fixture: visualFixture)
                        .zIndex(100)
                }
            }
    }
}

struct ComposerToolStagger: ViewModifier {
    let index: Int
    let reduceMotion: Bool

    private static let perChipDelay: Double = 0.028
    private static let maximumDelay: Double = 0.22

    @State private var appeared = false

    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .scaleEffect(appeared ? 1 : 0.82, anchor: .bottomLeading)
            .offset(y: appeared ? 0 : 12)
            .onAppear {
                guard reduceMotion == false else {
                    appeared = true
                    return
                }
                let delay = min(Double(index) * Self.perChipDelay, Self.maximumDelay)
                withAnimation(MotionProfile.contentInsertion.animation(reduceMotion: reduceMotion)?.delay(delay)) {
                    appeared = true
                }
            }
    }
}

struct InteractiveGlassModifier: ViewModifier {
    let isEnabled: Bool
    let cornerRadius: CGFloat

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content.lifeBoardSystemGlass(
                .regular,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                interactive: true
            )
        } else {
            content
        }
    }
}

/// The one-shot lift a dock icon makes when its root becomes the current one.
///
/// A `matchedGeometryEffect` already slides the selected well between slots, but
/// the icon itself stayed inert, so arriving somewhere read as the background
/// moving rather than the destination responding. The phases run once per
/// selection — rest, lift, settle — so the icon acknowledges the tap and then
/// gets out of the way, rather than looping and pulling the eye back down.
struct DockLift: ViewModifier {
    let isSelected: Bool
    let reduceMotion: Bool

    enum Phase: CaseIterable {
        case rest, lift, settle

        var scale: Double {
            switch self {
            case .rest, .settle: 1
            case .lift: 1.18
            }
        }

        var offsetY: Double {
            switch self {
            case .rest, .settle: 0
            case .lift: -3
            }
        }
    }

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.phaseAnimator(Phase.allCases, trigger: isSelected) { view, phase in
                view
                    .scaleEffect(phase.scale)
                    .offset(y: phase.offsetY)
            } animation: { phase in
                switch phase {
                // Only reached with motion on (see the guard above).
                case .rest: MotionProfile.micro.animation(reduceMotion: false)
                case .lift: MotionProfile.press.animation(reduceMotion: false)
                case .settle: MotionProfile.selection.animation(reduceMotion: false)
                }
            }
        }
    }
}

/// Only exists in the opt-in performance process; never changes accessibility or power policy.
private struct FoundationPerformancePolicy: Equatable {
    let ready: Bool
    let description: String
}

struct FoundationPerformanceReadiness: View {
    let preferences: PresentationPreferences
    @Environment(\.lifeBoardShaderReadiness) private var shaderReady
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase

    // The legacy benchmark explicitly compares Balanced/Atmosphere.
    // The Depth lane observes the saved preference and never writes it.
    private var measureDepth: Bool {
        ProcessInfo.processInfo.arguments.contains("-LIFEBOARD_MEASURE_DEPTH")
    }

    private var policy: FoundationPerformancePolicy {
        let process = ProcessInfo.processInfo
        let motion = !LifeBoardAnimation.animationsDisabled(reduceMotion: reduceMotion) && UIView.areAnimationsEnabled
        let ready = motion && shaderReady && !reduceMotion && !reduceTransparency && !process.isLowPowerModeEnabled
            && process.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue
            && (measureDepth ? preferences.renderingTier == .enhanced3D && preferences.comfortProfile != .calm
                             : preferences.comfortProfile == .balanced && preferences.renderingTier == .ambient2D)
            && scenePhase == .active
        return FoundationPerformancePolicy(ready: ready, description:
            "motion=\(motion);shader=\(shaderReady);comfort=\(preferences.comfortProfile.rawValue);ambient=\(preferences.renderingTier.rawValue);lowPower=\(process.isLowPowerModeEnabled);thermal=\(process.thermalState.rawValue);reduceMotion=\(reduceMotion);reduceTransparency=\(reduceTransparency);maximumHz=\(UIScreen.main.maximumFramesPerSecond)")
    }

    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityIdentifier(policy.ready ? "foundation.performance.ready" : "foundation.performance.blocked")
            .accessibilityLabel(policy.description)
            .task {
                guard !measureDepth else { return }
                preferences.comfortProfile = .balanced
                preferences.renderingTier = .ambient2D
            }
            .onChange(of: policy, initial: true) { _, value in
                logInfo(event: "performance_render_policy", message: value.description, component: "performance")
            }
    }
}

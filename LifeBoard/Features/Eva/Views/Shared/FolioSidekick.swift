import Combine
import LifeBoardDomain
import LifeBoardTokens
import SwiftUI
import UIKit
import WebKit

/// The same actor is kept alive through pose, identity and size changes.
/// The only inputs to the local renderer are known visual tokens and gaze points.
struct FolioSidekick: View {
    let size: CGFloat
    var state = "idle"
    var badge = "none"
    var preview: FolioSidekickIdentity?
    var isMood = false
    var gesture: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @Environment(\.lifeBoardRootActivity) private var activity
    @Environment(\.ambientActivityClock) private var clock
    @State private var identity = FolioSidekickIdentity.current
    @State private var visible = true
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    init(size: CGFloat, state: String = "idle", badge: String = "none",
         preview: FolioSidekickIdentity? = nil, isMood: Bool = false, gesture: String? = nil) {
        self.size = size
        self.state = state
        self.badge = badge
        self.preview = preview
        self.isMood = isMood
        self.gesture = gesture
    }

    var body: some View {
        let choice = preview ?? identity
        let pose = FolioSidekickPose(
            state: state, badge: badge, reactions: choice.reactions, isMood: isMood,
            motion: !lowPower && !MotionOverride.resolve(reduceMotion) && !HomeReferenceClock.freezesArtwork,
            gesture: gesture
        )
        let active = visible && phase == .active && activity.performsContinuousWork && (preview != nil || isMood || clock?.isCovered != true)
        Group {
            if active {
                BotijoSurface(choice: choice, pose: pose)
            } else {
                FolioSidekickThumbnail(choice: choice)
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(choice.name)
        .accessibilityValue(FolioSidekickPose.badges[pose.badge] ?? "")
        .onAppear { visible = true; identity = .current }
        .onDisappear { visible = false }
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
        .onReceive(NotificationCenter.default.publisher(for: FolioSidekickIdentity.didChange)) { _ in identity = .current }
        .onReceive(NotificationCenter.default.publisher(for: WorkspacePreferencesStore.didChangeNotification)) { _ in identity = .current }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
}

/// The 18 × 8 atlas was rendered with the same library at rest. It also covers
/// cold startup and process loss, without a web view for each picker thumbnail.
struct FolioSidekickThumbnail: View {
    let choice: FolioSidekickIdentity
    private static let atlas = UIImage(named: "BotijoPreviews")?.cgImage

    static func image(for choice: FolioSidekickIdentity) -> UIImage? {
        guard let atlas, let row = FolioSidekickIdentity.cast.firstIndex(of: choice.character),
              let column = FolioSidekickIdentity.finishes.firstIndex(of: choice.finish) else { return nil }
        let w = CGFloat(atlas.width) / CGFloat(FolioSidekickIdentity.finishes.count)
        let h = CGFloat(atlas.height) / CGFloat(FolioSidekickIdentity.cast.count)
        guard let cell = atlas.cropping(to: CGRect(x: CGFloat(column) * w, y: CGFloat(row) * h,
                                                 width: w, height: h)) else { return nil }
        return UIImage(cgImage: cell)
    }

    var body: some View {
        if let image = Self.image(for: choice) {
            Image(uiImage: image).resizable().scaledToFit().accessibilityHidden(true)
        } else {
            Image(systemName: "face.smiling").resizable().scaledToFit().accessibilityHidden(true)
        }
    }
}

private struct BotijoSurface: UIViewRepresentable {
    let choice: FolioSidekickIdentity
    let pose: FolioSidekickPose

    func makeUIView(context: Context) -> BotijoHost { BotijoHost(frame: .zero) }
    func updateUIView(_ view: BotijoHost, context: Context) { view.apply(choice, pose) }
    static func dismantleUIView(_ view: BotijoHost, coordinator: ()) { view.suspend() }
}

@MainActor
private final class BotijoHost: UIView, WKNavigationDelegate, UIGestureRecognizerDelegate {
    // Meridian ReviewApp 055e6853e20af9b6950a306ebba0eb5213c2dc54.
    // Botijo © 2026 Sergio Zamarro, MIT. See the bundled Botijo-LICENSE.txt.
    private static let document: String? = {
        guard let url = Bundle.main.url(forResource: "botijo", withExtension: "js"),
              let script = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; connect-src 'none'">
        <style>body{margin:0;overflow:hidden;background:transparent}main{display:grid;place-items:center;position:absolute;inset:15%}svg{display:block}</style>
        </head><body><main></main><script>
        \(script)
        let actor;
        function render(options, gesture) {
            if (options.state==='awake') options.state=window.AWAKE;
            options.size='100%';
            options.interactive=false;
            options.badgeCorner='top-right';
            if (actor) actor.update(options);
            else actor=window.botijo(document.querySelector('main'),options);
            if (gesture) actor.play(gesture);
            return true;
        }
        </script></body></html>
        """
    }()

    private let still = UIImageView()
    private let web: WKWebView
    private var selection: FolioSidekickIdentity?
    private var pose: FolioSidekickPose?
    private var ready = false
    private var restoredOnce = false
    private weak var trackingWindow: UIWindow?
    private lazy var touches = SidekickTouchObserver(target: nil, action: nil)
    private lazy var hover = UIHoverGestureRecognizer(target: self, action: #selector(pointer(_:)))

    override init(frame: CGRect) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        web = WKWebView(frame: .zero, configuration: config)
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        still.contentMode = .scaleAspectFit
        web.navigationDelegate = self
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.isUserInteractionEnabled = false
        addSubview(still)
        addSubview(web)
        touches.cancelsTouchesInView = false
        touches.delaysTouchesBegan = false
        touches.delaysTouchesEnded = false
        touches.requiresExclusiveTouchType = false
        touches.observed = { [weak self] point in self?.look(at: point) }
        hover.cancelsTouchesInView = false
        hover.delegate = self
        if let document = Self.document { web.loadHTMLString(document, baseURL: nil) }
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        still.frame = bounds
        // Extra space for the wake hop, badges and larger expressions.
        web.frame = bounds.insetBy(dx: -bounds.width * 0.22, dy: -bounds.height * 0.22)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateTracking()
    }

    func apply(_ identity: FolioSidekickIdentity, _ pose: FolioSidekickPose) {
        guard selection != identity || self.pose != pose else { return }
        let changedPose = self.pose?.state != pose.state || self.pose?.gesture != pose.gesture
        selection = identity
        self.pose = pose
        still.image = FolioSidekickThumbnail.image(for: identity)
        updateTracking()
        if ready { render(play: changedPose) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        render(play: !restoredOnce)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ready = false
        still.isHidden = false
        guard window != nil, !restoredOnce, let document = Self.document else { return }
        restoredOnce = true
        web.loadHTMLString(document, baseURL: nil)
    }

    private func render(play: Bool) {
        guard let identity = selection, let pose else { return }
        let options: [String: Any] = [
            "shape": identity.shape, "name": identity.name, "color": identity.character.colors,
            "eyes": identity.eyes, "finish": identity.finish, "state": pose.state,
            "badge": pose.badge, "animate": pose.animate
        ]
        web.callAsyncJavaScript("return render(options, gesture)",
                                arguments: ["options": options, "gesture": play ? (pose.gesture ?? "") : ""],
                                in: nil, in: .page) { [weak self] result in
            if case .success = result { self?.still.isHidden = true }
        }
    }

    private func updateTracking() {
        let next = pose?.follows == true ? window : nil
        guard next !== trackingWindow else { return }
        stopTracking()
        trackingWindow = next
        next?.addGestureRecognizer(touches)
        next?.addGestureRecognizer(hover)
    }

    private func stopTracking() {
        trackingWindow?.removeGestureRecognizer(touches)
        trackingWindow?.removeGestureRecognizer(hover)
        trackingWindow = nil
        look(at: nil)
    }

    @objc private func pointer(_ sender: UIHoverGestureRecognizer) {
        guard !touches.hasActiveTouches else { return }
        switch sender.state {
        case .began, .changed: look(at: sender.location(in: trackingWindow))
        default: look(at: nil)
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }

    private func look(at point: CGPoint?) {
        guard ready else { return }
        if let point, let trackingWindow {
            let p = web.convert(point, from: trackingWindow)
            guard p.x.isFinite && p.y.isFinite else { return }
            web.evaluateJavaScript("actor?.lookAt({x:\(p.x),y:\(p.y)})", completionHandler: nil)
        } else {
            web.evaluateJavaScript("actor?.lookAt(null)", completionHandler: nil)
        }
    }

    func suspend() {
        stopTracking()
        web.navigationDelegate = nil
        web.stopLoading()
        if ready { web.evaluateJavaScript("actor?.destroy()", completionHandler: nil) }
        ready = false
    }
}

struct SidekickTouchPoints {
    private var points: [ObjectIdentifier: CGPoint] = [:]
    var center: CGPoint? {
        guard !points.isEmpty else { return nil }
        let sum = points.values.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        return CGPoint(x: sum.x / CGFloat(points.count), y: sum.y / CGFloat(points.count))
    }
    mutating func update(_ key: ObjectIdentifier, _ point: CGPoint?) { points[key] = point }
}

/// This observer stays possible until it fails. It never wins a gesture arena,
/// delays a control, or competes with a scroll or drag recognizer.
private final class SidekickTouchObserver: UIGestureRecognizer {
    var observed: ((CGPoint?) -> Void)?
    private var points = SidekickTouchPoints()
    var hasActiveTouches: Bool { points.center != nil }
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { update(touches, ended: false) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { update(touches, ended: false) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { update(touches, ended: true) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { update(touches, ended: true) }
    override func reset() {
        super.reset()
        points = .init()
        observed?(nil)
    }
    private func update(_ touches: Set<UITouch>, ended: Bool) {
        for touch in touches {
            points.update(ObjectIdentifier(touch), ended ? nil : touch.location(in: view))
        }
        observed?(points.center)
        if ended && !hasActiveTouches { state = .failed }
    }
}

/// The list publishes only successful writes, after updating its counts. Never
/// infer a celebration from an initial load, a deletion or an empty list.
struct FolioListSidekick: View {
    enum Change: Equatable { case created, completed, reopened, removed, updated }

    let size: CGFloat
    let openCount: Int
    let totalCount: Int
    let revision: Int
    let change: Change
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var lastOpen: Int?
    @State private var lastTotal: Int?
    @State private var lastRevision: Int?
    @State private var transient: Change?

    static func response(previousOpen: Int, previousTotal: Int, open: Int, total: Int, change: Change) -> Change? {
        guard total > 0, open >= 0, open <= total else { return nil }
        if change == .completed, previousOpen > 0, open == 0, previousTotal == total { return .completed }
        if change == .created, previousTotal == 0, open > 0 { return .created }
        return nil
    }

    var body: some View {
        let quiet = FolioSidekickIdentity.current.reactions == .quiet
        let wake = transient == .created && !quiet
        let done = transient == .completed && totalCount > 0 && openCount == 0
        FolioSidekick(
            size: size, state: done ? "success" : (openCount == 0 ? "sleeping" : "awake"),
            badge: done ? "success" : "none", gesture: wake ? "hop" : nil
        )
        .scaleEffect(wake && !MotionOverride.resolve(reduceMotion) ? 1.35 : 1)
        .animation(MotionOverride.resolve(reduceMotion) ? nil : .spring(duration: 0.32), value: wake)
        .task(id: revision) {
            let result = Self.response(
                previousOpen: lastOpen ?? openCount, previousTotal: lastTotal ?? totalCount,
                open: openCount, total: totalCount, change: change
            )
            let changed = lastRevision != nil && lastRevision != revision
            lastOpen = openCount
            lastTotal = totalCount
            lastRevision = revision
            transient = changed && phase == .active && !quiet ? result : nil
            guard transient != nil else { return }
            try? await Task.sleep(for: .milliseconds(1600))
            guard !Task.isCancelled, lastRevision == revision else { return }
            transient = nil
        }
        .onDisappear { transient = nil; lastRevision = nil }
        .onChange(of: phase) { _, next in if next != .active { transient = nil } }
    }
}

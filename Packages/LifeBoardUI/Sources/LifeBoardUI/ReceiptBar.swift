import Accessibility
import LifeBoardTokens
import SwiftUI

/// What just changed, in the person's words.
///
/// `LifeBoardUI` cannot see the app's `ActionReceipt`, so features map their own
/// receipt type into this at the boundary. That is deliberate rather than
/// unfortunate: it keeps the presentation contract — one sentence, optional
/// detail, optional Undo — independent of whatever the domain happens to record.
public struct ActionReceiptPresentation: Identifiable, Equatable, Sendable {
    public let id: UUID
    /// One plain sentence naming what changed. Not a status ("Success"), and not
    /// internal vocabulary — `DESIGN.md`: "A receipt names what changed."
    public let message: String
    /// Optional second line: where it went, when it lands.
    public let detail: String?

    public init(id: UUID = UUID(), message: String, detail: String? = nil) {
        self.id = id
        self.message = message
        self.detail = detail
    }

    /// What VoiceOver hears when a receipt appears. A receipt usually lands
    /// after the keyboard or a sheet has taken focus away, so nothing moves
    /// VoiceOver to it. `ReceiptBar` posts this itself, once per receipt id;
    /// hosts must not post it again.
    public static func announcement(message: String, canUndo: Bool) -> String {
        canUndo ? "\(message). Undo available." : message
    }
}

/// Which receipts VoiceOver has already heard. A lazy list rebuilds its rows
/// and a restored screen shows its receipt again; neither is news.
@MainActor
public enum ReceiptAnnouncements {
    private static var announced: Set<UUID> = []

    /// `true` the first time an id is seen.
    public static func claim(_ id: UUID) -> Bool {
        announced.insert(id).inserted
    }
}

/// The receipt that follows a consequential action.
///
/// There were at least six hand-rolled versions of this bar in the app — in the
/// composer, the placement sheet, the tracker commit path, Plan's project
/// templates, the fasting end state, the goal transition — each with its own
/// padding, its own dismiss behaviour, and its own answer to whether Undo is a
/// button or a link. Consolidating them matters most for the part that is easy
/// to get wrong quietly: Undo has to stay reachable for as long as reversal is
/// actually supported, and it must never be the thing that auto-dismisses.
public struct ReceiptBar: View {
    /// "Go look at the thing that changed."
    ///
    /// Added after the first real adoption: Plan's project-template receipt
    /// offers Undo *and* Open, and dropping Open to fit the primitive would have
    /// been the primitive dictating the product. A receipt names what changed,
    /// so letting the person go to it is squarely in scope — it is still one
    /// action plus Undo, not a toolbar.
    public struct Destination {
        public let title: String
        public let action: () -> Void

        public init(title: String, action: @escaping () -> Void) {
            self.title = title
            self.action = action
        }
    }

    private let presentation: ActionReceiptPresentation
    private let undo: (() -> Void)?
    private let destination: Destination?
    private let onDismiss: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(
        _ presentation: ActionReceiptPresentation,
        undo: (() -> Void)? = nil,
        destination: Destination? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.presentation = presentation
        self.undo = undo
        self.destination = destination
        self.onDismiss = onDismiss
    }

    /// The receipt captures the original change. The callback reports the
    /// completed reversal before the user gets confirmation or an error.
    public init(
        _ presentation: ActionReceiptPresentation,
        performUndo: @escaping @MainActor () async -> Bool,
        destination: Destination? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.init(presentation, undo: {
            Task { @MainActor in
                let restored = await performUndo()
                (restored ? Haptic.decline : Haptic.fail).play()
            }
        }, destination: destination, onDismiss: onDismiss)
    }

    public var body: some View {
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("lifeboard.receipt")
            // Not on a changed id: some hosts build a fresh id on every render.
            // A host that may swap in a receipt with the same words adds `.id`.
            .onAppear(perform: announce)
            .onChange(of: presentation.message) { announce() }
    }

    private func announce() {
        guard ReceiptAnnouncements.claim(presentation.id) else { return }
        AccessibilityNotification.Announcement(
            ActionReceiptPresentation.announcement(message: presentation.message, canUndo: undo != nil)
        ).post()
    }

    @ViewBuilder
    private var content: some View {
        ViewThatFits(in: .horizontal) {
            if !dynamicTypeSize.isAccessibilitySize {
                HStack(spacing: 12) {
                    message
                    Spacer(minLength: 8)
                    actions
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                message
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { actions }
                    VStack(alignment: .leading, spacing: 8) { actions }
                }
            }
        }
    }

    private var message: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(presentation.message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .fixedSize(horizontal: false, vertical: true)
            if let detail = presentation.detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var actions: some View {
        if let undo {
            Button {
                // Only the writer can confirm a reversal.
                undo()
                onDismiss()
            } label: {
                Text("Undo")
                    .lifeboardFont(.buttonSmall)
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .lifeBoardPressResponse(.control, haptic: nil)
            .accessibilityIdentifier("lifeboard.receipt.undo")
        }

        if let destination {
            Button(destination.title) {
                destination.action()
                onDismiss()
            }
            // Sets its own label colour: a host's ambient ink (Home's daypart
            // ink) drew the system style's label dark on dark.
            .buttonStyle(.lifeBoardPrimaryCompact)
            .accessibilityIdentifier("lifeboard.receipt.destination")
        }

        Button(action: onDismiss) {
            Image(systemName: "xmark")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dismiss")
        .accessibilityIdentifier("lifeboard.receipt.dismiss")
    }
}

/// Presents a receipt above the host's bottom edge.
///
/// A `ViewModifier` rather than a bare `View` extension so it can read
/// `accessibilityReduceMotion` — an extension would have to hardcode a value and
/// would animate the bar in for someone who asked it not to.
private struct ReceiptPresenter: ViewModifier {
    @Binding var presentation: ActionReceiptPresentation?
    let undo: ((ActionReceiptPresentation) -> Void)?
    let destination: ReceiptBar.Destination?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let value = presentation {
                    ReceiptBar(
                        value,
                        undo: undo.map { action in { action(value) } },
                        destination: destination,
                        onDismiss: { presentation = nil }
                    )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(
                InteractionMotion.sheetRise(reduceMotion: reduceMotion),
                value: presentation?.id
            )
    }
}

public extension View {
    /// Presents a receipt above this view's bottom edge.
    ///
    /// Deliberately no auto-dismiss timer. A receipt that vanishes on its own
    /// takes Undo with it, which turns a reversible action into an irreversible
    /// one for anyone reading at their own pace — and `DESIGN.md` requires Undo
    /// to be exposed wherever reversal is supported.
    func lifeBoardReceipt(
        _ presentation: Binding<ActionReceiptPresentation?>,
        undo: ((ActionReceiptPresentation) -> Void)? = nil,
        /// The receipt's "go look at it" action, when the record lives somewhere
        /// worth opening — Focus's "Saved to your focus history" opens history.
        destination: ReceiptBar.Destination? = nil
    ) -> some View {
        modifier(ReceiptPresenter(presentation: presentation, undo: undo, destination: destination))
    }
}

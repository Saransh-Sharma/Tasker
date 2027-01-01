import LifeBoardContracts
import LifeBoardDomain
import LifeBoardUI
import SwiftUI

/// The Now card: one label, a title, one fact and one button. A task also has
/// its circle and opens on a tap, because the task list below leaves it out.
struct HomeNowCard: View {
    let label: String
    let symbol: String
    let title: String
    let fact: String?
    let actionTitle: String
    let palette: DaypartPalette
    @State private var showsNow = false
    let pageID: HomeNowID
    let pager: HomeStackPager?
    let stacks: HomeCardStacks?
    private enum ReaderElement: Hashable { case title, complete, action, options, pager }
    @AccessibilityFocusState private var readerFocus: ReaderElement?
    @Environment(\.dynamicTypeSize) private var type
    /// Set for a task that can be completed and opened from here.
    var taskID: UUID?
    var deadline: Date?
    var onComplete: () async -> Bool = { false }
    var onOpenTask: () -> Void = {}
    /// Offered for a dose only.
    var onHide: (() -> Void)?
    var isBusy = false
    var failureMessage: String?
    let onAction: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                VStack(alignment:.leading,spacing:12) {
                    copy
                    if let deadline { FolioUrgency(due:deadline) }
                    action
                }
                // Drop the gesture recognizers with the record. A press that
                // began on the old page can never start its replacement.
                .id(pageID)
                .transition(.opacity)
                if let pager {
                    pager.disabled(isBusy)
                        .accessibilityFocused($readerFocus, equals: .pager)
                }
            }
            .onChange(of: readerFocus) { _, focused in stacks?.hasReaderFocus = focused != nil }
            .onDisappear { stacks?.hasReaderFocus = false }

            if let failureMessage {
                Label(failureMessage, systemImage: "exclamationmark.circle")
                    .lifeboardFont(.meta)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("home.hero.failure")
            }
        }
        .foregroundStyle(palette.color(for: .foreground))
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.hero")
        .accessibilityAction(named: "Now briefing") { showsNow = true }
        .contextMenu {
            Button("Now briefing", systemImage: "waveform") { showsNow = true }
        }
        .sheet(isPresented: $showsNow) { BriefingCard(kind: .now) }
    }

    private var copy: some View {
        HStack(alignment: .top, spacing: 0) {
            if let taskID {
                CompletionControl(isComplete: false, title: title) { _ in await onComplete() }
                    .accessibilityIdentifier("home.taskCheckbox.\(taskID.uuidString)")
                    .accessibilityFocused($readerFocus, equals: .complete)
                    .padding(.leading, -8)
                    .padding(.trailing, 4)
                Button(action: onOpenTask) { text }
                    .buttonStyle(.plain)
                    .lifeBoardTransitionSource("route.task.\(taskID.uuidString)")
                    .accessibilityFocused($readerFocus, equals: .title)
                    .accessibilityHint("Opens the task")
                    .accessibilityIdentifier("home.task.\(taskID.uuidString)")
            } else {
                text.accessibilityElement(children: .combine)
                    .accessibilityFocused($readerFocus, equals: .title)
            }
            if let onHide {
                Menu {
                    Button("Hide for today", systemImage: "sun.horizon", action: onHide)
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(palette.color(for: .foregroundSecondary))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Options for \(title)")
                .accessibilityFocused($readerFocus, equals: .options)
                .accessibilityIdentifier("home.hero.options")
            }
        }
    }

    private var action: some View {
        Button(action: onAction) {
            // The title keeps the capsule's width while progress shows.
            Text(actionTitle)
                .frame(maxWidth:.infinity)
                .opacity(isBusy ? 0 : 1)
                .overlay { if isBusy { ProgressView() } }
        }
        .buttonStyle(type.isAccessibilitySize ? .lifeBoardPrimary : .lifeBoardPrimaryCompact)
        .disabled(isBusy)
        .accessibilityFocused($readerFocus, equals: .action)
        .accessibilityLabel(actionTitle)
        .accessibilityValue(isBusy ? String(localized: "Starting") : "")
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(label, systemImage: symbol)
                .lifeboardFont(.meta)
                .foregroundStyle(palette.color(for: .foregroundSecondary))
            Text(title)
                .font(.system(.title2,design:.serif,weight:.medium))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let taskID {
                FocusReturnLine(taskID: taskID).id(taskID)
            }
            if let fact {
                Text(fact)
                    .lifeboardFont(.support)
                    .monospacedDigit()
                    .foregroundStyle(palette.color(for: .foregroundSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

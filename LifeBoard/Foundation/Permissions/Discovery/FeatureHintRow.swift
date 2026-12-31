import SwiftUI

extension EnvironmentValues {
    @Entry var canOfferCalendar: @MainActor () -> Bool = { false }
}

/// The placeholder is inert until scrolled into view. A hidden retained tab
/// can neither claim the session nor trigger an authorization request.
struct FeatureHintRow: View {
    enum Location { case home, plan, morning, focus }
    let location: Location
    @Environment(\.lifeBoardRootActivity) private var activity
    @Environment(\.scenePhase) private var phase
    @Environment(\.briefingRouter) private var router
    @Environment(\.canOfferCalendar) private var canOfferCalendar
    @Environment(\.dynamicTypeSize) private var type
    @State private var visible = false
    @State private var ticket: FeatureHintPolicy.Ticket?
    @State private var dismissed = false
    @State private var opened = false
    @State private var showingSettings = false
    private let policy = FeatureHintPolicy.shared

    private var isCalendar: Bool { location != .focus }
    private var key: String { isCalendar ? "calendar" : "focus" }
    private var eligible: Bool {
        guard router != nil, !opened, phase == .active,
              activity.performsContinuousWork || location == .morning else { return false }
        if isCalendar { return canOfferCalendar() && PermissionPromptState.shouldOffer(.calendar) }
        return true
    }

    var body: some View {
        Group {
            if let ticket, policy.current == ticket, !opened {
                if dismissed {
                    HStack {
                        Text("Suggestion hidden")
                        Spacer()
                        Button {
                            if policy.undo(ticket) { dismissed = false }
                        } label: {
                            Text("Undo")
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .task {
                        try? await _Concurrency.Task.sleep(for: .seconds(6))
                        if !_Concurrency.Task.isCancelled { opened = true }
                    }
                } else if eligible {
                    content(ticket)
                }
            } else if eligible && policy.allows(key) {
                Color.clear.frame(height: 1)
                    .accessibilityHidden(true)
                    .onScrollVisibilityChange(threshold: 0.8) { visible = $0 }
                    .task(id: visible) {
                        guard visible else { return }
                        try? await _Concurrency.Task.sleep(for: .milliseconds(350))
                        guard !_Concurrency.Task.isCancelled, eligible,
                              router?.evaSheetRequest == nil else { return }
                        ticket = policy.show(key)
                    }
            }
        }
        .padding(.top, location == .home && ticket != nil && !opened ? 20 : 0)
        .font(.body)
        .buttonStyle(.plain)
        .foregroundStyle(Color.lifeboard(.textPrimary))
        .sheet(isPresented: $showingSettings) {
            if let router {
                NavigationStack {
                    SettingsDetailRouteView(route: .calendar, router: router)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { showingSettings = false }
                            }
                        }
                }
            }
        }
    }

    private func content(_ ticket: FeatureHintPolicy.Ticket) -> some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: isCalendar ? "calendar" : "timer")
                    .accessibilityHidden(true)
                Text(isCalendar ? String(localized: "See events beside tasks") : String(localized: "Try a focus timer"))
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                Button {
                    opened = true
                    if isCalendar { showingSettings = true } else { router?.push(.focusSession(nil), in: .plan) }
                } label: {
                    Text(isCalendar ? String(localized: "Set up") : String(localized: "Open Focus"))
                        .font(.body.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button {
                    if policy.dismiss(ticket) { dismissed = true }
                } label: {
                    Image(systemName: "xmark")
                        .frame(minWidth: 48, minHeight: 48)
                        .background(Color.lifeboard(.bgCanvas), in: Circle().inset(by: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss suggestion")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background(Color.lifeboard(.bgElevated), in: RoundedRectangle(cornerRadius: Radius.card))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("discovery.\(key)")
    }
}

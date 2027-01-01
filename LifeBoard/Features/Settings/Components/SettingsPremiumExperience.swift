import SwiftUI

extension SettingsDetailRoute {
    var systemImage: String {
        switch self {
        case .setupCenter: return "slider.horizontal.3"
        case .planAndOrganize: return "calendar.badge.clock"
        case .calendar: return "calendar"
        case .health, .calendarAndHealth: return "heart.text.square.fill"
        case .eva: return "sparkles"
        case .reminders: return "bell.badge.fill"
        case .lookAndFeel: return "sun.max.fill"
        case .privacyAndData: return "hand.raised.fill"
        case .help, .dataAndHelp: return "lifepreserver.fill"
        case .advanced: return "gearshape.fill"
        case .lifeManagement: return "square.grid.2x2.fill"
        case .llm: return "brain.head.profile.fill"
        case .chats, .evaChatData: return "bubble.left.and.bubble.right.fill"
        case .models: return "cpu.fill"
        case .recovery: return "checkmark.shield.fill"
        case .notices: return "doc.text.fill"
        case .evaCloud: return "cloud.fill"
        case .evaMemory: return "person.text.rectangle.fill"
        case .instructions: return "doc.plaintext.fill"
        }
    }

    var tint: Color {
        switch self {
        case .setupCenter, .eva, .llm, .chats, .models, .evaCloud, .evaMemory, .evaChatData, .instructions:
            Color.lifeboard(.accentSecondary)
        case .calendarAndHealth, .health:
            Color.lifeboard(.statusSuccess)
        case .reminders:
            Color.lifeboard(.statusWarning)
        default:
            Color.lifeboard(.accentPrimary)
        }
    }
}

/// The single column every settings page is built on.
///
/// It draws no title: the navigation bar already names the page, and a second
/// copy of the same word under it is what this layout removed.
struct SettingsPageStack<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.lifeboardTokens) private var tokens

    var body: some View {
        VStack(alignment: .leading, spacing: tokens.spacing.cardStackVertical) {
            content
        }
        .padding(.horizontal, tokens.spacing.screenHorizontal)
        .padding(.top, tokens.spacing.s16)
    }
}

/// The first level of Settings: search, then nine rows with one fact each.
struct SettingsHubList: View {
    /// Facts by row id, for the nine rows and for the rows search can find.
    let facts: [String: String]
    /// The page open beside the list on iPad.
    let selectedRoute: SettingsDetailRoute?
    let onNavigate: (SettingsDetailRoute) -> Void

    @Binding var query: String
    @FocusState private var isSearching: Bool

    private var isFiltering: Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SwiftUITokens.spacing.s16) {
            searchField
            if isFiltering {
                if String(localized: "Voice").localizedCaseInsensitiveContains(query) { voiceLink }
                results
            } else {
                categories
                voiceLink
            }
        }
    }

    private var voiceLink: some View {
        NavigationLink {
            BriefingVoiceSettings()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "waveform")
                Text("Voice")
                Spacer()
                Image(systemName: "chevron.forward").accessibilityHidden(true)
            }
            .lifeboardFont(.body)
            .foregroundStyle(Color.lifeboard(.textPrimary))
            .frame(minHeight: 44)
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .background(Color.lifeboard(.bgElevated), in: RoundedRectangle(cornerRadius: Radius.card))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.briefing.voice")
    }

    private var searchField: some View {
        HStack(spacing: SwiftUITokens.spacing.s8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .accessibilityHidden(true)
            TextField(
                "Search settings",
                text: $query,
                prompt: Text("Search").foregroundColor(Color(SemanticColorTokens.inkSecondary))
            )
            .foregroundStyle(Color.lifeboard(.textPrimary))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .focused($isSearching)
            .onSubmit { isSearching = false }
            .accessibilityIdentifier("settings.search.field")
            if query.isEmpty == false {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
                .accessibilityIdentifier("settings.search.clear")
            }
        }
        .lifeboardFont(.body)
        .padding(.leading, SwiftUITokens.spacing.s16)
        .padding(.trailing, query.isEmpty ? SwiftUITokens.spacing.s16 : SwiftUITokens.spacing.s4)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .onTapGesture { isSearching = true }
        .lifeBoardClaySurface(.well, cornerRadius: Radius.field)
    }

    private var categories: some View {
        VStack(spacing: 0) {
            ForEach(Array(SettingsRowCatalog.pages.enumerated()), id: \.element.id) { index, row in
                SettingsHubRow(
                    row: row,
                    fact: facts[row.id],
                    isSelected: row.page == selectedRoute,
                    onOpen: { onNavigate(row.page) }
                )
                .lifeBoardTransitionSource(row.page.transitionID)
                if index < SettingsRowCatalog.pages.count - 1 {
                    Divider().padding(.leading, 64)
                }
            }
        }
        .padding(.horizontal, SwiftUITokens.spacing.s12)
        // `Radius.card` (20), not 24: the 24pt radius is the hero's, and it is
        // what carries a card and the hero it opens into as one silhouette.
        // A settings group is raised clay, so it uses the clay primitive rather
        // than a hand-rolled fill, stroke and elevation.
        .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.categoryGroup")
    }

    @ViewBuilder
    private var results: some View {
        let rows = SettingsRowCatalog.search(query, facts: facts)
        if rows.isEmpty {
            Text("No settings found")
                .lifeboardFont(.body)
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .frame(maxWidth: .infinity, minHeight: 64)
                .accessibilityIdentifier("settings.search.empty")
        } else {
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    SettingsHubRow(
                        row: row,
                        fact: resultFact(row),
                        isSelected: false,
                        onOpen: {
                            isSearching = false
                            SettingsRowReveal.shared.request(row)
                            onNavigate(row.destination)
                        }
                    )
                    if row.id != rows.last?.id {
                        Divider().padding(.leading, 64)
                    }
                }
            }
            .padding(.horizontal, SwiftUITokens.spacing.s12)
            .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("settings.search.results")
        }
    }

    /// "Off · Notifications": the value, then the page it sits on. A page
    /// found by name needs only its own fact.
    private func resultFact(_ row: SettingsRowEntry) -> String {
        guard row.title != row.page.title else { return facts[row.id] ?? "" }
        return [facts[row.id], row.page.title].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Icon, name, one fact.
private struct SettingsHubRow: View {
    let row: SettingsRowEntry
    let fact: String?
    let isSelected: Bool
    let onOpen: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bloomTrigger = 0

    @Environment(\.dynamicTypeSize) private var rowSize
    private var symbol: SettingsDetailRoute { row.destination }

    var body: some View {
        Button(action: open) {
            label
                .background(
                    isSelected ? symbol.tint.opacity(0.09) : Color.clear,
                    in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                )
                .lifeboardClayPressBloom(center: UnitPoint(x: 0.08, y: 0.5), trigger: bloomTrigger, tint: symbol.tint)
        }
        .buttonStyle(SettingsHubPressStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(row.id)
    }

    @ViewBuilder private var label: some View {
        if rowSize >= .accessibility3 {
            VStack(alignment: .leading, spacing: 8) {
                Text(row.title)
                    .lifeboardFont(.bodyStrong)
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Image(systemName: symbol.systemImage)
                        .foregroundStyle(symbol.tint)
                        .accessibilityHidden(true)
                    if let fact, !fact.isEmpty {
                        Text(fact).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").accessibilityHidden(true)
                }
                .lifeboardFont(.support)
                .foregroundStyle(Color.lifeboard(.textSecondary))
            }
            .multilineTextAlignment(.leading)
            .padding(8)
            .contentShape(Rectangle())
        } else {
            inlineLabel
        }
    }

    private var inlineLabel: some View {
        HStack(spacing: SwiftUITokens.spacing.s12) {
            Image(systemName: symbol.systemImage)
                .lifeboardFont(.headline)
                .foregroundStyle(symbol.tint)
                .frame(width: 38, height: 38)
                .background(symbol.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                .accessibilityHidden(true)

            // Side by side while both fit; the fact drops under the name at
            // large text rather than squeezing it.
            AdaptiveStack(spacing: SwiftUITokens.spacing.s12, stackedSpacing: SwiftUITokens.spacing.s4) {
                Text(row.title)
                    .lifeboardFont(.bodyStrong)
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let fact, fact.isEmpty == false {
                    Text(fact)
                        .lifeboardFont(.support)
                        .monospacedDigit()
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.lifeboard(.meta))
                .foregroundStyle(Color.lifeboard(.textQuaternary))
                .accessibilityHidden(true)
        }
        .padding(.horizontal, SwiftUITokens.spacing.s8)
        .padding(.vertical, SwiftUITokens.spacing.s8)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func open() {
        Haptic.pick.play()
        bloomTrigger &+= 1
        guard LifeBoardAnimation.animationsDisabled(reduceMotion: reduceMotion) == false else {
            onOpen()
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(65))
            onOpen()
        }
    }
}

private struct SettingsHubPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .offset(y: configuration.isPressed && !reduceMotion ? 1 : 0)
            .animation(reduceMotion ? nil : LifeBoardAnimation.rolePress, value: configuration.isPressed)
    }
}

/// Names the page in the iPad detail column, where the navigation bar still
/// says "Settings". Pushed pages have their own bar title and skip it.
struct SettingsCategoryHeading: View {
    let route: SettingsDetailRoute
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    private var motif: DashboardWidgetKind {
        switch route {
        case .eva, .llm, .chats, .models, .evaCloud, .evaMemory, .evaChatData, .instructions: .evaConversation
        case .calendarAndHealth, .health: .bodyMetric
        case .planAndOrganize, .reminders, .calendar: .tasks
        case .dataAndHelp, .privacyAndData, .help, .recovery, .notices: .journal
        case .lookAndFeel: .lifeMoment
        case .setupCenter, .lifeManagement, .advanced: .setupChecklist
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: SwiftUITokens.spacing.s12) {
            Image(systemName: route.systemImage)
                .lifeboardFont(.title2)
                .foregroundStyle(route.tint)
                .frame(width: 44, height: 44)
                .background(route.tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text(route.title)
                .lifeboardFont(.sectionTitle)
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if typeSize < .xxLarge && !opaque && contrast == .standard {
                ViewThatFits(in: .horizontal) {
                    HomeCardScene(style: .init(kind: motif, preset: .wide))
                        .frame(width: 72, height: 64)
                    Color.clear.frame(width: 0, height: 0)
                }
                .layoutPriority(-1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.detail.heading.\(route.rawValue)")
    }
}

/// Cloud or this device, with what is missing for the one chosen.
///
/// The choice itself belongs to `EvaCloudAccessCoordinator`; the cloud is only
/// chosen once the consent sheet has been confirmed.
struct SettingsEvaRunsOnCard: View {
    @ObservedObject var appManager: AppManager
    let onNavigate: (SettingsDetailRoute) -> Void
    @Environment(\.lifeboardTokens) private var tokens
    @StateObject private var access = EvaCloudAccessCoordinator.shared
    @AppStorage("eva.provider.preference.v1") private var storedPreference = EvaProviderRouter.Preference.cloud.rawValue
    @State private var showsConsent = false

    /// The two choices offered. `automatic` is decode-only and runs as cloud.
    private var choice: Binding<EvaProviderRouter.Preference> {
        Binding(
            get: { storedPreference == EvaProviderRouter.Preference.offline.rawValue ? .offline : .cloud },
            set: { choose($0) }
        )
    }

    private var hasModel: Bool {
        guard let current = appManager.currentModelName else { return false }
        return appManager.installedModels.contains(current)
    }

    var body: some View {
        let device = String(localized: "This \(DeviceNoun.current)")
        SettingsFieldCard(title: String(localized: "Where Eva runs"), subtitle: "") {
            VStack(alignment: .leading, spacing: tokens.spacing.s12) {
                OptionRail(
                    String(localized: "Where Eva runs"),
                    selection: choice,
                    values: [EvaProviderRouter.Preference.cloud, .offline],
                    identifierPrefix: "settings.eva.runsOn.option",
                    title: { $0 == .offline ? device : String(localized: "Cloud") },
                    showsLabel: false
                )
                missingStep
            }
        }
        .accessibilityIdentifier("settings.eva.runsOn")
        .sheet(isPresented: $showsConsent) {
            EvaCloudConsentSheet(access: access, source: .setupCenter, identifierPrefix: "settings.eva.consent")
        }
    }

    @ViewBuilder
    private var missingStep: some View {
        if choice.wrappedValue == .offline {
            if hasModel == false {
                Button("Choose a model") { onNavigate(.models) }
                    .buttonStyle(.lifeBoardPrimaryCompact)
                    .accessibilityIdentifier("settings.eva.chooseModel")
            }
        } else if access.hasConfirmedCloudConsent == false {
            Button("Turn on Eva") { showsConsent = true }
                .buttonStyle(.lifeBoardPrimaryCompact)
                .accessibilityIdentifier("settings.eva.turnOn")
        }
    }

    private func choose(_ preference: EvaProviderRouter.Preference) {
        guard preference != .offline else {
            access.selectOffline()
            return
        }
        guard access.hasConfirmedCloudConsent else {
            showsConsent = true
            return
        }
        access.selectCloud()
        Task { _ = await access.ensureActivated(source: .setupCenter) }
    }
}

struct SettingsLookAndFeelView: View {
    @AppStorage("lifeBoard.folio.solid") private var solidSurfaces = false
    let preferences: PresentationPreferences
    @Binding var decorativeEffectsEnabled: Bool

    @Environment(\.lifeBoardAtmosphereSnapshot) private var atmosphereSnapshot
    @State private var daypartTrigger = 0

    private var resolvedDaypart: ResolvedDaypart {
        switch preferences.daypartSelection {
        case .automatic: preferences.resolvedDaypart()
        case .morning: .morning
        case .afternoon: .afternoon
        case .evening: .evening
        case .night: .night
        }
    }

    var body: some View {
        @Bindable var preferences = preferences
        VStack(alignment: .leading, spacing: SwiftUITokens.spacing.s20) {
            VStack(alignment: .leading, spacing: SwiftUITokens.spacing.s12) {
                ZStack(alignment: .bottomLeading) {
                    AdaptiveAtmosphere(
                        snapshot: previewSnapshot,
                        placement: .focusedPresentation,
                        requestedTier: preferences.renderingTier,
                        comfortProfile: preferences.comfortProfile
                    )
                    .environment(\.scenicInset, true)
                    .lifeboardDaypartCrossDissolve(trigger: daypartTrigger, daypart: resolvedDaypart)

                    HStack(spacing: 8) {
                        Image(systemName: resolvedDaypart == .night ? "moon.stars.fill" : "sun.horizon.fill")
                        Text(resolvedDaypart.greeting.replacingOccurrences(of: "!", with: ""))
                    }
                    .font(.lifeboard(.caption1))
                    // The regular glass follows appearance, so its ink must too:
                    // fixed white sat on light glass over the morning preview.
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .lifeBoardSystemGlass(.regular, in: Capsule(), interactive: false)
                    .padding(12)
                }
                .frame(height: 184)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.white.opacity(0.22), lineWidth: 1)
                }
                .contentShape(Rectangle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Atmosphere preview, \(daypartName)")
                .accessibilityIdentifier("settings.appearance.atmosphere.preview")

                Text("Atmosphere")
                    .lifeboardFont(.headline)
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                Text("Auto follows local time.")
                    .lifeboardFont(.caption1)
                    .foregroundStyle(Color.lifeboard(.textSecondary))

                // Was a chip row plus a scrub gesture on the preview above,
                // which divided one choice across two controls and got the
                // arithmetic wrong in the gesture: a hardcoded 320pt width, no
                // right-to-left mirroring, no Auto stop, and a Reduce Motion
                // guard that disabled the gesture itself rather than its
                // animation. The shared slider is the whole control.
                AtmosphereSlider(
                    selection: $preferences.daypartSelection,
                    resolvedDaypart: resolvedDaypart,
                    activeOverride: preferences.activeDaypartOverride
                )
                .onChange(of: preferences.daypartSelection) { _, _ in
                    daypartTrigger &+= 1
                }
            }
            .padding(SwiftUITokens.spacing.s16)
            .lifeBoardClaySurface(.raised, cornerRadius: Radius.card)
            .settingsRowTarget("settings.appearance.atmosphere.preview")

            SettingsCard {
                SettingsToggleRow(
                    iconName: "figure.walk.motion",
                    title: "Motion",
                    subtitle: "Follows Reduce Motion.",
                    isOn: $preferences.fullMotionEnabled,
                    accessibilityIdentifier: "settings.appearance.fullMotion.toggle"
                )
                SettingsToggleRow(
                    iconName: "square.on.square",
                    title: "Solid surfaces",
                    subtitle: "Keep the scene behind opaque cards.",
                    isOn: $solidSurfaces,
                    accessibilityIdentifier: "settings.appearance.solid.toggle"
                )
            }
            .settingsRowTarget("settings.appearance.fullMotion.toggle")

            settingsPickerCard(
                title: "Motion",
                subtitle: comfortSubtitle,
                icon: "wind"
            ) {
                // Was `.pickerStyle(.segmented)`, the stock grey segmented control.
                // `OptionRail` is the design system's equivalent and keeps the
                // semantics: one selection, per-value accessibility identifiers,
                // and reflow at accessibility text sizes.
                OptionRail(
                    "Motion",
                    selection: $preferences.comfortProfile,
                    values: [.calm, .balanced, .playful],
                    identifierPrefix: "settings.lookAndFeel.comfort",
                    title: { profile in
                        switch profile {
                        case .calm: "Subtle"
                        case .balanced: "Balanced"
                        case .playful: "Playful"
                        }
                    },
                    showsLabel: false
                )
                .sensoryFeedback(.selection, trigger: preferences.comfortProfile)
            }
            .settingsRowTarget("settings.lookAndFeel.comfort")

            settingsPickerCard(
                title: "Visual detail",
                subtitle: renderingSubtitle,
                icon: "circle.lefthalf.filled"
            ) {
                // Was `.pickerStyle(.segmented)`, the stock grey segmented control.
                // `OptionRail` is the design system's equivalent and keeps the
                // semantics: one selection, per-value accessibility identifiers,
                // and reflow at accessibility text sizes.
                OptionRail(
                    "Visual detail",
                    selection: $preferences.renderingTier,
                    values: [.static, .ambient2D, .enhanced3D],
                    identifierPrefix: "settings.lookAndFeel.rendering",
                    title: { tier in
                        switch tier {
                        case .static: "Still"
                        case .ambient2D: "Atmosphere"
                        case .enhanced3D: "Depth"
                        }
                    },
                    showsLabel: false
                )
                .sensoryFeedback(.selection, trigger: preferences.renderingTier)
            }
            .settingsRowTarget("settings.lookAndFeel.rendering")

            SettingsCard {
                SettingsToggleRow(
                    iconName: "sparkles",
                    title: "Button shimmer",
                    subtitle: nil,
                    isOn: $decorativeEffectsEnabled,
                    accessibilityIdentifier: "settings.appearance.decorativeButtonEffects.toggle"
                )
            }
            .settingsRowTarget("settings.appearance.decorativeButtonEffects.toggle")
        }
    }

    private var previewSnapshot: AtmosphereSnapshot {
        let phase: CelestialPhase
        switch resolvedDaypart {
        case .morning: phase = .morning
        case .afternoon: phase = .midday
        case .evening: phase = .goldenHour
        case .night: phase = .night
        }
        return atmosphereSnapshot.replacingPhase(phase)
    }

    /// The daypart as a person says it, for VoiceOver.
    private var daypartName: String {
        switch resolvedDaypart {
        case .morning: String(localized: "Morning")
        case .afternoon: String(localized: "Afternoon")
        case .evening: String(localized: "Evening")
        case .night: String(localized: "Night")
        }
    }

    private var comfortSubtitle: String {
        switch preferences.comfortProfile {
        case .calm: String(localized: "Almost still")
        case .balanced: String(localized: "Smooth")
        case .playful: String(localized: "More bounce and shimmer")
        }
    }

    private var renderingSubtitle: String {
        switch preferences.renderingTier {
        case .static: String(localized: "Lowest energy use")
        case .ambient2D: ""
        case .enhanced3D: String(localized: "On supported devices")
        }
    }

    private func settingsPickerCard<Content: View>(
        title: String,
        subtitle: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: SwiftUITokens.spacing.s12) {
            HStack(alignment: .top, spacing: SwiftUITokens.spacing.s12) {
                Image(systemName: icon)
                    .foregroundStyle(Color.lifeboard(.accentPrimary))
                    .frame(width: 30, height: 30)
                    .background(Color.lifeboard(.accentWash), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .lifeboardFont(.bodyStrong)
                        .foregroundStyle(Color.lifeboard(.textPrimary))
                    if subtitle.isEmpty == false {
                        Text(subtitle)
                            .lifeboardFont(.caption2)
                            .foregroundStyle(Color.lifeboard(.textSecondary))
                    }
                }
            }
            content()
        }
        .padding(SwiftUITokens.spacing.s16)
        .background(Color.lifeboard(.surfacePrimary), in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .stroke(Color.lifeboard(.borderSubtle), lineWidth: 1)
        }
    }
}

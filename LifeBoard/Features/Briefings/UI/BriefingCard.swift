import Combine
import EventKit
import LifeBoardDomain
import SwiftUI

struct BriefingDestination: Sendable {
    let view: @MainActor @Sendable (AppRoute) -> AnyView
}

extension EnvironmentValues {
    @Entry var insideNightBriefing = false
    @Entry var briefingSource: BriefingSource? = nil
    @Entry var briefingRouter: AppRouter? = nil
    @Entry var briefingDestination: BriefingDestination? = nil
}

struct BriefingMenu: View {
    @State private var selected: BriefingKind?
    var body: some View {
        Menu {
            ForEach(BriefingKind.allCases, id: \.self) { kind in
                Button(kind.title) { selected = kind }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "text.alignleft").frame(width: 24)
                Text("Briefings").lifeboardFont(.body)
                Spacer(minLength: 8)
                Image(systemName: "chevron.forward").foregroundStyle(Color.lifeboard(.textSecondary))
            }
            .foregroundStyle(Color.lifeboard(.textPrimary))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("briefing.menu")
        .sheet(item: $selected) { kind in BriefingCard(kind: kind) }
    }
}

extension BriefingKind: Identifiable {
    var id: String { rawValue }

    var landscape: ScenicLandscape.Kind {
        switch self {
        case .morning: .morning
        case .night: .night
        case .now: .automatic
        case .week: .goldenHour
        case .catchUp: .dawn
        }
    }
}

struct BriefingButton: View {
    let kind: BriefingKind
    var title = String(localized: "Briefing")
    @State private var presented = false

    var body: some View {
        Button(title) { presented = true }
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityIdentifier("briefing.open.\(kind.rawValue)")
            .sheet(isPresented: $presented) { BriefingCard(kind: kind) }
    }
}

/// All entry points present the same surface. A typed stack inside the sheet
/// keeps the ritual, its pending note and the reading position mounted.
struct BriefingCard: View {
    let kind: BriefingKind
    var ritual: DayCloseStore? = nil
    @Environment(\.briefingSource) private var source
    @Environment(\.briefingRouter) private var router
    @Environment(\.briefingDestination) private var destination
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.makeItFit) private var fit
    @Environment(\.moveTasks) private var moves
    @AppStorage(BriefingVoice.voice) private var voice = ""
    @AppStorage(BriefingVoice.speed) private var speed = 1.0
    @AppStorage(BriefingVoice.names) private var names = false
    @AppStorage(BriefingVoice.mute) private var muted = false
    @State private var player = BriefingPlayer()
    @State private var readingState = BriefingReadingState()
    @AppStorage(JournalPrivacyPolicyPersistence.defaultsKey, store: JournalPrivacyPolicyPersistence.sharedDefaults)
    private var journalPolicy: Data?
    @State private var paper: BriefingPaper?
    @State private var close: DayCloseStore?
    @State private var path: [AppRoute] = []
    @State private var attempt = 0
    @State private var failed = false
    @State private var customizing = false
    @State private var voiceSettings = false
    @State private var calendarIDs = WorkspacePreferencesStore.shared.load().selectedCalendarIDs
    @State private var showEvents = false
    @State private var topGroup: BriefingPaper.Section?
    @State private var restoredGroup: BriefingPaper.Section?
    @AccessibilityFocusState private var menuFocused: Bool

    private var allowsWriting: Bool {
        let policy = JournalPrivacyPolicyPersistence.load(from: JournalPrivacyPolicyPersistence.sharedDefaults)
        return !policy.requiresAuthentication || router?.isJournalAccessUnlocked == true
    }

    private var store: DayCloseStore? { ritual ?? close }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { controls }
                .navigationDestination(for: AppRoute.self) { route in
                    record(route)
                }
                .task(id: attempt) { await load() }
                .onChange(of: journalPolicy) { _, _ in invalidate() }
                .onChange(of: allowsWriting) { _, _ in invalidate() }
                .onChange(of: phase) { _, _ in invalidate() }
                .onChange(of: path) { _, value in
                    player.stop()
                    if value.isEmpty { Task { await reload() } }
                }
        }
        .modifier(BriefingAudioSafety(player: player))
        .presentationDetents([.large])
        .sheet(isPresented: $customizing, onDismiss: { menuFocused = true }) {
            BriefingCustomization { invalidate() }
        }
        .sheet(isPresented: $voiceSettings) {
            NavigationStack {
                BriefingVoiceSettings()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Close") { voiceSettings = false }.keyboardShortcut(.cancelAction)
                        }
                    }
            }
        }
        .onChange(of: muted) { _, muted in if muted { player.stop() } }
        .onChange(of: names) { _, _ in player.stop() }
        .onReceive(changes) { _ in invalidate() }
        .onReceive(BriefingSource.dataChanges) { _ in invalidate() }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            let current = WorkspacePreferencesStore.shared.load().selectedCalendarIDs
            if current != calendarIDs {
                calendarIDs = current
                invalidate()
            }
        }
    }

    private var changes: AnyPublisher<Notification, Never> {
        let center = NotificationCenter.default
        return Publishers.MergeMany([
            Notification.Name.EKEventStoreChanged, .homeTaskMutation, .foundationDomainMaintenanceCommitted,
            UIApplication.significantTimeChangeNotification, .NSSystemTimeZoneDidChange
        ].map { center.publisher(for: $0) }).receive(on: DispatchQueue.main).eraseToAnyPublisher()
    }

    @ToolbarContentBuilder
    private var controls: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Close") { player.stop(); dismiss() }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("briefing.close")
        }
        ToolbarItem(placement: .topBarTrailing) {
            BriefingTransport(
                player: player, canPlay: paper?.sentences(names: names).isEmpty == false && !showEvents
            ) { play(from: nil) }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if kind == .morning || kind == .night {
                    Button("Customize briefing") { player.stop(); customizing = true }
                }
                Button("Voice") { player.stop(); voiceSettings = true }
                Button("Refresh") { invalidate() }
            } label: {
                Image(systemName: "ellipsis").frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Briefing options")
            .accessibilityFocused($menuFocused)
            .accessibilityIdentifier("briefing.options")
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            if phase == .active {
                if let paper, !failed {
                    if !type.isAccessibilitySize {
                        header(paper)
                    }
                    bodyContent(paper)
                    if player.unavailable {
                        Button("Couldn’t play briefing. Try again.") { play(from: nil) }
                            .frame(minHeight: 44)
                    }
                } else if failed {
                    StatusSurface(
                        state: .recoverableError, title: String(localized: "Couldn’t load briefing."),
                        message: "", actionTitle: String(localized: "Try again"), action: { invalidate() }
                    ).padding(20)
                } else {
                    ProgressView().accessibilityLabel("Loading…")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.lifeboard(.bgCanvas).ignoresSafeArea())
        .foregroundStyle(Color.lifeboard(.textPrimary))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("briefing.\(kind.rawValue)")
    }

    private func header(_ paper: BriefingPaper) -> some View {
        let labels = BriefingLabels(calendar: store?.calendar ?? .current, reference: paper.date)
        let end = paper.end.map(labels.date) ?? labels.time(HomeReferenceClock.now)
        let separator = paper.end == nil ? RowFact.separator : " – "
        return ScenicLandscapeHeader(
            kind.landscape, title: kind.title, subtitle: labels.date(paper.date) + separator + end,
            isActive: path.isEmpty && !customizing && !voiceSettings && player.currentID == nil
        )
    }

    private func bodyContent(_ paper: BriefingPaper) -> some View {
        HStack(alignment: .top, spacing: 8) {
            if let day = paper.timeline, !type.isAccessibilitySize, !showEvents {
                BriefingTimeline(day: day, open: openEvents)
                    .zIndex(1)
            }
            ScrollView {
                if type.isAccessibilitySize { header(paper) }
                VStack(alignment: .leading, spacing: 12) {
                    if let day = paper.timeline, showEvents {
                        eventList(day)
                    } else {
                        if let day = paper.timeline, type.isAccessibilitySize {
                            Button("Events · \(day.busy.count)", action: openEvents).frame(minHeight: 44)
                        }
                        reading(paper)
                    }
                }
                .scrollTargetLayout()
                .padding(.leading, paper.timeline == nil || type.isAccessibilitySize || showEvents ? 20 : 4)
                .padding(.trailing, 20)
                .padding(.bottom, 24)
            }
            .scrollPosition(id: $topGroup, anchor: .top)
            .scrollIndicators(.visible)
            .scrollBounceBehavior(.basedOnSize)
            .refreshable { await reload() }
        }
        .frame(maxWidth: 680)
    }

    @ViewBuilder
    private func reading(_ paper: BriefingPaper) -> some View {
        if paper.isEmpty {
            Text("Nothing planned").lifeboardFont(.sectionTitle)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        ForEach(paper.groups) { group in
            BriefingRows(
                group: group, date: paper.date, first: group.id == paper.groups.first?.id,
                state: readingState,
                store: kind == .night ? store : nil, currentID: player.currentID, muted: muted,
                play: { play(from: $0) }, open: open, refresh: reload, backToClose: backToClose
            )
            .id(group.id)
        }
        ForEach(paper.unavailable, id: \.self) { name in
            AdaptiveStack(spacing: 12, stackedSpacing: 4) {
                Text("Couldn’t load \(name).").lifeboardFont(.support)
                Spacer(minLength: 4)
                Button("Try again") { invalidate() }.frame(minHeight: 44)
            }
        }
        if kind == .night, let store, ritual == nil || (!store.alreadyClosed && !store.unfinished.isEmpty) {
            AdaptiveStack(spacing: 8, stackedSpacing: 8) {
                if !store.alreadyClosed, !store.decisions.isEmpty {
                    Text("Draft · \(store.decisions.count) picked").lifeboardFont(.support)
                    Button("Undo") { store.bringBackLastCard() }.frame(minHeight: 44)
                }
                Spacer(minLength: 4)
                Button(closeLabel) {
                    backToClose()
                }.buttonStyle(.lifeBoardPrimaryCompact)
            }
        }
    }

    private var closeLabel: String {
        if ritual != nil { return String(localized: "Back to Close") }
        return store?.alreadyClosed == true ? String(localized: "Day closed") : String(localized: "Close the day")
    }

    private func openEvents() {
        player.stop()
        restoredGroup = topGroup
        showEvents = true
    }

    private func eventList(_ day: BriefingDay) -> some View {
        let labels = BriefingLabels(calendar: day.calendar, reference: day.now)
        return VStack(alignment: .leading, spacing: 12) {
            Button("Back to Morning") {
                showEvents = false
                topGroup = restoredGroup
            }.frame(minHeight: 44)
            ForEach(day.busy, id: \.self) { event in
                Text(event.title).lifeboardFont(.headline)
                Text(labels.span(event.startAt, event.endAt)).lifeboardFont(.support)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Opening a standalone Night from Home has no parent Close screen. Use
    /// its exact store for the ritual, including an unanswered third move and
    /// the Undo of a previous close.
    @ViewBuilder
    private func record(_ route: AppRoute) -> some View {
        if case .dayClose = route, kind == .night, ritual == nil, let close {
            AnyView(DayCloseRoute(
                store: close, mode: .close, reflections: source?.closeReflections,
                journal: source?.closeJournal, onOpenFocus: { open(.focusSession($0)) },
                onFinished: { path.removeAll() }
            ).environment(\.insideNightBriefing, true))
        } else if let destination {
            destination.view(route)
        }
    }

    private func open(_ route: AppRoute) {
        restoredGroup = topGroup
        player.stop()
        if destination != nil { path.append(route) }
        else if case .dayClose = route, close != nil { path.append(route) }
    }

    private func backToClose() {
        player.stop()
        if ritual != nil { dismiss() }
        else if let day = store?.day.startDate(calendar: store?.calendar ?? .current) { open(.dayClose(day)) }
    }

    private func play(from id: String?) {
        guard let paper, phase == .active, !muted else { return }
        player.play(paper.sentences(names: names, from: id), voice: voice, speed: speed, muted: muted)
    }


    private func reload() async {
        player.stop()
        if let ritual, ritual.retrospectiveDay != ritual.day { await ritual.load() }
        invalidate()
    }

    private func invalidate() {
        player.stop()
        showEvents = false
        paper = nil
        failed = false
        attempt &+= 1
    }

    private func load() async {
        guard var source else { failed = true; return }
        source.calendar = store?.calendar ?? .current
        guard phase == .active, path.isEmpty else { return }
        let ticket = attempt
        let now = HomeReferenceClock.now
        if kind == .night, store == nil {
            let day = BriefingReturn.reference(.night, at: now, calendar: source.calendar)
            let target = source.closeStore(PlanningDay(date: day, timeZone: source.calendar.timeZone, calendar: source.calendar))
            target.moveTasks = moves?.useCase
            target.evening.thirdMove = fit?.plan
            close = target
        }
        if kind == .night, let store {
            await store.load()
            guard !Task.isCancelled, ticket == attempt else { return }
        }
        do {
            let allowed = allowsWriting
            let result = try await source.paper(kind: kind, now: now, store: store, allowsWriting: allowed)
            try Task.checkCancellation()
            guard ticket == attempt, phase == .active, path.isEmpty, allowed == allowsWriting else { return }
            if let restoredGroup, !showEvents, result.groups.contains(where: { $0.id == restoredGroup }) {
                topGroup = restoredGroup
                self.restoredGroup = nil
            } else if let topGroup, !result.groups.contains(where: { $0.id == topGroup }) {
                self.topGroup = result.groups.first?.id
            }
            paper = result
            failed = false
        } catch {
            if !Task.isCancelled, attempt == ticket { failed = true }
        }
    }
}

private struct BriefingCustomization: View {
    let changed: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var choices = Dictionary(uniqueKeysWithValues: BriefingTracking.allCases.map { ($0, $0.choice()) })

    var body: some View {
        NavigationStack {
            Form {
                ForEach(BriefingTracking.allCases, id: \.self) { section in
                    Picker(section.title, selection: choice(section)) {
                        ForEach(BriefingTracking.Choice.allCases, id: \.self) { value in
                            Text(value.title).tag(value)
                        }
                    }
                }
            }
            .navigationTitle("Customize briefing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func choice(_ section: BriefingTracking) -> Binding<BriefingTracking.Choice> {
        Binding(get: { choices[section] ?? .automatic }, set: { value in
            if value == .automatic { UserDefaults.standard.removeObject(forKey: section.storageKey) }
            else { UserDefaults.standard.set(value.rawValue, forKey: section.storageKey) }
            choices[section] = value
            changed()
        })
    }
}

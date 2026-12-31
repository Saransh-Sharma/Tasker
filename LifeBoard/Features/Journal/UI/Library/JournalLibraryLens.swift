import LifeBoardDomain
import SwiftUI

/// The Library lens: search and filters stay at the top, and the days below
/// are grouped by month.
struct JournalLibraryLens<DayCard: View>: View {
    @Bindable var store: JournalStore
    let palette: DaypartPalette
    let onVoiceSearch: () -> Void
    let onNewEntry: () -> Void
    @ViewBuilder let dayCard: (JournalDayValue) -> DayCard

    @State private var picksDates = false

    var body: some View {
        VStack(spacing: 0) {
            controls
            ScrollView { results }
                .scrollDismissesKeyboard(.interactively)
        }
        .onChange(of: store.starredOnly) { _, _ in store.applyVisibleDays() }
        .onChange(of: store.moodFilter) { _, _ in store.applyVisibleDays() }
        .onChange(of: store.whenFilter) { _, _ in store.applyVisibleDays() }
        .sheet(isPresented: $picksDates) {
            JournalDateRangeSheet(filter: store.whenFilter) { store.whenFilter = $0 }
        }
    }

    // MARK: Pinned controls

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            searchField
            whenMenu
            JournalSearchStatus(state: store.searchState, searchText: store.searchText, palette: palette)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    private var searchField: some View {
        HStack {
            TextField("Search journal", text: $store.searchText, prompt: Text("Search journal").foregroundColor(Color(SemanticColorTokens.inkSecondary)))
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .accessibilityLabel("Search journal")
                .accessibilityIdentifier("journal.library.search")
            Button(action: onVoiceSearch) {
                Image(systemName: "mic.circle").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Voice search")
            filterMenu
        }
        .tint(palette.color(for: .foreground))
        .lifeBoardClaySurface(.well, cornerRadius: Radius.field)
    }

    private var filterMenu: some View {
        Menu {
            Toggle("Starred only", isOn: $store.starredOnly)
            Button("All moods") { store.moodFilter = nil }
            ForEach(JournalMood.allCases.filter { $0 != .none }) { mood in
                Button(mood.displayName) { store.moodFilter = mood }
            }
            if store.hasActiveFilters {
                Divider()
                Button("Clear filters", systemImage: "xmark.circle") { store.clearFilters() }
            }
        } label: {
            // Filled while a filter is on, so a narrowed library never looks
            // like the whole journal.
            Image(systemName: store.hasActiveFilters
                ? "line.3.horizontal.decrease.circle.fill"
                : "line.3.horizontal.decrease.circle")
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel("Journal filters")
        .accessibilityValue(store.hasActiveFilters ? String(localized: "On") + ". " + filterSummary : String(localized: "Off"))
    }

    private var whenMenu: some View {
        Menu {
            Picker("When", selection: $store.whenFilter) {
                Text("Any time").tag(JournalWhenFilter.anyTime)
                Text("This month").tag(JournalWhenFilter.thisMonth)
                ForEach(JournalLibraryGroups.years(store.allDays)) { item in
                    Text(verbatim: "\(item.year) · \(item.count)").tag(JournalWhenFilter.year(item.year))
                }
            }
            .pickerStyle(.inline)
            Button("Pick dates…", systemImage: "calendar") { picksDates = true }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "calendar")
                    .accessibilityHidden(true)
                Text(store.whenFilter.title ?? String(localized: "When"))
                    .multilineTextAlignment(.leading)
            }
            .lifeboardFont(.buttonSmall)
            .foregroundStyle(palette.color(for: .foreground))
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .lifeBoardClaySurface(store.whenFilter == .anyTime ? .well : .resting, cornerRadius: Radius.pill)
        .accessibilityLabel("When")
        .accessibilityValue(store.whenFilter.title ?? String(localized: "Any time"))
        .accessibilityIdentifier("journal.library.when")
    }

    // MARK: Results

    @ViewBuilder
    private var results: some View {
        if store.days.isEmpty {
            emptyState
                .padding(.top, 40)
                .padding(.horizontal, 20)
        } else {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(JournalLibraryGroups.months(store.days)) { group in
                    Text(group.month.formatted(.dateTime.month(.wide).year()))
                        .font(.headline)
                        .nightSkyAwareForeground(palette.color(for: .foreground))
                        .padding(.top, 8)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(group.days) { day in dayCard(day) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
    }

    /// Nothing written, nothing found and filtered to nothing are three states.
    @ViewBuilder
    private var emptyState: some View {
        if store.hasActiveFilters && store.allDays.isEmpty == false {
            StatusSurface(
                state: .empty,
                title: String(localized: "No matching entries"),
                message: filterSummary,
                actionTitle: String(localized: "Clear filters"),
                action: { store.clearFilters() }
            )
        } else if store.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            StatusSurface(
                state: .noRecord,
                title: String(localized: "No entries yet"),
                message: "",
                actionTitle: String(localized: "New entry"),
                action: onNewEntry
            )
        } else {
            StatusSurface(state: .empty, title: String(localized: "No results"), message: String(localized: "Try another search."))
        }
    }

    private var filterSummary: String {
        var parts: [String] = []
        if let when = store.whenFilter.title { parts.append(when) }
        if store.starredOnly { parts.append(String(localized: "Starred")) }
        if let mood = store.moodFilter { parts.append(String(localized: "\(mood.displayName) mood")) }
        return parts.joined(separator: " · ")
    }
}

/// How the search is going, under the field.
private struct JournalSearchStatus: View {
    let state: JournalSearchState
    let searchText: String
    let palette: DaypartPalette

    var body: some View {
        content
            .nightSkyAwareForeground(
                palette.color(for: .foregroundSecondary),
                inverse: Color(SemanticColorTokens.foundationOnScenicDarkSecondary)
            )
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .idle:
            EmptyView()
        case .searching:
            HStack(spacing: 12) {
                ProgressView().controlSize(.small)
                Text("Searching…")
            }
            .font(.caption)
            .accessibilityElement(children: .combine)
        case .building(let progress, let message):
            HStack(spacing: 12) {
                JournalWorkIndicator(isActive: true, progress: progress)
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: progress)
                    Text(message)
                }
            }
            .font(.caption)
        case .ready(let references):
            if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                Text(references.isEmpty ? "No results" : (references.count == 1 ? "1 result" : "\(references.count) results"))
                    .font(.caption.weight(.medium))
            }
        case .unavailable(let reason), .failed(let reason):
            Label(reason, systemImage: "lock.shield")
                .font(.caption)
        }
    }
}

/// Two dates for the When filter, both ends included.
private struct JournalDateRangeSheet: View {
    let onPick: (JournalWhenFilter) -> Void
    @State private var from: Date
    @State private var to: Date
    @Environment(\.dismiss) private var dismiss

    init(filter: JournalWhenFilter, onPick: @escaping (JournalWhenFilter) -> Void) {
        self.onPick = onPick
        let today = Date()
        if case .range(let from, let to) = filter {
            _from = State(initialValue: from)
            _to = State(initialValue: to)
        } else {
            _from = State(initialValue: Calendar.current.date(byAdding: .month, value: -1, to: today) ?? today)
            _to = State(initialValue: today)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("From", selection: $from, in: ...to, displayedComponents: .date)
                    .accessibilityIdentifier("journal.library.when.from")
                DatePicker("To", selection: $to, in: from...max(from, Date()), displayedComponents: .date)
                    .accessibilityIdentifier("journal.library.when.to")
            }
            .lifeBoardFormSurface()
            .navigationTitle("Dates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onPick(.range(from: from, to: to))
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

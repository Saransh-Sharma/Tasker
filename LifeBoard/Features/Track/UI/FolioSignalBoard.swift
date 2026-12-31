import CoreData
import LifeBoardTokens
import LifeBoardUI
import SwiftUI

struct TrackSignalPlacement: Codable, Equatable, Identifiable {
    let id: String
    var size: String
    var form: String
    var days: Int

    static let sizes = ["small", "tile", "wide", "large"]
    static let windows = [7, 14, 28]

    init(_ definition: TrackSignalDefinition) {
        id = definition.id
        size = definition.size
        form = definition.forms.first ?? "bars"
        days = 7
    }

    static func decode(_ data: Data) -> [Self] {
        guard let items = try? JSONDecoder().decode([Self].self, from: data) else {
            return ["water", "energy"].map { Self(.find($0)) }
        }
        var seen: Set<String> = []
        return items.compactMap { item in
            guard seen.insert(item.id).inserted else { return nil }
            let definition = TrackSignalDefinition.find(item.id)
            var clean = Self(definition)
            if sizes.contains(item.size) { clean.size = item.size }
            if definition.forms.contains(item.form) { clean.form = item.form }
            if windows.contains(item.days) { clean.days = item.days }
            return clean
        }
    }

    var isTall: Bool { size == "tile" || size == "large" }
    var isNarrow: Bool { size == "tile" || size == "small" }
    var window: Int { form == "calendar" ? 28 : days }
}

struct FolioSignalBoard: View {
    let openSource: (String) -> Void
    @Environment(\.trackSignals) private var sources

    var body: some View {
        if let sources {
            TrackSignalBoardRows(scope: sources.scope, openSource: openSource)
                .id(sources.scope)
        }
    }
}

private struct TrackSignalBoardRows: View {
    let openSource: (String) -> Void
    @AppStorage private var saved: Data
    @Environment(\.trackSignals) private var sources
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selected: TrackSignalPlacement?
    @State private var sourceRequest: String?
    @State private var adding = false
    @State private var arranging = false

    init(scope: String, openSource: @escaping (String) -> Void) {
        self.openSource = openSource
        _saved = AppStorage(wrappedValue: Data(), "lifeboard.track.signals.v1.\(scope)")
    }

    private var items: [TrackSignalPlacement] { TrackSignalPlacement.decode(saved) }

    /// Preserve the list order. Never slide an item into a gap above an
    /// earlier signal. Accessibility sizes get one full-width row each.
    private var rows: [[TrackSignalPlacement]] {
        var result: [[TrackSignalPlacement]] = []
        for item in items {
            if !typeSize.isAccessibilitySize, item.isNarrow, let last = result.last,
               last.count == 1, let first = last.first, first.size == item.size {
                result[result.count - 1].append(item)
            } else {
                result.append([item])
            }
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Signals").font(Typography.sectionTitle())
                Spacer()
                if !items.isEmpty {
                    Button { arranging = true } label: {
                        Text("Edit").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                        .hoverEffect(.highlight)
                        .help("Edit signals")
                        .accessibilityLabel("Edit signals")
                        .accessibilityIdentifier("track.signals.edit")
                }
                Button { adding = true } label: {
                    Image(systemName: "plus").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .hoverEffect(.highlight)
                .help("Add signal")
                .accessibilityLabel("Add signal")
                .accessibilityIdentifier("track.signals.add")
            }
            .buttonStyle(.plain)
            ForEach(rows, id: \.first?.id) { row in
                HStack(spacing: 10) {
                    ForEach(row) { item in
                        Button { selected = item } label: {
                            TrackSignalContent(id: item.id, size: item.size, form: item.form, days: item.days)
                                .frame(height: typeSize.isAccessibilitySize ? 155 : item.isTall ? 176 : 75)
                                .trackClayCard()
                        }
                        .buttonStyle(.plain)
                        .hoverEffect(.highlight)
                        .accessibilityHint("Edit this signal or pin it to Home")
                        .accessibilityIdentifier("track.signal.\(item.id)")
                        .contextMenu {
                            Button("Edit signal", systemImage: "slider.horizontal.3") { selected = item }
                            Button("Hide from Track", systemImage: "eye.slash") { hide(item.id) }
                        }
                    }
                }
            }
        }
        #if DEBUG && targetEnvironment(simulator)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("FolioReviewSignal"))) { note in
            let args = ProcessInfo.processInfo.arguments
            guard args.contains("-UI_TESTING"), args.contains("-DISABLE_CLOUD_SYNC"),
                  let route = note.object as? String else { return }
            adding = route == "signalPicker"
            arranging = route == "signalOrder"
            selected = route == "signalEdit" ? items.first : nil
        }
        #endif
        .sheet(isPresented: $adding) {
            TrackSignalPicker(existing: Set(items.map(\.id))) { definition in
                guard !items.contains(where: { $0.id == definition.id }) else { return }
                store(items + [TrackSignalPlacement(definition)], message: String(localized: "Added to Track"))
            }
        }
        .sheet(isPresented: $arranging) {
            TrackSignalOrder(items: items) { order, original in
                // Preserve items added in another window, along with newer display preferences.
                let current = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
                let reordered = order.compactMap { current[$0.id] } + items.filter { !original.contains($0.id) }
                store(reordered, message: String(localized: "Signals updated"))
            }
        }
        .sheet(item: $selected, onDismiss: {
            guard let sourceRequest else { return }
            self.sourceRequest = nil
            openSource(sourceRequest)
        }) { item in
            TrackSignalInspector(item: item, save: { edited in
                guard items.contains(where: { $0.id == edited.id }) else { return }
                store(items.map { $0.id == edited.id ? edited : $0 }, message: String(localized: "Signal updated"))
            }, openSource: { sourceRequest = item.id }, hide: { hide(item.id) })
        }
    }

    private func hide(_ id: String) {
        store(items.filter { $0.id != id }, message: String(localized: "Hidden from Track"))
    }

    private func store(_ updated: [TrackSignalPlacement], message: String) {
        guard updated != items, let data = try? JSONEncoder().encode(updated) else { return }
        let prior = saved
        saved = data
        UndoReceipts.track.offer(message) {
            guard saved == data else { return true }
            saved = prior
            return true
        }
    }
}

private struct TrackSignalPicker: View {
    let existing: Set<String>
    let add: (TrackSignalDefinition) -> Void
    @State private var custom: [TrackSignalDefinition] = []
    @Environment(\.trackSignals) private var sources
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                choices(TrackSignalDefinition.native)
                if !custom.isEmpty, sources?.locked == false {
                    Section("Your trackers") { choices(custom) }
                }
                DisclosureGroup("Link a tracker") { choices(TrackSignalDefinition.unlinked) }
            }
            .navigationTitle("Add signal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
            .task(id: sources?.revision) {
                custom = []
                let available = await sources?.availableTrackers() ?? []
                guard !Task.isCancelled else { return }
                custom = available.map { .find("tracker.\($0.id.uuidString)", title: $0.title) }
            }
        }
    }

    private func choices(_ definitions: [TrackSignalDefinition]) -> some View {
        ForEach(definitions) { item in
            Button {
                add(item)
                dismiss()
            } label: {
                HStack {
                    Label(item.title, systemImage: item.symbol)
                    Spacer()
                    Image(systemName: existing.contains(item.id) ? "checkmark" : "plus")
                }.frame(minHeight: 44)
            }
            .disabled(existing.contains(item.id))
            .accessibilityIdentifier("track.signals.add.\(item.id)")
        }
    }
}

private struct TrackSignalOrder: View {
    @State var items: [TrackSignalPlacement]
    let save: ([TrackSignalPlacement], Set<String>) -> Void
    @State private var original = Set<String>()
    @Environment(\.trackSignals) private var sources
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { item in
                    let definition = TrackSignalDefinition.find(item.id, title: sources?.value(item.id).title)
                    HStack {
                        Label(definition.title, systemImage: definition.symbol)
                        Spacer()
                        Text(item.size.capitalized).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44)
                    .accessibilityAction(named: "Move up") { shift(item.id, by: -1) }
                    .accessibilityAction(named: "Move down") { shift(item.id, by: 1) }
                }
                .onMove { offsets, to in items.move(fromOffsets: offsets, toOffset: to) }
                .onDelete { offsets in items.remove(atOffsets: offsets) }
            }
            .environment(\.editMode, .constant(.active))
            .onAppear { if original.isEmpty { original = Set(items.map(\.id)) } }
            .navigationTitle("Edit signals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { save(items, original); dismiss() } }
            }
        }
    }

    private func shift(_ id: String, by amount: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }), items.indices.contains(index + amount) else { return }
        items.swapAt(index, index + amount)
    }
}

private struct TrackSignalInspector: View {
    @State var item: TrackSignalPlacement
    let save: (TrackSignalPlacement) -> Void
    let openSource: () -> Void
    let hide: () -> Void
    @ObservedObject private var pins = FolioPins.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.trackSignals) private var sources
    @State private var selection: Date?
    @State private var compare = ""
    @State private var pinFact: String?

    private var dates: [Date] { TrackSignalSeries.dates(count: item.window) }
    private var series: TrackSignalSeries { sources?.value(item.id) ?? .init() }
    private var definition: TrackSignalDefinition { .find(item.id, title: series.title) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    preview(item.id, form: item.form)
                    if !compare.isEmpty { preview(compare, form: "bars") }
                    Picker("Date", selection: $selection) {
                        ForEach(dates.reversed(), id: \.self) { day in
                            Text(day, format: .dateTime.weekday().month().day()).tag(Optional(day))
                        }
                    }
                    Picker("Compare", selection: $compare) {
                        Text("None").tag("")
                        ForEach(TrackSignalDefinition.native.filter { $0.id != item.id }) { other in
                            Text(other.title).tag(other.id)
                        }
                    }
                }
                Section {
                    Picker("Size", selection: $item.size) {
                        ForEach(TrackSignalPlacement.sizes, id: \.self) { Text($0.capitalized).tag($0) }
                    }
                    Picker("Chart", selection: $item.form) {
                        ForEach(definition.forms, id: \.self) { Text(TrackSignalDefinition.label($0)).tag($0) }
                    }
                    if item.form == "calendar" {
                        LabeledContent("History", value: "28 days")
                    } else {
                        Picker("History", selection: $item.days) {
                            ForEach(TrackSignalPlacement.windows, id: \.self) { Text("\($0) days").tag($0) }
                        }
                    }
                }
                if TrackSignalDefinition.unlinked.contains(where: { $0.id == item.id }) {
                    Section { TrackSignalLinkPicker(id: item.id) }
                }
                Section("Shared Home") {
                    Button(pins.contains(item.id) ? "Update Home" : "Add to Home") {
                        let existingSize = pins.visible(FolioPins.base).first { $0.id == item.id }?.size
                        pins.pin(item.id, size: existingSize ?? item.size, form: item.form, days: item.window)
                        pinFact = String(localized: "Saved to Shared Home")
                    }
                    .disabled(!series.isAvailable || sources?.locked != false)
                    .accessibilityIdentifier("track.signals.pin")
                    if pins.contains(item.id) {
                        Button("Remove from Home") {
                            pins.unpin(item.id)
                            pinFact = String(localized: "Removed from Home")
                        }
                    }
                    if let pinFact { Text(pinFact).font(.caption).foregroundStyle(.secondary) }
                }
                Section {
                    if let sourceAction {
                        Button(sourceAction) { save(item); openSource(); dismiss() }
                    }
                    DisclosureGroup("Daily readings") {
                        ForEach(dates.reversed(), id: \.self) { date in
                            let point = series.points[date]
                            LabeledContent {
                                VStack(alignment: .trailing) {
                                    Text(point?.text ?? series.emptyText)
                                    if let point { Text(point.source).font(.caption).foregroundStyle(.secondary) }
                                }
                            } label: {
                                Text(date, format: .dateTime.month().day())
                            }
                        }
                    }
                    Button("Hide from Track") { hide(); dismiss() }
                }
            }
            .navigationTitle(definition.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { save(item); dismiss() }.accessibilityIdentifier("track.signals.save")
                }
            }
            .onChange(of: dates, initial: true) { _, days in
                if !days.contains(where: { $0 == selection }) { selection = days.last }
            }
            .onChange(of: item) { _, _ in pinFact = nil }
        }
        .privacySensitive()
    }

    private func preview(_ id: String, form: String) -> some View {
        VStack(alignment: .leading) {
            TrackSignalContent(id: id, size: "wide", form: form, days: item.window, selectedDate: selection)
                .frame(height: 110)
            if let date = selection, let point = sources?.value(id).points[date] {
                Text(point.source).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var sourceAction: String? {
        switch item.id {
        case "water": "Log water"
        case "sleep": "Open sleep"
        case "mood", "energy": "Open check-ins"
        case "weight": "Open weight"
        case "pulse": "Open resting pulse"
        case "steps", "distance": "Open movement"
        case "minutes": "Open workouts"
        case "habits": "Open habits"
        case "routine": "Open routines"
        default: item.id.hasPrefix("tracker.") || TrackSignalDefinition.unlinked.contains { $0.id == item.id }
            ? "Open trackers" : nil
        }
    }
}

/// A connection applies to both surfaces on this device. It is a separate
/// confirmed action from saving a layout or pinning a widget.
struct TrackSignalLinkPicker: View {
    let id: String
    @Environment(\.trackSignals) private var sources
    @State private var options: [TrackerDefinitionValue] = []
    @State private var pending: TrackerDefinitionValue?
    @State private var showUnlink = false
    @State private var loading = true
    @State private var problem = false

    private var current: TrackerDefinitionValue? {
        guard let linked = sources?.links?.source(id) else { return nil }
        return options.first { $0.id == linked }
    }

    var body: some View {
        if let sources, !sources.locked,
           TrackSignalDefinition.unlinked.contains(where: { $0.id == id }) {
            VStack(alignment: .leading, spacing: 6) {
                Menu {
                    ForEach(options) { option in
                        Button {
                            pending = option
                        } label: {
                            Text(option.title)
                            if let unit = option.unitLabel { Text(unit) }
                            if current?.id == option.id { Image(systemName: "checkmark") }
                        }
                    }
                    if current != nil {
                        Button("Unlink", role: .destructive) { showUnlink = true }
                    }
                } label: {
                    HStack {
                        Text("Source")
                        Spacer()
                        Text(current?.title ?? String(localized: "Choose tracker"))
                        Image(systemName: "chevron.up.chevron.down").font(.caption)
                    }.frame(minHeight: 44)
                }
                .disabled(options.isEmpty)
                .accessibilityIdentifier("track.signal.link.\(id)")
                if problem {
                    Text("Couldn’t link this tracker. Try again.").font(.footnote)
                } else if !loading && options.isEmpty {
                    Text("Allow a numeric tracker on Home to use it here.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .privacySensitive()
            .task(id: sources.revision) {
                loading = true
                options = []
                let available = await sources.availableTrackers()
                guard !Task.isCancelled, !sources.locked else { return }
                options = available
                loading = false
            }
            .confirmationDialog(
                "Use this tracker on Track and Home?",
                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                titleVisibility: .visible, presenting: pending
            ) { value in
                Button("Use \(value.title)") {
                    let scope = sources.scope
                    Task {
                        let available = await sources.availableTrackers()
                        guard sources.scope == scope, let links = sources.links,
                              available.contains(where: { $0.id == value.id }) else { problem = true; return }
                        links.set(id, tracker: value.id)
                        problem = false
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in Text("This changes the source on this device.") }
            .confirmationDialog("Unlink on this device?", isPresented: $showUnlink, titleVisibility: .visible) {
                Button("Unlink", role: .destructive) { sources.links?.set(id, tracker: nil) }
                Button("Cancel", role: .cancel) {}
            }
            .onDisappear {
                options = []
                pending = nil
                showUnlink = false
            }
        }
    }
}

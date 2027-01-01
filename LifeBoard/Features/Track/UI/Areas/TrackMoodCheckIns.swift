import LifeBoardDomain
import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// Mood from its area: the 30-day trend, and each check-in to change or delete.
struct TrackMoodCheckInsSheet: View {
    let store: TrackFoundationStore
    @Environment(\.dismiss) private var dismiss
    @State private var showsPicker = false
    @State private var editing: MoodEnergyCheckInValue?

    var body: some View {
        PresentationScaffold(mode: .utility, readableWidth: 520) {
            NavigationStack {
                content
                    .navigationTitle("Mood")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { dismiss() }
                                .keyboardShortcut(.cancelAction)
                                .accessibilityIdentifier("track.mood.checkIns.close")
                        }
                    }
                    .safeAreaInset(edge: .bottom) { receipts }
            }
        }
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $showsPicker, onDismiss: reload) {
            MoodSheet(store: store.mood, closesAfterLog: true)
        }
        .sheet(item: $editing, onDismiss: reload) { checkIn in
            MoodSheet(store: store.mood, edit: edit(checkIn))
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button("Log mood") { showsPicker = true }
                    .buttonStyle(.lifeBoardPrimary)
                    .accessibilityIdentifier("track.mood.checkIns.log")
                TrackMoodTrendView(store: store)
                if store.checkIns.isEmpty == false {
                    SectionHeader("Check-ins")
                    ForEach(store.checkIns, id: \.id) { row($0) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .accessibilityIdentifier("track.mood.checkIns")
    }

    private func row(_ checkIn: MoodEnergyCheckInValue) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(FolioFeeling.word(for: checkIn.mood)).lifeboardFont(.bodyEmphasis)
                Text(TrackSectionCopy.moodCheckInDetail(checkIn))
                    .lifeboardFont(.caption1)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            Spacer(minLength: 8)
            Menu {
                Button("Edit", systemImage: "pencil") { editing = checkIn }
                if let receipt = store.activeCorrection(domain: .mood, sourceID: checkIn.id) {
                    Button("Undo last edit", systemImage: "arrow.uturn.backward") {
                        Task { await store.undoCorrection(receipt) }
                    }
                }
                Button("Delete", systemImage: "trash", role: .destructive) {
                    Task { await store.deleteMood(checkIn, offersUndo: true) }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Actions for \(FolioFeeling.word(for: checkIn.mood)) check-in")
        }
        .privacySensitive()
    }

    private var receipts: some View {
        VStack(spacing: 8) {
            TrackDeletionReceiptBar(store: store, domains: [.mood])
            MoodReceiptBar(store: store.mood)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func edit(_ checkIn: MoodEnergyCheckInValue) -> MoodEdit {
        MoodEdit(
            checkIn: checkIn,
            save: { await store.saveMood($0) },
            delete: { Task { await store.deleteMood(checkIn, offersUndo: true) } }
        )
    }

    private func reload() {
        Task { await store.load() }
    }
}

private struct TrackMoodTrendView: View {
    let store: TrackFoundationStore

    var body: some View {
        switch MoodTrendProjector.project(store.checkIns) {
        case .empty:
            TrackEmptyStateRow(
                String(localized: "No mood trend yet"),
                detail: String(localized: "Shows after 3 check-ins."),
                symbol: "chart.line.downtrend.xyaxis"
            )
        case let .light(sampleCount):
            TrackEmptyStateRow(
                String(localized: "No mood trend yet"),
                detail: String(localized: "\(sampleCount) of 3 check-ins"),
                symbol: "ellipsis"
            )
        case let .ready(summary):
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Last 30 days").font(.lifeboard(.headline))
                        Text(TrackSectionCopy.moodTrendDescription(summary))
                            .font(.lifeboard(.caption1))
                            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    }
                    Spacer()
                    Text("^[\(summary.sampleCount) check-in](inflect: true)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
                MoodTrendStrip(points: summary.dailyPoints)
            }
            .trackClayCard()
            .privacySensitive()
            .accessibilityElement(children: .combine)
        }
    }
}

private struct MoodTrendStrip: View {
    let points: [MoodTrendPoint]

    var body: some View {
        GeometryReader { geometry in
            // Positioned by date, not by index: two check-ins a week apart
            // used to sit as close as two a day apart.
            let first = points.map(\.day).min() ?? Date()
            let span = max(1, (points.map(\.day).max() ?? first).timeIntervalSince(first))
            let coordinates = points.map { point in
                CGPoint(
                    x: points.count == 1 ? geometry.size.width / 2 : geometry.size.width * CGFloat(point.day.timeIntervalSince(first) / span),
                    y: geometry.size.height * CGFloat(1 - ((point.valence + 4) / 8))
                )
            }
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: geometry.size.height / 2))
                    path.addLine(to: CGPoint(x: geometry.size.width, y: geometry.size.height / 2))
                }
                .stroke(Color(SemanticColorTokens.foundationHairline), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                Path { path in
                    guard let first = coordinates.first else { return }
                    path.move(to: first)
                    for coordinate in coordinates.dropFirst() { path.addLine(to: coordinate) }
                }
                // Ink, not the pale accent: a line is a glyph on paper.
                .stroke(
                    Color(SemanticColorTokens.foundationApricotInk),
                    style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
                )

                ForEach(Array(points.enumerated()), id: \.element.id) { index, _ in
                    Circle()
                        .fill(Color(SemanticColorTokens.foundationSurfaceSolid))
                        .overlay {
                            Circle().stroke(Color(SemanticColorTokens.foundationApricotInk), lineWidth: 2)
                        }
                        .frame(width: 9, height: 9)
                        .position(coordinates[index])
                }
            }
        }
        .frame(height: 62)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mood over time")
        .accessibilityValue(accessibilitySummary)
    }

    /// The same points the strip draws, oldest first, in words.
    private var accessibilitySummary: String {
        let ordered = points.sorted { $0.day < $1.day }
        guard let first = ordered.first, let last = ordered.last else { return String(localized: "No check-ins") }
        func feeling(_ valence: Double) -> String {
            switch valence {
            case 1.5...: String(localized: "lighter")
            case ..<(-1.5): String(localized: "heavier")
            default: String(localized: "in between")
            }
        }
        let start = first.day.formatted(.dateTime.month(.abbreviated).day())
        let end = last.day.formatted(.dateTime.month(.abbreviated).day())
        let days = TrackSectionCopy.dayCount(ordered.count)
        let opening = feeling(first.valence)
        let latest = feeling(last.valence)
        return String(localized: "\(days), \(start) to \(end). Started \(opening), most recently \(latest).")
    }
}

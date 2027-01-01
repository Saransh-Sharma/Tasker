import SwiftUI
import UIKit

/// The default occupant of the day's decision slot: how much room is left, and
/// the only entry point to the working-hours composer the budget is derived
/// from.
struct PlanCapacityCard: View {
    let capacity: CapacityBudget
    @Binding var showsWorkingHours: Bool
    var onMakeItFit: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize
    private var capacityLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            capacityLayout {
                VStack(alignment: .leading, spacing: 3) {
                    Text(capacity.overloadDuration > 0 ? "Over capacity" : "Open time")
                        .font(.headline)
                    Text(PlanSectionCopy.loadLabel(capacity))
                        .font(.caption)
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                }
                if !typeSize.isAccessibilitySize { Spacer() }
                HStack {
                    Group {
                        if typeSize.isAccessibilitySize {
                            Text(PlanSectionCopy.duration(capacity.usableDuration))
                                .font(.body.monospacedDigit().weight(.semibold))
                                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            NumericRoll(
                                value: capacity.usableDuration / 3_600,
                                fractionDigits: capacity.usableDuration.truncatingRemainder(dividingBy: 3_600) == 0 ? 0 : 1,
                                unit: String(localized: "hr")
                            )
                        }
                    }
                    .accessibilityLabel("\(PlanSectionCopy.duration(capacity.usableDuration)) usable")
                    .boundedToScrollPort()
                    if typeSize.isAccessibilitySize { Spacer() }
                    Button { showsWorkingHours = true } label: {
                        Image(systemName: "slider.horizontal.3")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Working hours")
                }
            }
            ProgressView(value: PlanSectionCopy.loadFraction(capacity))
                .tint(PlanSectionCopy.loadColor(capacity))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityLabel("Planned time")
                .boundedToScrollPort()
            // Capacity says how much room is left; this says how much of the day
            // is left to spend it in. The two together are the actual question.
            CelestialDaypartIndicator()
                .frame(height: 44)
                .accessibilityIdentifier("plan.capacity.daypart")
            capacityLayout {
                Label(
                    "\(PlanSectionCopy.duration(capacity.plannedEstimatedDuration)) planned",
                    systemImage: "checkmark.circle"
                )
                if !typeSize.isAccessibilitySize { Spacer() }
                if capacity.isEstimateIncomplete {
                    Label(
                        capacity.missingEstimateCount == 1
                            ? String(localized: "1 task not estimated")
                            : String(localized: "\(capacity.missingEstimateCount) tasks not estimated"),
                        systemImage: "questionmark.circle"
                    )
                } else {
                    Label("All estimated", systemImage: "checkmark.shield")
                }
            }
            .font(.caption)
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            .boundedToScrollPort()
            if V2FeatureFlags.evaMakeItFitTodayV1Enabled, let onMakeItFit {
                Button(action: onMakeItFit) {
                    Label(
                        capacity.overloadDuration > 0 ? "Make it fit" : "Adjust today",
                        systemImage: "arrow.left.and.right.circle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityHint("Deadlines don\u{2019}t change")
                .accessibilityIdentifier("plan.capacity.makeItFit")
            }
        }
        .homeAmbientArtwork(.scheduleCapacity)
        .foundationClayCard(floating: true)
        .accessibilityIdentifier("plan.capacity")
    }
}

/// A local, fixed-width mark. Due instants and pressure on the whole day have
/// separate thresholds. The host filters inaccessible and completed records.
struct FolioUrgency: View {
    enum Source: Equatable {
        case deadline(Date)
        case capacity(Int, conflict: Bool)
    }

    struct Reading: Equatable {
        let segments: Int
        let label: String
    }

    let source: Source
    private let showsLabel: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var clockRevision = 0

    init(due: Date) {
        source = .deadline(due)
        showsLabel = true
    }

    init(overrun: Int, conflict: Bool = false, showsLabel: Bool = true) {
        source = .capacity(overrun, conflict: conflict)
        self.showsLabel = showsLabel
    }

    /// TaskEditorSchedule and Inbox encode a day-only deadline as local midnight.
    static func timedDeadline(_ due: Date?, calendar: Calendar = .current) -> Date? {
        guard let due, due != calendar.startOfDay(for: due) else { return nil }
        return due
    }

    static func reading(_ source: Source, now: Date) -> Reading? {
        switch source {
        case .deadline(let due):
            let remaining = due.timeIntervalSince(now)
            if remaining < 0 {
                let late = Int(-remaining / 60)
                return Reading(segments: 4, label: late == 0 ? String(localized: "Just overdue") : String(localized: "\(late) min late"))
            }
            let minutes = Int(ceil(remaining / 60))
            if remaining > 3600 {
                let date = due.formatted(date: Calendar.current.isDate(due, inSameDayAs: now) ? .omitted : .abbreviated, time: .shortened)
                return Reading(segments: 1, label: String(localized: "Due \(date)"))
            }
            return Reading(
                segments: remaining > 1800 ? 1 : remaining > 600 ? 2 : 3,
                label: remaining == 0 ? String(localized: "Due now") : String(localized: "In \(minutes) min")
            )
        case .capacity(let minutes, let conflict):
            if conflict { return Reading(segments: 4, label: String(localized: "Schedule conflict")) }
            guard minutes > 0 else { return nil }
            return Reading(segments: minutes >= 60 ? 3 : minutes >= 30 ? 2 : 1, label: String(localized: "\(minutes) min over"))
        }
    }

    var body: some View {
        switch source {
        case .deadline(let due):
            // Wake at the deadline's minute boundaries, even for due times
            // with nonzero seconds. One additional tick marks the first late second.
            TimelineView(DeadlineTicks(due: due)) { tick in
                indicator(at: tick.date)
            }
            .id(due)
            .id(clockRevision)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { clockRevision &+= 1 }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                clockRevision &+= 1
            }
        case .capacity:
            indicator(at: .now)
        }
    }

    @ViewBuilder
    private func indicator(at date: Date) -> some View {
        if let reading = Self.reading(source, now: date) {
            let ink = color(for: reading.segments)
            HStack(spacing: 6) {
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(0..<4, id: \.self) { index in
                        Capsule()
                            .fill(index < reading.segments ? ink : ink.opacity(0.18))
                            .frame(width: 3, height: 6 + CGFloat(index) * 2)
                    }
                }
                if showsLabel {
                    Text(reading.label)
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: reading.segments)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(reading.label))
            .accessibilityHidden(!showsLabel)
            .accessibilityIdentifier("folio.urgency")
        }
    }

    private func color(for segments: Int) -> Color {
        switch segments {
        case 1: Color(SemanticColorTokens.foundationSageInk)
        case 2: Color(SemanticColorTokens.foundationSunInk)
        case 3: Color(SemanticColorTokens.foundationApricotInk)
        default: Color(SemanticColorTokens.foundationDanger)
        }
    }

    private struct DeadlineTicks: TimelineSchedule {
        let due: Date
        func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnySequence<Date> {
            AnySequence(sequence(first: startDate) { last in
                let elapsed = last.timeIntervalSince(due)
                if elapsed == 0 { return due.addingTimeInterval(1) }
                return due.addingTimeInterval((floor(elapsed / 60) + 1) * 60)
            })
        }
    }
}

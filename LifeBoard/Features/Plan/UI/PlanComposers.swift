import SwiftUI
import UIKit

/// One set of defaults for a new time block, shared by Plan's block composer
/// and the capture tray's time-block host. They had drifted: one started at
/// 9:00 AM even when that was hours ago, one allowed 3 hours and the other 4,
/// and only one of them refused an empty title.
enum TimeBlockDraft {
    static let minuteRange: ClosedRange<Double> = 15...240
    static let minuteStep: Double = 15
    static let defaultMinutes: Double = 45

    /// Today: the next quarter hour. Any other day: 9 AM.
    static func defaultStart(on day: Date, now: Date = Date(), calendar: Calendar = .current) -> Date {
        TaskWhenSelection.defaultStart(on: day, now: now, calendar: calendar)
    }

    static func isValid(title: String) -> Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    static func durationLabel(minutes: Double) -> String {
        LifeBoardDuration.text(minutes: Int(minutes))
    }
}

/// The duration row both block composers share.
struct TimeBlockDurationField: View {
    @Binding var minutes: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Duration", value: TimeBlockDraft.durationLabel(minutes: minutes))
            Slider(value: $minutes, in: TimeBlockDraft.minuteRange, step: TimeBlockDraft.minuteStep)
                .accessibilityLabel("Duration")
                .accessibilityValue(TimeBlockDraft.durationLabel(minutes: minutes))
        }
    }
}

struct PlanBlockComposer: View {
    let day: PlanningDay
    let save: (String, Date, TimeInterval) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var start: Date
    @State private var minutes = TimeBlockDraft.defaultMinutes

    init(day: PlanningDay, save: @escaping (String, Date, TimeInterval) -> Void) {
        self.day = day
        self.save = save
        let base = day.startDate() ?? Date()
        _start = State(initialValue: TimeBlockDraft.defaultStart(on: base))
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Block title", text: $title, prompt: Text("Block title").foregroundColor(Color(SemanticColorTokens.inkSecondary)))
                    .accessibilityIdentifier("plan.block.title")
                DatePicker("Starts", selection: $start, displayedComponents: [.hourAndMinute])
                TimeBlockDurationField(minutes: $minutes)
            }
            // The warm canvas behind the grouped list, not the system's pure white
            // (light) or pure black (dark) grouped background.
            .scrollContentBackground(.hidden)
            .background { GrainedCanvas() }
            .navigationTitle("New time block")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { save(title, start, minutes * 60); dismiss() }
                        .disabled(TimeBlockDraft.isValid(title: title) == false)
                        .accessibilityIdentifier("plan.block.add")
                }
            }
        }
        .escapeCancels { dismiss() }
        .accessibilityIdentifier("plan.block.composer")
    }
}

struct PlanWorkingHoursComposer: View {
    let store: PlanStore
    @State private var day: PlanningDay
    @State private var weekly = false
    @State private var isSaving = false
    @State private var failed = false
    @State private var zoneChanged = false
    @Environment(\.dismiss) private var dismiss
    @State private var activeWeekdays: Set<Int>
    @State private var start: Date
    @State private var end: Date
    @State private var bufferMinutes: Double

    init(store: PlanStore) {
        self.store = store
        let profile = store.workingProfile
        let day = store.selectedDay
        _day = State(initialValue: day)
        let intervals = profile?.intervalsByWeekday ?? [:]
        let weekday = store.calendar.component(.weekday, from: day.startDate(calendar: store.calendar) ?? Date())
        let first = intervals[weekday]?.first ?? WorkingHoursInterval(startMinute: 9 * 60, endMinute: 17 * 60)
        let shift = profile?.hours(on: day)
        _activeWeekdays = State(initialValue: Set(intervals.keys.isEmpty ? Array(2...6) : Array(intervals.keys)))
        _start = State(initialValue: Self.clock(shift?.startMinute ?? first.startMinute))
        _end = State(initialValue: Self.clock(shift?.endMinute ?? first.endMinute))
        _bufferMinutes = State(initialValue: (shift?.buffer ?? profile?.bufferDuration ?? 30 * 60) / 60)
    }

    // Picker dates use an ordinary day. Only the wall-clock fields are
    // applied to the reviewed date, including on a daylight saving boundary.
    private static func clock(_ minutes: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 15,
                                                  hour: (minutes / 60) % 24, minute: minutes % 60)) ?? Date()
    }

    private var shift: DatedPlanningHours {
        func minutes(_ value: Date) -> Int {
            Calendar.current.component(.hour, from: value) * 60 + Calendar.current.component(.minute, from: value)
        }
        return DatedPlanningHours(day: day, startMinute: minutes(start), endMinute: minutes(end),
                                  buffer: bufferMinutes * 60)
    }

    private func submit(restore: Bool = false) {
        guard !isSaving else { return }
        guard day == store.selectedDay, day.timeZoneIdentifier == TimeZone.current.identifier else {
            zoneChanged = true
            return
        }
        let value = shift
        isSaving = true
        failed = false
        Task {
            let saved = await store.saveWorkingHours(
                activeWeekdays: activeWeekdays, startMinute: value.startMinute, endMinute: value.endMinute,
                bufferDuration: value.buffer, on: weekly ? nil : day, restoreDefault: restore
            )
            isSaving = false
            if saved { dismiss() } else { failed = true }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Apply to", selection: $weekly) {
                        Text("This date").tag(false)
                        Text("Weekly").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if let date = day.startDate(calendar: store.calendar) {
                        Text(date.formatted(date: .long, time: .omitted))
                    }
                    Text(day.timeZoneIdentifier).font(.caption)
                    if zoneChanged {
                        Text("The day or time zone changed. Reopen planning hours to review it.")
                    } else if failed {
                        Text("Hours weren’t saved. Try again.")
                    }
                }
                if weekly {
                    Section("Working days") {
                        HStack {
                            ForEach(1...7, id: \.self) { weekday in
                                Button {
                                    if activeWeekdays.contains(weekday) { activeWeekdays.remove(weekday) }
                                    else { activeWeekdays.insert(weekday) }
                                } label: {
                                    Text(weekdayLabel(weekday))
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity, minHeight: 36)
                                        .background(activeWeekdays.contains(weekday) ? Color(SemanticColorTokens.foundationSurfaceSelected) : .clear, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(activeWeekdays.contains(weekday) ? .isSelected : [])
                            }
                        }
                    }
                }
                Section("Daily hours") {
                    DatePicker("Starts", selection: $start, displayedComponents: .hourAndMinute)
                    DatePicker("Ends", selection: $end, displayedComponents: .hourAndMinute)
                    if shift.startMinute == shift.endMinute {
                        Text("Choose a different end time.")
                    } else if shift.endMinute < shift.startMinute {
                        Text(weekly ? "Choose This date for an overnight shift." : "Ends the following day")
                    }
                    if !weekly, let available = store.previewHours(shift) {
                        LabeledContent("After fixed plans and buffer", value: LifeBoardDuration.text(seconds: available.usableDuration))
                            .monospacedDigit()
                            .accessibilityIdentifier("plan.hours.preview")
                    }
                }
                Section("Buffer") {
                    Text(bufferMinutes < 1
                         ? String(localized: "No buffer")
                         : String(localized: "\(LifeBoardDuration.text(minutes: Int(bufferMinutes))) free each day"))
                    Slider(value: $bufferMinutes, in: 0...180, step: 15)
                        .accessibilityLabel("Buffer")
                }
                if !weekly, store.workingProfile?.hours(on: day) != nil {
                    Button("Use weekly hours") { submit(restore: true) }
                }
            }
            .disabled(isSaving)
            .interactiveDismissDisabled(isSaving)
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
                zoneChanged = true
            }
            // The warm canvas behind the grouped list, not the system's pure white
            // (light) or pure black (dark) grouped background.
            .scrollContentBackground(.hidden)
            .background { GrainedCanvas() }
            .navigationTitle("Working hours")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { submit() }
                        .disabled(isSaving || zoneChanged || shift.startMinute == shift.endMinute ||
                                  (weekly && (activeWeekdays.isEmpty || shift.endMinute < shift.startMinute)))
                }
            }
        }
        .escapeCancels { dismiss() }
    }

    private func weekdayLabel(_ weekday: Int) -> String {
        let symbols = Calendar.current.veryShortStandaloneWeekdaySymbols
        return symbols.indices.contains(weekday - 1) ? symbols[weekday - 1] : "\(weekday)"
    }
}

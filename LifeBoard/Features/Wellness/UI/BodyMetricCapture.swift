import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// One body measurement being entered.
///
/// It opens on the last value, or empty when there is none: a number nobody
/// measured must not be one tap from being saved.
struct BodyMetricDraft: Equatable {
    let kind: BodyMetricKind
    /// False for a first entry, which is typed rather than nudged.
    let hasStart: Bool
    private(set) var unit: WellnessDisplayUnit
    var number: Double { didSet { conversion = nil } }
    var text = "" { didSet { conversion = nil } }
    private var conversion: Double?
    private let draftID = UUID()

    init(
        kind: BodyMetricKind,
        existing: BodyMetricSample? = nil,
        last: BodyMetricSample? = nil,
        unit: WellnessDisplayUnit? = nil
    ) {
        let unit = existing?.displayUnit ?? unit ?? last?.displayUnit ?? kind.canonicalUnit
        let start = (existing ?? last).flatMap { try? $0.value(in: unit) }
        self.kind = kind
        self.unit = unit
        hasStart = start != nil
        number = Self.rounded(start ?? 0, digits: Self.tape(for: kind, unit: unit).digits)
    }

    var value: Double? {
        if let conversion { return conversion }
        let entered = hasStart ? number : Double(
            text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        )
        return entered.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }

    var canSave: Bool { value != nil }

    var units: [WellnessDisplayUnit] { WellnessDisplayPreferences.units(for: kind) }

    /// The last value is converted. A typed one keeps its digits, because the
    /// person is naming the unit they typed it in.
    mutating func use(_ newUnit: WellnessDisplayUnit) {
        if hasStart,
           let converted = try? BodyMetricSample(kind: kind, value: number, unit: unit).value(in: newUnit) {
            number = Self.rounded(converted, digits: Self.tape(for: kind, unit: newUnit).digits)
        }
        unit = newUnit
    }

    /// A unit switch in the editor converts the entered measurement. Keep
    /// full precision behind the rounded display until the person edits it.
    mutating func convert(to newUnit: WellnessDisplayUnit) {
        guard newUnit != unit, units.contains(newUnit) else { return }
        guard let value, let converted = try? BodyMetricSample(
            kind: kind, value: value, unit: unit
        ).value(in: newUnit) else {
            unit = newUnit
            return
        }
        let digits = Self.tape(for: kind, unit: newUnit).digits
        unit = newUnit
        number = Self.rounded(converted, digits: digits)
        if !hasStart {
            text = converted.formatted(.number.grouping(.never).precision(.fractionLength(0...digits)))
        }
        conversion = converted
    }

    func sample(replacing existing: BodyMetricSample? = nil, at date: Date = Date()) throws -> BodyMetricSample {
        guard let value else { throw WellnessRepositoryError.invalidValue }
        return try BodyMetricSample(
            id: existing?.id ?? draftID,
            kind: kind,
            value: value,
            unit: unit,
            observedAt: existing?.observedAt ?? date,
            capturedTimeZone: existing?.capturedTimeZone ?? .autoupdatingCurrent,
            source: existing?.source ?? .manual,
            sourceIdentifier: existing?.sourceIdentifier,
            note: existing?.note,
            createdAt: existing?.createdAt ?? date,
            updatedAt: date
        )
    }

    /// Tape geometry per metric and unit: a weight tape and a heart-rate tape
    /// are the same control with different steps.
    static func tape(
        for kind: BodyMetricKind,
        unit: WellnessDisplayUnit
    ) -> (range: ClosedRange<Double>, step: Double, coarse: Double, digits: Int) {
        switch kind {
        case .bodyMass:
            unit == .pounds ? (40...660, 0.2, 10, 1) : (20...300, 0.1, 5, 1)
        case .bodyFatPercentage:
            (3...70, 0.1, 5, 1)
        case .waistCircumference:
            unit == .inches ? (16...80, 0.25, 5, 2) : (40...200, 0.5, 10, 1)
        case .restingHeartRate:
            (30...200, 1, 10, 0)
        }
    }

    private static func rounded(_ value: Double, digits: Int) -> Double {
        let scale = pow(10, Double(digits))
        return (value * scale).rounded() / scale
    }
}

/// The value and its unit. A first entry is an empty field; later ones are the
/// tape, because most entries are a small move from the last reading.
struct BodyMetricValueSection: View {
    @Binding var draft: BodyMetricDraft
    let identifier: String

    var body: some View {
        ComposerSection(draft.kind.title) {
            if draft.hasStart {
                BodyMetricTape(draft: $draft, identifier: identifier)
            } else {
                ComposerField(
                    draft.kind.title,
                    prompt: draft.unit.symbol,
                    text: $draft.text,
                    keyboard: .decimalPad,
                    showsLabel: false,
                    identifier: identifier
                )
            }
            if draft.units.count > 1 {
                OptionRail(
                    "Unit",
                    selection: Binding(get: { draft.unit }, set: { draft.convert(to: $0) }),
                    values: draft.units,
                    identifierPrefix: "wellness.capture.unit",
                    title: \.symbol
                )
            }
        }
    }
}

private struct BodyMetricTape: View {
    @Binding var draft: BodyMetricDraft
    let identifier: String

    var body: some View {
        let tape = BodyMetricDraft.tape(for: draft.kind, unit: draft.unit)
        ValueDrum(
            draft.kind.title,
            value: $draft.number,
            in: tape.range,
            step: tape.step,
            coarseStep: tape.coarse,
            unit: draft.unit.symbol,
            fractionDigits: tape.digits,
            identifier: identifier
        )
    }
}

struct BodyMetricCapture: View {
    let existing: BodyMetricSample?
    let onSave: (BodyMetricSample) async -> Bool
    @State private var isSaving = false
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss
    @State private var draft: BodyMetricDraft
    @State private var pending: BodyMetricSample?
    @State private var reviewMessage: String?
    @State private var successTrigger = 0

    init(
        kind: BodyMetricKind,
        existing: BodyMetricSample? = nil,
        last: BodyMetricSample? = nil,
        unit: WellnessDisplayUnit? = nil,
        onSave: @escaping (BodyMetricSample) async -> Bool
    ) {
        self.existing = existing
        self.onSave = onSave
        _draft = State(initialValue: BodyMetricDraft(kind: kind, existing: existing, last: last, unit: unit))
    }

    // Only overlays here, never a content-distorting effect: this is a sheet
    // root with text fields, and distorting it drew a blank panel on device.
    var body: some View {
        ComposerScaffold(
            title: draft.kind.title,
            confirmTitle: String(localized: "Save"),
            isConfirmEnabled: draft.canSave && !isSaving && existing?.source.permitsManualCorrection != false,
            identifier: "wellness.capture",
            onConfirm: prepare
        ) {
            BodyMetricValueSection(draft: $draft, identifier: "wellness.capture.value")
            if failed { Text("Couldn’t save measurement. Try again.").foregroundStyle(.secondary) }
            BodyMetricReviewSection(message: reviewMessage) {
                if let pending { save(pending) }
            }
        }
        .disabled(isSaving)
        .interactiveDismissDisabled(isSaving)
        .onChange(of: draft) { _, _ in
            failed = false
            reviewMessage = nil
            pending = nil
        }
        .lifeboardCompletionBurst(trigger: successTrigger)
        .lifeboardHealthSyncPulse(trigger: successTrigger)
        .lifeBoardMotion(.contentInsertion, value: reviewMessage)
    }

    private func prepare() {
        guard let sample = try? draft.sample(replacing: existing) else { return }
        switch WellnessOutlierPolicy().review(kind: draft.kind, normalizedValue: sample.normalizedValue) {
        case .accepted:
            save(sample)
        case .requiresConfirmation(let message):
            pending = sample
            reviewMessage = message
        }
    }

    private func save(_ sample: BodyMetricSample) {
        guard !isSaving, sample.source.permitsManualCorrection else { return }
        isSaving = true
        Task {
            failed = !(await onSave(sample))
            isSaving = false
            guard !failed else { return }
            successTrigger &+= 1
            dismiss()
        }
    }
}

private struct BodyMetricReviewSection: View {
    let message: String?
    let confirm: () -> Void

    var body: some View {
        if let message {
            ComposerSection(String(localized: "Check this value"), detail: message) {
                Button("Save anyway", action: confirm)
                    .buttonStyle(.lifeBoardPrimary)
                    .accessibilityIdentifier("wellness.capture.confirmOutlier")
            }
        }
    }
}

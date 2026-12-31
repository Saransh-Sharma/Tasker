import LifeBoardUI
import SwiftUI

/// A name, a target and a date. Everything else is under More.
struct GoalComposer: View {
    let existing: GoalDefinition?
    let save: (GoalDraft) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var form: GoalForm
    @State private var commitPhase: LifeBoardComposerPhase = .idle

    init(
        existing: GoalDefinition? = nil,
        save: @escaping (GoalDraft) async -> Bool
    ) {
        self.existing = existing
        self.save = save
        _form = State(initialValue: GoalForm(existing: existing))
    }

    var body: some View {
        ComposerScaffold(
            title: existing == nil ? String(localized: "New goal") : String(localized: "Edit goal"),
            identifier: "track.goal.composer"
        ) {
            GoalNameSection(title: $form.title)
            GoalTargetSection(form: $form)
            GoalDateSection(hasDate: $form.hasDate, date: $form.date)
            GoalMoreSection(form: $form)
        } commit: {
            ComposerCommitBar(
                title: existing == nil ? "Create goal" : "Save goal",
                phase: commitPhase,
                isEnabled: form.canCommit,
                identifier: "track.goal.commit",
                action: commit
            )
        }
        // No completion burst: this is a reversible log, and DESIGN.md keeps
        // the burst for completions. The commit bar's success is the feedback.
    }

    private func commit() {
        if case .running = commitPhase { return }
        commitPhase = .running(progress: nil)
        Task {
            if await save(form.draft) {
                commitPhase = .success(receipt: .init())
                dismiss()
            } else {
                commitPhase = .recoverableFailure(.init(
                    message: String(localized: "Couldn’t save goal."),
                    recovery: .retry
                ))
            }
        }
    }
}

private struct GoalNameSection: View {
    @Binding var title: String

    var body: some View {
        ComposerSection("Goal") {
            ComposerField(
                "Goal title",
                prompt: "Goal name",
                text: $title,
                showsLabel: false,
                identifier: "track.goal.title"
            )
        }
    }
}

private struct GoalTargetSection: View {
    @Binding var form: GoalForm

    var body: some View {
        ComposerSection("Target") {
            AdaptiveStack(alignment: .top, spacing: 12) {
                ComposerField(
                    "Amount", prompt: "12", text: $form.target,
                    keyboard: .decimalPad, identifier: "track.goal.target"
                )
                if form.measure == .duration {
                    Text("minutes")
                        .font(.lifeboard(.body))
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .frame(minHeight: 44)
                } else {
                    ComposerField("Unit", prompt: "books", text: $form.unit, identifier: "track.goal.unit")
                }
            }
        }
    }
}

private struct GoalDateSection: View {
    @Binding var hasDate: Bool
    @Binding var date: Date

    var body: some View {
        ComposerSection("Date") {
            Toggle("Due by a date", isOn: $hasDate)
                .toggleStyle(.lifeBoardClay)
                .accessibilityIdentifier("track.goal.hasDate")
            if hasDate {
                DateCapsuleRow("Due", selection: $date, components: [.date], identifier: "track.goal.date")
            }
        }
        .lifeBoardMotion(.localState, value: hasDate)
    }
}

private struct GoalMoreSection: View {
    @Binding var form: GoalForm
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button {
                Haptic.pick.play()
                isOpen.toggle()
            } label: {
                HStack(spacing: 8) {
                    Text("More").font(.lifeboard(.bodyStrong))
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.lifeboard(.caption1))
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? String(localized: "expanded") : String(localized: "collapsed"))
            .accessibilityIdentifier("track.goal.more")
            if isOpen {
                if form.hasTarget { GoalMeasureSection(form: $form) }
                GoalCheckInSection(form: $form)
                GoalMeaningSection(whyItMatters: $form.whyItMatters)
            }
        }
        .lifeBoardMotion(.localState, value: isOpen)
    }
}

private struct GoalMeasureSection: View {
    @Binding var form: GoalForm

    var body: some View {
        ComposerSection("Measure") {
            OptionRail(
                "Measured by",
                selection: $form.measure,
                values: GoalForm.measures,
                identifierPrefix: "track.goal.type",
                title: { $0.displayName }
            )
            ComposerField(
                "Starting value", prompt: "0", text: $form.start,
                keyboard: .decimalPad, identifier: "track.goal.start"
            )
        }
    }
}

private struct GoalCheckInSection: View {
    @Binding var form: GoalForm

    var body: some View {
        ComposerSection("Check-ins") {
            OptionRail(
                "Intent",
                selection: $form.intent,
                values: GoalIntent.allCases,
                identifierPrefix: "track.goal.intent",
                title: { $0.displayName }
            )
            OptionRail(
                "Confidence",
                selection: $form.confidence,
                values: [GoalConfidence?.none] + GoalConfidence.allCases.map(Optional.some),
                identifierPrefix: "track.goal.confidence",
                title: { $0.map(\.displayName) ?? String(localized: "Not set") }
            )
            MenuRow(
                "How often",
                selection: $form.checkInCadence,
                values: GoalCheckInCadence.allCases,
                title: GoalComposerCopy.checkInTitle,
                identifier: "track.goal.checkIn"
            )
        }
    }
}

private struct GoalMeaningSection: View {
    @Binding var whyItMatters: String

    var body: some View {
        ComposerSection("Why it matters") {
            ComposerField(
                "Why it matters",
                prompt: "Add a reason",
                text: $whyItMatters,
                shape: .prose(lineLimit: 3...8),
                showsLabel: false
            )
        }
    }
}

private enum GoalComposerCopy {
    static func checkInTitle(_ cadence: GoalCheckInCadence) -> String {
        switch cadence {
        case .weekly: String(localized: "Weekly")
        case .biweekly: String(localized: "Every 2 weeks")
        case .monthly: String(localized: "Monthly")
        case .manual: String(localized: "No schedule")
        }
    }
}

struct GoalLinkComposer: View {
    let goal: GoalDefinition
    let sourcePickerRepository: any TypedSourcePickerRepository
    let save: (GoalLinkSource, UUID) async -> Bool
    @State private var isSaving = false
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss
    @State private var selection: TypedSourcePickerItem?
    @State private var showsPicker = false

    var body: some View {
        ComposerScaffold(
            title: String(localized: "Link progress"),
            confirmTitle: String(localized: "Link"),
            isConfirmEnabled: selection != nil && !isSaving,
            identifier: "goal.link.composer",
            onConfirm: {
                guard let selection, !isSaving else { return }
                isSaving = true
                Task {
                    failed = !(await save(Self.goalSource(for: selection.kind), selection.id))
                    isSaving = false
                    if !failed { dismiss() }
                }
            }
        ) {
            GoalLinkSourceSection(selection: selection) { showsPicker = true }
                .disabled(isSaving)
            if let target = goal.targetValue, let unit = goal.unitLabel {
                LabeledContent("Goal", value: "\(target.formatted()) \(unit)")
            }
            if failed { Text("Couldn’t link progress. Try again.").foregroundStyle(.secondary) }
        }
        .sheet(isPresented: $showsPicker) {
            TypedSourcePickerView(
                title: String(localized: "Choose a source"),
                kinds: TypedSourceKind.allCases,
                repository: sourcePickerRepository
            ) { item in selection = item }
        }
    }

    private static func goalSource(for kind: TypedSourceKind) -> GoalLinkSource {
        switch kind {
        case .task: .task
        case .project: .project
        case .habit: .habit
        case .routine: .routine
        case .trackerMeasure: .trackerMeasure
        }
    }
}

private struct GoalLinkSourceSection: View {
    let selection: TypedSourcePickerItem?
    let choose: () -> Void

    var body: some View {
        ComposerSection("Progress source") {
            Button(action: choose) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selection?.kind.title ?? String(localized: "Choose a source"))
                            .font(.lifeboard(.body))
                            .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        if let selection {
                            Text(selection.title)
                                .font(.lifeboard(.bodyStrong))
                                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.lifeboard(.caption1))
                        .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.lifeBoardClay(.well, cornerRadius: Radius.compact + 2))
            .accessibilityIdentifier("goal.link.chooseSource")
        }
    }
}

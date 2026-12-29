import SwiftUI

/// The week's direction and outcomes, as a section rather than two wizard steps.
///
/// The wizard asked for a focus statement on step one and outcomes on step two,
/// each behind a Continue button, before any task could be touched. Everything
/// here is the same data and the same persistence — `WeeklyPlannerViewModel` is
/// reused verbatim — with the sequencing removed. Saving is explicit because
/// unlike a task placement this is prose, and autosaving half-typed prose on
/// every keystroke is how you get a week whose stated focus is "Ship the".
struct WeeklyIntentionSection: View {
    @ObservedObject var viewModel: WeeklyPlannerViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var savedAt: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Focus this week")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                // These sit in a header that doesn't scroll on iPhone, so no drag
                // could put their keyboard away; Return does.
                TextField("One line", text: $viewModel.focusStatement, prompt: Text("One line").foregroundColor(Color(SemanticColorTokens.inkSecondary)), axis: .vertical)
                    .font(.subheadline)
                    .lineLimit(1...3)
                    .returnKeyEndsEditing(text: $viewModel.focusStatement)
                    .padding(.vertical, 9)
                    .padding(.horizontal, 12)
                    .lifeBoardClaySurface(.well)
                    .accessibilityIdentifier("plan.week.workspace.focusStatement")
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Goals")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                    Spacer()
                    if viewModel.canAddOutcome {
                        Button("Add", systemImage: "plus") { viewModel.addOutcomeDraft() }
                            .font(.caption.weight(.semibold))
                            .labelStyle(.titleOnly)
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("plan.week.workspace.addOutcome")
                    }
                }
                if viewModel.outcomeDrafts.isEmpty {
                    Text("Pick up to 3 goals")
                        .font(.caption)
                        .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
                }
                ForEach($viewModel.outcomeDrafts) { $draft in
                    HStack(spacing: 12) {
                        TextField("Goal", text: $draft.title, prompt: Text("Goal").foregroundColor(Color(SemanticColorTokens.inkSecondary)), axis: .vertical)
                            .font(.subheadline)
                            .lineLimit(1...2)
                            .returnKeyEndsEditing(text: $draft.title)
                        Button {
                            viewModel.removeOutcomeDraft(id: draft.id)
                        } label: {
                            Image(systemName: "minus.circle")
                                .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove goal")
                    }
                    .padding(.vertical, 9)
                    .padding(.horizontal, 12)
                    .lifeBoardClaySurface(.well)
                }
            }

            Toggle(isOn: $viewModel.minimumViableWeekEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Light week")
                        .font(.subheadline)
                    Text("Smallest version")
                        .font(.caption2)
                        .foregroundStyle(Color(SemanticColorTokens.inkTertiary))
                }
            }
            .accessibilityIdentifier("plan.week.workspace.minimumViableWeek")

            HStack(spacing: 12) {
                Button {
                    viewModel.save { }
                    savedAt = Date()
                    Haptic.settle.play()
                } label: {
                    if viewModel.isSaving {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Save focus")
                    }
                }
                .buttonStyle(.lifeBoardChip)
                .font(.subheadline.weight(.semibold))
                .disabled(viewModel.isSaving)
                .accessibilityIdentifier("plan.week.workspace.saveIntention")

                if let message = viewModel.saveMessage, savedAt != nil {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(Color(SemanticColorTokens.foundationSageInk))
                        .transition(.opacity)
                }
                Spacer(minLength: 0)
            }
            .lifeBoardMotion(.localState, value: viewModel.saveMessage)

            if let error = viewModel.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Color(SemanticColorTokens.foundationDanger))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Header

struct WeeklyWorkspaceHeader: View {
    let store: PlanStore
    @ObservedObject var intention: WeeklyPlannerViewModel
    @Binding var showsBriefing: Bool
    @Binding var showsIntention: Bool

    private var briefing: WeeklyOverdueBriefing { store.overdueBriefing() }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(WeeklyWorkspaceSectionCopy.weekRangeLabel(store: store))
                        .lifeboardFont(.title2)
                        .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    Text(WeeklyWorkspaceSectionCopy.headerSubtitle(store: store))
                        .font(.caption)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                }
                Spacer()
                if briefing.isEmpty == false {
                    Button {
                        showsBriefing = true
                    } label: {
                        Label("\(briefing.count)", systemImage: "clock.badge.exclamationmark")
                            .font(.caption.weight(.semibold))
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.lifeBoardChip)
                    .accessibilityLabel(briefing.headline)
                    .accessibilityIdentifier("plan.week.workspace.overdueBadge")
                }
            }
            intentionDisclosure
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    /// The wizard's first two steps — direction and outcomes — reduced to one
    /// optional disclosure.
    ///
    /// Available, never in the way. The wizard made these a gate: you answered
    /// "what matters this week?" before you were allowed to touch a task. They
    /// are worth writing and worth nobody being forced to.
    private var intentionDisclosure: some View {
        DisclosureGroup(isExpanded: $showsIntention) {
            WeeklyIntentionSection(viewModel: intention)
                .padding(.top, 8)
        } label: {
            HStack(spacing: 8) {
                Text("Focus and goals")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                if showsIntention == false, let summary = intentionSummary {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                        .lineLimit(1)
                }
            }
        }
        .accessibilityIdentifier("plan.week.workspace.intention")
    }

    /// Collapsed, the disclosure still says whether there is anything in it —
    /// otherwise a week's stated focus is invisible unless you go looking.
    private var intentionSummary: String? {
        let focus = intention.trimmedFocusStatement
        if focus.isEmpty == false { return "· \(focus)" }
        let outcomes = intention.activeOutcomeDraftCount
        guard outcomes > 0 else { return nil }
        return outcomes == 1 ? String(localized: "· 1 goal") : String(localized: "· \(outcomes) goals")
    }
}

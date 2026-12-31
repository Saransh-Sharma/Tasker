//
//  ConversationView.swift
//

import MarkdownUI
import SwiftData
import SwiftUI

extension MessageView {
    func handleDayHabitAction(_ action: EvaDayHabitAction, card: EvaDayHabitCard) {
        if action == .open {
            onOpenHabitFromCard?(card.habitID)
            return
        }
        guard let onPerformDayHabitAction else {
            appendDayOverviewNotice(String(localized: "Couldn’t update habit."))
            return
        }

        var overlay = dayHabitOverlayStates[card.habitID] ?? EvaDayHabitOverlayState()
        overlay.isProcessing = true
        overlay.statusMessage = nil
        dayHabitOverlayStates[card.habitID] = overlay

        onPerformDayHabitAction(action, card) { result in
            Task { @MainActor in
                var resolved = dayHabitOverlayStates[card.habitID] ?? EvaDayHabitOverlayState()
                resolved.isProcessing = false
                switch result {
                case .success:
                    resolved.statusMessage = habitActionSuccessMessage(action)
                    resolved.actions = [.open]
                    resolved.resolvedTodayState = habitActionDayState(action)
                    resolved.statusChips = [EvaDayStatusChip(
                        text: habitResolvedChipTitle(action),
                        tone: action == .lapsed || action == .logLapse ? "warning" : "accent"
                    )]
                    appendDayOverviewNotice(String(localized: "\(card.title) · \(habitActionSuccessMessage(action))"))
                case .failure(let error):
                    resolved.statusMessage = error.localizedDescription
                }
                dayHabitOverlayStates[card.habitID] = resolved
            }
        }
    }

    func appendDayOverviewNotice(_ notice: String) {
        guard dayOverviewNotices.contains(notice) == false else { return }
        dayOverviewNotices.append(notice)
    }

    func taskActionTitle(_ action: EvaDayTaskAction) -> String {
        switch action {
        case .done: return "Done"
        case .reopen: return "Reopen"
        case .tomorrow: return "Tomorrow"
        case .open: return "Open"
        }
    }

    func habitActionTitle(_ action: EvaDayHabitAction) -> String {
        switch action {
        case .done: return "Done"
        case .skip: return "Skip"
        case .stayedClean: return String(localized: "Stayed clean")
        case .lapsed: return String(localized: "Slipped")
        case .logLapse: return String(localized: "Log slip")
        case .open: return "Open"
        }
    }

    func habitResolvedChipTitle(_ action: EvaDayHabitAction) -> String {
        switch action {
        case .done: return "Done"
        case .skip: return "Skipped"
        case .stayedClean: return "Stayed clean"
        case .lapsed, .logLapse: return String(localized: "Slip logged")
        case .open: return "Open"
        }
    }

    func habitActionSuccessMessage(_ action: EvaDayHabitAction) -> String {
        switch action {
        case .done: return String(localized: "Logged")
        case .skip: return String(localized: "Skipped")
        case .stayedClean: return String(localized: "Clean day logged")
        case .lapsed: return String(localized: "Slip logged")
        case .logLapse: return String(localized: "Slip logged")
        case .open: return String(localized: "Opened")
        }
    }

    func habitActionDayState(_ action: EvaDayHabitAction) -> HabitDayState? {
        switch action {
        case .done, .stayedClean:
            return .success
        case .skip:
            return .skipped
        case .lapsed, .logLapse:
            return .failure
        case .open:
            return nil
        }
    }

    func dayChipColor(_ tone: String) -> Color {
        switch tone {
        case "danger":
            return Color.lifeboard(.statusDanger)
        case "warning":
            return Color.lifeboard(.statusWarning)
        default:
            return Color.lifeboard(.accentPrimary)
        }
    }

    /// The inline mini-editor: when and how long, plus the title for a new
    /// task. Writes an override; the envelope is rewritten at apply time.
    func evaCardInlineEditor(_ card: EvaProposalCard) -> some View {
        let binding = Binding<EvaProposalCardOverride>(
            get: { evaCardOverrides[card.id] ?? EvaProposalCardOverride(cardID: card.id) },
            set: { evaCardOverrides[card.id] = $0.isEmpty ? nil : $0 }
        )
        let start = binding.wrappedValue.scheduledStartAt ?? card.after?.scheduledStartAt ?? card.before?.scheduledStartAt ?? Date()
        let durations: [TimeInterval] = [15, 30, 45, 60, 90].map { $0 * 60 }
        return VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            DatePicker(
                "When",
                selection: Binding(get: { start }, set: { binding.wrappedValue.scheduledStartAt = $0 }),
                displayedComponents: [.date, .hourAndMinute]
            )
            .datePickerStyle(.compact)
            .font(.lifeboard(.caption1))
            .accessibilityIdentifier("eva.proposal.edit.when")
            HStack(spacing: Theme.Spacing.xs) {
                ForEach(durations, id: \.self) { duration in
                    let isOn = (binding.wrappedValue.estimatedDuration ?? card.after?.estimatedDuration) == duration
                    Button("\(Int(duration / 60)) min") {
                        binding.wrappedValue.estimatedDuration = isOn ? nil : duration
                    }
                    .buttonStyle(.lifeBoardChip)
                    .foregroundStyle(isOn ? Color.lifeboard(.accentPrimary) : Color.lifeboard(.textSecondary))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("eva.proposal.edit.duration.\(Int(duration / 60))")
                }
            }
            if card.kind == .create {
                TextField("Title", text: Binding(get: { binding.wrappedValue.title ?? card.title }, set: { binding.wrappedValue.title = $0 }), prompt: Text("Title").foregroundColor(Color(SemanticColorTokens.inkSecondary)))
                    .textFieldStyle(.plain)
                    // Clay well, not the system rounded border: that drew a pure white
                    // box on warm paper and a pure black one in dark appearance.
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .lifeBoardClaySurface(.well, cornerRadius: Radius.field)
                    .accessibilityIdentifier("eva.proposal.edit.title")
            }
            if evaCardOverrides[card.id] != nil {
                Button("Reset") { evaCardOverrides[card.id] = nil }
                    .font(.lifeboard(.caption1))
                    .frame(minHeight: 44)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("eva.proposal.edit.\(card.id.uuidString)")
    }

    func openEvaProposalCard(_ card: EvaProposalCard) {
        guard let task = evaTaskDefinition(for: card) else { return }
        onOpenTaskFromCard?(task)
    }

    func evaTaskDefinition(for card: EvaProposalCard) -> TaskDefinition? {
        if let reference = createdTaskReferencesByCardID[card.id], reference.kind == .task {
            return TaskDefinition(
                id: reference.recordID,
                title: reference.title,
                dueDate: card.after?.dueDate,
                scheduledStartAt: card.after?.scheduledStartAt,
                scheduledEndAt: card.after?.scheduledEndAt,
                estimatedDuration: card.after?.estimatedDuration
            )
        }
        guard let snapshot = card.after ?? card.before,
              let taskID = snapshot.taskID else {
            return nil
        }
        return TaskDefinition(
            id: taskID,
            iconSymbolName: snapshot.iconSymbolName,
            title: snapshot.title,
            dueDate: snapshot.dueDate,
            scheduledStartAt: snapshot.scheduledStartAt,
            scheduledEndAt: snapshot.scheduledEndAt,
            estimatedDuration: snapshot.estimatedDuration
        )
    }

    func toggleEvaSelection(_ card: EvaProposalCard) {
        if selectedEvaCardIDs.contains(card.id) {
            selectedEvaCardIDs.remove(card.id)
        } else {
            selectedEvaCardIDs.insert(card.id)
        }
        evaApplyMessage = nil
    }
}

import SwiftUI

/// Everything about a habit but its name: how often, how much, the small
/// version, one reminder, and the rest under More.
///
/// It edits a `HabitEditorDraft` and saves nothing itself, so the New habit
/// sheet and habit detail show the same form. `moreRows` adds rows only one of
/// them has, such as days off for a saved habit.
struct HabitEditorForm<MoreRows: View>: View {
    @Binding var draft: HabitEditorDraft
    @Binding var isMoreExpanded: Bool
    let lifeAreas: [LifeArea]
    let projects: [ProjectWithStats]
    let iconOptions: [HabitIconOption]
    /// Prefixes every accessibility identifier: "addHabit", "habitDetail".
    let identifierPrefix: String
    @ViewBuilder let moreRows: () -> MoreRows

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HabitFrequencySection(draft: $draft, identifierPrefix: identifierPrefix)
            if draft.isQuit == false || draft.amountChoice != .justDone {
                HabitAmountSection(draft: $draft, identifierPrefix: identifierPrefix)
            }
            if draft.offersSmallVersion {
                HabitSmallVersionSection(draft: $draft, identifierPrefix: identifierPrefix)
            }
            HabitReminderSection(draft: $draft, identifierPrefix: identifierPrefix)
            more
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeBoardMotion(.localState, value: layoutKey)
    }

    /// Changes only when a row comes or goes, so typing never animates.
    private var layoutKey: [String] {
        [
            draft.frequency.choice.rawValue, draft.amountChoice.rawValue,
            "\(draft.offersSmallVersion)", "\(draft.hasSmallVersion)", "\(draft.hasReminder)",
        ]
    }

    private var more: some View {
        CalmInlineReveal(
            title: String(localized: "More"),
            collapsedHint: moreSummary,
            isExpanded: $isMoreExpanded,
            accessibilityID: "\(identifierPrefix).more",
            onToggle: {
                Haptic.pick.play()
                isMoreExpanded.toggle()
            }
        ) {
            VStack(alignment: .leading, spacing: 20) {
                HabitKindSection(draft: $draft, identifierPrefix: identifierPrefix)
                HabitPlaceSection(
                    draft: $draft, lifeAreas: lifeAreas, projects: projects, identifierPrefix: identifierPrefix
                )
                moreRows()
                HabitAppearanceSection(draft: $draft, iconOptions: iconOptions, identifierPrefix: identifierPrefix)
                TextField(
                    "Notes", text: $draft.notes,
                    prompt: Text("Notes").foregroundColor(Color(SemanticColorTokens.inkSecondary)), axis: .vertical
                )
                .lineLimit(2...6)
                .textFieldStyle(TokenTextFieldStyle())
                .accessibilityIdentifier("\(identifierPrefix).notes")
            }
        }
    }

    /// "Build · General".
    private var moreSummary: String {
        [draft.kind.displayName, lifeAreas.first { $0.id == draft.lifeAreaID }?.name]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

extension HabitEditorForm where MoreRows == EmptyView {
    init(
        draft: Binding<HabitEditorDraft>, isMoreExpanded: Binding<Bool>, lifeAreas: [LifeArea],
        projects: [ProjectWithStats], iconOptions: [HabitIconOption], identifierPrefix: String
    ) {
        self.init(
            draft: draft, isMoreExpanded: isMoreExpanded, lifeAreas: lifeAreas, projects: projects,
            iconOptions: iconOptions, identifierPrefix: identifierPrefix, moreRows: { EmptyView() }
        )
    }
}

// MARK: - More

private struct HabitKindSection: View {
    @Binding var draft: HabitEditorDraft
    let identifierPrefix: String

    var body: some View {
        OptionRail(
            String(localized: "Type"),
            selection: Binding(get: { draft.kind }, set: { draft.setKind($0) }),
            values: Array(AddHabitKind.allCases),
            identifierPrefix: "\(identifierPrefix).type",
            title: { $0.displayName }
        )
        if draft.isQuit {
            OptionRail(
                String(localized: "Tracking"),
                selection: $draft.trackingMode,
                values: Array(AddHabitTrackingMode.allCases),
                identifierPrefix: "\(identifierPrefix).tracking",
                title: { $0.displayName }
            )
        }
    }
}

private struct HabitPlaceSection: View {
    @Binding var draft: HabitEditorDraft
    let lifeAreas: [LifeArea]
    let projects: [ProjectWithStats]
    let identifierPrefix: String

    private var areaProjects: [ProjectWithStats] {
        projects.filter { draft.lifeAreaID == nil || $0.project.lifeAreaID == draft.lifeAreaID }
    }

    /// A project belongs to one area, so another area lets it go.
    private var area: Binding<UUID?> {
        Binding(
            get: { draft.lifeAreaID },
            set: { newValue in
                draft.lifeAreaID = newValue
                let project = projects.first { $0.project.id == draft.projectID }
                if project?.project.lifeAreaID != newValue { draft.projectID = nil }
            }
        )
    }

    var body: some View {
        if lifeAreas.isEmpty == false {
            AdaptiveStack {
                HabitEditorLabel("Area")
                Spacer(minLength: 8)
                Picker("Area", selection: area) {
                    ForEach(lifeAreas, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(minHeight: 44)
                .accessibilityIdentifier("\(identifierPrefix).area")
            }
        }
        if areaProjects.isEmpty == false {
            AdaptiveStack {
                HabitEditorLabel("Project")
                Spacer(minLength: 8)
                Picker("Project", selection: $draft.projectID) {
                    Text("None").tag(UUID?.none)
                    ForEach(areaProjects, id: \.project.id) { Text($0.project.name).tag(Optional($0.project.id)) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(minHeight: 44)
                .accessibilityIdentifier("\(identifierPrefix).project")
            }
        }
    }
}

private struct HabitAppearanceSection: View {
    @Binding var draft: HabitEditorDraft
    let iconOptions: [HabitIconOption]
    let identifierPrefix: String

    private var family: HabitColorFamily { HabitColorFamily.family(for: draft.colorHex) }
    private var swatch: RoundedRectangle {
        RoundedRectangle(cornerRadius: CreationChipMetrics.compactCornerRadius, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(
                "Search icons", text: $draft.iconSearchQuery,
                prompt: Text("Search icons").foregroundColor(Color(SemanticColorTokens.inkSecondary))
            )
            .textFieldStyle(TokenTextFieldStyle())
            .accessibilityIdentifier("\(identifierPrefix).iconSearchField")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { ForEach(iconOptions.prefix(18)) { icon($0) } }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { ForEach(HabitColorFamily.allCases, id: \.rawValue) { colour($0) } }
            }
        }
    }

    private func icon(_ option: HabitIconOption) -> some View {
        let isSelected = draft.selectedIconSymbolName == option.symbolName
        return Button {
            Haptic.pick.play()
            draft.selectedIconSymbolName = option.symbolName
        } label: {
            Image(systemName: option.symbolName)
                .font(ClayTypography.bodyStrong)
                .foregroundStyle(isSelected ? Color.lifeboard.accentOnPrimary : Color.lifeboard.textPrimary)
                .frame(width: CreationChipMetrics.compactSwatchSize, height: CreationChipMetrics.compactSwatchSize)
                .background(isSelected ? Color.lifeboard.accentPrimary : Color.lifeboard.surfaceSecondary, in: swatch)
                .minimumHitTarget(CreationChipMetrics.hitHeight)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.displayName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func colour(_ option: HabitColorFamily) -> some View {
        Button {
            Haptic.pick.play()
            draft.colorHex = option.canonicalHex
        } label: {
            swatch
                .fill(Color(lifeboardHex: option.canonicalHex))
                .frame(width: CreationChipMetrics.compactSwatchSize, height: CreationChipMetrics.compactSwatchSize)
                .overlay {
                    if option == family {
                        Image(systemName: "checkmark")
                            .font(.lifeboard(.caption1).weight(.semibold))
                            .foregroundStyle(Color.lifeboard.accentOnPrimary)
                    }
                }
                .minimumHitTarget(CreationChipMetrics.hitHeight)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(option == family ? .isSelected : [])
    }
}

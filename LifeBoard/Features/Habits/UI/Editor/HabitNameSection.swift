import SwiftUI

/// The habit's name, the only thing a new habit needs, over the templates that
/// fill the whole form in one tap.
struct HabitNameSection: View {
    @Binding var name: String
    @FocusState.Binding var isFocused: Bool
    let selectedTemplateID: String?
    let onSubmit: () -> Void
    let onPickTemplate: (HabitTemplate) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(
                "Habit name", text: $name,
                prompt: Text("Habit name").foregroundColor(Color(SemanticColorTokens.inkSecondary))
            )
            .font(.lifeboard(.title3))
            .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
            .focused($isFocused)
            .submitLabel(.done)
            .onSubmit(onSubmit)
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .lifeBoardClaySurface(.well, cornerRadius: Radius.compact + 2)
            .accessibilityIdentifier("addHabit.nameField")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(HabitTemplateCatalog.all) { chip($0) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("addHabit.templates")
        }
    }

    private func chip(_ template: HabitTemplate) -> some View {
        let isSelected = template.id == selectedTemplateID
        return Button {
            Haptic.pick.play()
            onPickTemplate(template)
        } label: {
            Text("\(template.title) · \(template.targetSummary)")
                .font(.lifeboard(isSelected ? .bodyStrong : .body))
                .foregroundStyle(Color(isSelected ? SemanticColorTokens.inkPrimary : SemanticColorTokens.inkSecondary))
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .lifeBoardClaySurface(isSelected ? .raised : .well, cornerRadius: Radius.pill)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(template.title), \(template.targetSummary)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("addHabit.template.\(template.id)")
    }
}

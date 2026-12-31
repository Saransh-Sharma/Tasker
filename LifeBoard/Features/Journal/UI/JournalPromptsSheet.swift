import SwiftUI

/// The prompt library. Choosing one puts it above the writing line; the saved
/// entry keeps the prompt's id.
struct JournalPromptsSheet: View {
    let onChoose: (JournalPrompt) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(JournalPromptLibrary.sets) { set in
                    Section {
                        ForEach(set.prompts) { prompt in
                            Button {
                                onChoose(prompt)
                                dismiss()
                            } label: {
                                Text(prompt.title).font(.body)
                                    .frame(minHeight: 44, alignment: .leading)
                            }
                            .accessibilityIdentifier("journal.prompts.\(prompt.id)")
                        }
                    } header: {
                        Label(set.title, systemImage: set.systemImage)
                    }
                }
            }
            .navigationTitle("Prompts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier("journal.prompts.sheet")
    }
}

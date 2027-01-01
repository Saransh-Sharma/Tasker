import SwiftUI

/// The live portrait and all style choices are a private draft until Choose.
/// Only one renderer is needed, including while browsing all eighteen shapes.
struct FolioSidekickPicker: View {
    typealias Identity = FolioSidekickIdentity
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var draft = Identity.current
    @State private var looks: [String: Identity] = [:]
    @State private var styling = false
    @State private var darkPreview: Bool?
    @State private var previewGesture: String?
    @State private var revision = 0

    private var isDark: Bool { darkPreview ?? (scheme == .dark) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                portrait
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if styling { styleOptions } else { shapeOptions }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .frame(maxWidth: 600)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .id(styling)
                Button {
                    if styling {
                        draft.confirm()
                        dismiss()
                    } else {
                        styling = true
                    }
                } label: {
                    Text(styling ? "Choose \(draft.name)" : "Customize \(draft.name)")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 38)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .frame(maxWidth: 600)
                .accessibilityIdentifier(styling ? "sidekick.confirm" : "sidekick.customize")
            }
            .navigationTitle(styling ? "Finish and eyes" : "Choose a shape")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if styling {
                        Button("Back", systemImage: "chevron.backward") { styling = false }
                    } else {
                        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    }
                }
                if styling {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    }
                }
            }
            .task(id: revision) {
                guard previewGesture != nil else { return }
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { previewGesture = nil }
            }
        }
        .presentationDetents([.large])
    }

    private var portrait: some View {
        VStack(spacing: 6) {
            FolioSidekick(size: typeSize.isAccessibilitySize ? 76 : 116, state: "idle",
                          preview: draft, gesture: previewGesture)
                .accessibilityHidden(true)
            Text(draft.name).font(.title2.bold())
            Text(draft.character.personality).font(.subheadline)
        }
        .foregroundStyle(isDark ? Color.white : Color.black)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background {
            let colors = isDark
                ? [Color(red: 0.13, green: 0.22, blue: 0.32), Color(red: 0.17, green: 0.15, blue: 0.24)]
                : [Color(red: 0.83, green: 0.93, blue: 0.97), Color(red: 1, green: 0.94, blue: 0.82)]
            RoundedRectangle(cornerRadius: 28).fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
        }
        .overlay(alignment: .topTrailing) {
            Button {
                darkPreview = !isDark
            } label: {
                Image(systemName: isDark ? "sun.max" : "moon")
                    .frame(width: 44, height: 44)
                    .background(.regularMaterial, in: Circle())
            }
            .accessibilityLabel(isDark ? "Preview on light" : "Preview on dark")
            .padding(10)
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: 600)
    }

    private var shapeOptions: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 145 : 88), spacing: 10)], spacing: 10) {
            ForEach(Identity.cast) { character in
                let choice = looks[character.id] ?? Identity(character)
                tile(choice, title: choice.name, selected: draft.shape == character.id) {
                    guard draft.shape != character.id else { return }
                    looks[draft.shape] = draft
                    var next = choice
                    next.reactions = draft.reactions
                    draft = next
                    play("hop")
                }
                .accessibilityLabel("\(character.name), \(character.id)")
                .accessibilityIdentifier("sidekick.shape.\(character.id)")
            }
        }
    }

    @ViewBuilder
    private var styleOptions: some View {
        Text("Finish").font(.headline).accessibilityAddTraits(.isHeader)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 145 : 74), spacing: 8)], spacing: 8) {
            ForEach(Identity.finishes, id: \.self) { finish in
                tile(styled(finish), title: finish.capitalized, selected: draft.finish == finish) {
                    draft.finish = finish
                    play("nod")
                }
                .accessibilityIdentifier("sidekick.finish.\(finish)")
            }
        }
        Text("Eyes").font(.headline).accessibilityAddTraits(.isHeader)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 145 : 72), spacing: 8)], spacing: 8) {
            ForEach(Identity.eyeStyles, id: \.self) { eyes in
                Button {
                    draft.eyes = eyes
                    play("wink")
                } label: {
                    VStack(spacing: 6) {
                        eyePair(eyes)
                        Text(eyes.capitalized).font(.caption)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .padding(.vertical, 4)
                    .modifier(SidekickChoiceStyle(selected: draft.eyes == eyes))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(eyes) eyes")
                .accessibilityIdentifier("sidekick.eyes.\(eyes)")
            }
        }
        Text("Reactions").font(.headline).accessibilityAddTraits(.isHeader)
        Picker("Reactions", selection: $draft.reactions) {
            ForEach(Identity.Reactions.allCases, id: \.self) { mode in
                Text(mode.rawValue.capitalized).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("sidekick.reactions")
    }

    private func eyePair(_ eyes: String) -> some View {
        let width: CGFloat = ["block", "big"].contains(eyes) ? 11 : 7
        let height: CGFloat = eyes == "dot" ? 7 : eyes == "tall" ? 18 : eyes == "oval" ? 10 : 13
        return HStack(spacing: 9) {
            ForEach(0..<2) { _ in
                RoundedRectangle(cornerRadius: eyes == "block" ? 2 : width / 2)
                    .frame(width: width, height: height)
            }
        }
        .frame(height: 20)
        .accessibilityHidden(true)
    }

    private func tile(_ identity: Identity, title: String, selected: Bool,
                      choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            VStack(spacing: 4) {
                FolioSidekickThumbnail(choice: identity).frame(width: 55, height: 55)
                Text(title).font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .modifier(SidekickChoiceStyle(selected: selected))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func styled(_ finish: String) -> Identity {
        var choice = draft
        choice.finish = finish
        return choice
    }

    private func play(_ gesture: String) {
        guard !reduceMotion else { return }
        previewGesture = gesture
        revision &+= 1
    }
}

private struct SidekickChoiceStyle: ViewModifier {
    let selected: Bool
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16)
        content
            .background(selected ? Color.accentColor.opacity(0.13) : Color.secondary.opacity(0.07), in: shape)
            .overlay { shape.stroke(selected ? Color.accentColor : .clear, lineWidth: 2) }
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                        .padding(5)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(shape)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

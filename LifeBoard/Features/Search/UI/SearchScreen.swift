import LifeBoardUI
import SwiftUI

struct SearchScreen: View {
    let model: SearchModel
    let onOpen: (SearchHit) -> Void
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: SwiftUITokens.spacing.s12) {
            field
            scopes
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, SwiftUITokens.spacing.s32)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.horizontal, SwiftUITokens.spacing.s16)
        .padding(.top, SwiftUITokens.spacing.s8)
        // On the way back from a result the list matters, not the keyboard.
        .onAppear { if model.text.isEmpty { isTyping = true } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search.screen")
    }

    // MARK: Field

    private var field: some View {
        HStack(spacing: SwiftUITokens.spacing.s8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .accessibilityHidden(true)
            textField
            if model.showsProgress {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Loading…")
            }
            if model.text.isEmpty == false { clearButton }
        }
        .lifeboardFont(.body)
        .padding(.leading, SwiftUITokens.spacing.s16)
        .padding(.trailing, model.text.isEmpty ? SwiftUITokens.spacing.s16 : SwiftUITokens.spacing.s4)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .onTapGesture { isTyping = true }
        .lifeBoardClaySurface(.well, cornerRadius: Radius.field)
    }

    private var textField: some View {
        TextField(
            "Search",
            text: Binding(get: { model.text }, set: { model.update(text: $0) }),
            prompt: Text("Search").foregroundColor(Color(SemanticColorTokens.inkSecondary))
        )
        .foregroundStyle(Color.lifeboard(.textPrimary))
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .submitLabel(.search)
        .focused($isTyping)
        .onSubmit { model.submit() }
        .accessibilityIdentifier("search.field")
    }

    private var clearButton: some View {
        Button {
            model.update(text: "")
            isTyping = true
        } label: {
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Clear search")
        .accessibilityIdentifier("search.field.clear")
    }

    private var scopes: some View {
        LensPicker(
            String(localized: "Search in"),
            selection: Binding(get: { model.scope }, set: { model.choose($0) }),
            values: SearchScope.allCases,
            identifierPrefix: "search.scope",
            title: \.title,
            identifier: \.rawValue
        )
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if let results = model.results {
            SearchResultList(
                results: results,
                scope: model.scope,
                couldNotUnlock: model.couldNotUnlock,
                onOpen: { hit in
                    isTyping = false
                    onOpen(hit)
                },
                onUnlock: { Task { await model.unlockJournal() } },
                onSearchAll: { model.choose(.all) },
                onRetry: { model.refresh() }
            )
        } else if model.text.isEmpty, model.recents.isEmpty == false {
            recents
        }
    }

    private var recents: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Recent")
                    .lifeboardFont(.headline)
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: SwiftUITokens.spacing.s8)
                Button("Clear") { model.clearRecents() }
                    .lifeboardFont(.buttonSmall)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .accessibilityLabel("Clear recent searches")
                    .accessibilityIdentifier("search.recents.clear")
            }
            ForEach(model.recents, id: \.self) { recent in
                OpenRow(title: recent, accessibilityID: "search.recent", open: {
                    isTyping = false
                    model.repeatRecent(recent)
                })
            }
        }
    }
}

import SwiftUI

/// What the project page's menu asks for.
enum ProjectOrganizeRequest: Equatable {
    case sectionsAndTags
    case saveAsTemplate
}

/// A project's sections, the app's tags and the saved templates.
struct ProjectOrganizeSheet: View {
    let store: ProjectOrganizeStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .padding(16)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
            }
            .background { GrainedCanvas() }
            .navigationTitle("Sections and tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                UndoReceiptBar(receipts: store.receipts, identifier: "project.organize.receipt")
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
        .escapeCancels { dismiss() }
        .task { await store.load() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("project.organize")
    }

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .loading:
            ProgressView("Loading…").frame(maxWidth: .infinity, minHeight: 120)
        case .failed:
            StatusSurface(
                state: .recoverableError,
                title: String(localized: "Couldn’t load sections"),
                message: "",
                actionTitle: String(localized: "Try again"),
                action: { Task { await store.load() } }
            )
        case .ready:
            VStack(alignment: .leading, spacing: 16) {
                if let failure = store.failure {
                    Text(failure)
                        .lifeboardFont(.support)
                        .foregroundStyle(Color(SemanticColorTokens.foundationDanger))
                        .accessibilityIdentifier("project.organize.failure")
                }
                ProjectSectionNames(store: store)
                ProjectTagNames(store: store)
                ProjectTemplateNames(store: store)
            }
            .lifeBoardMotion(.contentInsertion, value: store.sections)
            .lifeBoardMotion(.contentInsertion, value: store.tags)
            .lifeBoardMotion(.contentInsertion, value: store.templates)
        }
    }
}

private struct ProjectSectionNames: View {
    let store: ProjectOrganizeStore

    var body: some View {
        ProjectNameGroup(title: "Sections", empty: "No sections", isEmpty: store.sections.isEmpty) {
            ForEach(store.sections) { item in
                ProjectNameRow(
                    item: item,
                    identifier: "project.organize.section",
                    onRename: { await store.renameSection(item.id, to: $0) },
                    onDelete: { await store.deleteSection(item.id) }
                )
            }
            TaskEditorNameField(
                prompt: "New section",
                failure: store.newNameFailure ?? String(localized: "Couldn’t add section. Try again."),
                identifier: "project.organize.section.new",
                onAdd: { await store.addSection(named: $0) }
            )
        }
    }
}

private struct ProjectTagNames: View {
    let store: ProjectOrganizeStore

    var body: some View {
        ProjectNameGroup(title: "Tags", empty: "No tags", isEmpty: store.tags.isEmpty) {
            ForEach(store.tags) { item in
                ProjectNameRow(
                    item: item,
                    identifier: "project.organize.tag",
                    onRename: { await store.renameTag(item.id, to: $0) },
                    onDelete: { await store.deleteTag(item.id) }
                )
            }
            TaskEditorNameField(
                prompt: "New tag",
                failure: store.newNameFailure ?? String(localized: "Couldn’t add tag. Try again."),
                identifier: "project.organize.tag.new",
                onAdd: { await store.addTag(named: $0) }
            )
        }
    }
}

private struct ProjectTemplateNames: View {
    let store: ProjectOrganizeStore

    var body: some View {
        ProjectNameGroup(title: "Templates", empty: "No templates", isEmpty: store.templates.isEmpty) {
            ForEach(store.templates) { item in
                ProjectNameRow(
                    item: item,
                    identifier: "project.organize.template",
                    onRename: { await store.renameTemplate(item.id, to: $0) },
                    onDelete: { await store.deleteTemplate(item.id) }
                )
            }
            Button("Save as template", systemImage: "folder.badge.plus") {
                Task { await store.saveAsTemplate() }
            }
            .lifeboardFont(.buttonSmall)
            .frame(minHeight: 44)
            .disabled(store.isSavingTemplate)
            .accessibilityIdentifier("project.organize.template.save")
        }
    }
}

private struct ProjectNameGroup<Rows: View>: View {
    let title: LocalizedStringKey
    let empty: LocalizedStringKey
    let isEmpty: Bool
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .lifeboardFont(.headline)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .accessibilityAddTraits(.isHeader)
            if isEmpty {
                Text(empty)
                    .lifeboardFont(.support)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
            }
            rows
        }
        .taskEditorSurface()
    }
}

/// Holds the store for the project page, so a receipt outlives the sheet.
private struct ProjectOrganizer: ViewModifier {
    @Binding var request: ProjectOrganizeRequest?
    @State private var store: ProjectOrganizeStore
    @State private var showsSheet = false

    init(request: Binding<ProjectOrganizeRequest?>, store: ProjectOrganizeStore) {
        _request = request
        _store = State(initialValue: store)
    }

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                UndoReceiptInset(receipts: store.receipts, identifier: "project.receipt")
            }
            .onChange(of: request) { _, asked in
                guard let asked else { return }
                request = nil
                switch asked {
                case .sectionsAndTags:
                    showsSheet = true
                case .saveAsTemplate:
                    // Failure and Undo both show in the sheet.
                    Task { if await store.saveAsTemplate() == false { showsSheet = true } }
                }
            }
            .sheet(isPresented: $showsSheet) { ProjectOrganizeSheet(store: store) }
    }
}

extension View {
    /// Sections, tags and "Save as template" for the project page.
    func projectOrganizer(
        _ request: Binding<ProjectOrganizeRequest?>,
        projectID: UUID,
        dependencies: PlanFeatureDependencies,
        onChanged: @escaping @MainActor () async -> Void
    ) -> some View {
        modifier(ProjectOrganizer(
            request: request,
            store: ProjectOrganizeStore(projectID: projectID, dependencies: dependencies, onChanged: onChanged)
        ))
    }
}

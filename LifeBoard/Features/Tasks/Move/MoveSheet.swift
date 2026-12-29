import SwiftUI
import UIKit

extension View {
    /// Asks where the tasks go and moves them in one tap. `onMoved` runs only
    /// when something was saved; hand its result to a receipt with Undo.
    func moveSheet(
        taskIDs: [UUID],
        isPresented: Binding<Bool>,
        onMoved: @escaping @MainActor (MoveResult) -> Void
    ) -> some View {
        sheet(isPresented: isPresented) {
            PresentationScaffold(mode: .utility, readableWidth: 520) {
                MoveSheet(taskIDs: taskIDs, onMoved: onMoved) { isPresented.wrappedValue = false }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

struct MoveSheet: View {
    /// What the person chose; kept so "Try again" repeats exactly that.
    private enum Choice: Equatable {
        case destination(MoveDestination)
        case action(MoveSecondaryAction)
    }

    private enum Failure: Equatable {
        case load
        case save(Choice)
    }

    let taskIDs: [UUID]
    let onMoved: @MainActor (MoveResult) -> Void
    let onClose: @MainActor () -> Void

    @Environment(\.moveTasks) private var moveTasks
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var options: MoveOptions?
    @State private var failure: Failure?
    @State private var isSaving = false
    @State private var picksDay = false
    @State private var pickedDay = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    failureNotice
                    if let options { rows(options) }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: onClose)
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("task.move.close")
                }
            }
            .navigationDestination(isPresented: $picksDay) { dayPicker }
        }
        .task(id: taskIDs) { await load() }
        .interactiveDismissDisabled(isSaving)
        .accessibilityIdentifier("task.move.sheet")
    }

    private var title: String {
        taskIDs.count == 1 ? String(localized: "Move") : String(localized: "Move \(taskIDs.count) tasks")
    }

    private func rows(_ options: MoveOptions) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(options.rows) { row in
                rowButton(
                    title: row.kind.title,
                    systemImage: row.kind.systemImage,
                    fact: row.time.map { MoveDestination.time($0) },
                    identifier: "task.move.\(row.kind.rawValue)"
                ) {
                    if let destination = row.destination {
                        commit(.destination(destination))
                    } else {
                        Haptic.pick.play()
                        failure = nil
                        picksDay = true
                    }
                }
            }
            if options.more.isEmpty == false {
                Divider().padding(.vertical, 8)
                Text("More")
                    .lifeboardFont(.support)
                    .foregroundStyle(Color.lifeboard(.textSecondary))
                    .accessibilityAddTraits(.isHeader)
                ForEach(options.more) { action in
                    rowButton(
                        title: action.title,
                        systemImage: action.systemImage,
                        role: action == .delete ? .destructive : nil,
                        identifier: "task.move.more.\(action.rawValue)"
                    ) {
                        if action == .keepAsIs { onClose() } else { commit(.action(action)) }
                    }
                }
            }
        }
        .disabled(isSaving)
    }

    private func rowButton(
        title: String,
        systemImage: String,
        fact: String? = nil,
        role: ButtonRole? = nil,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        let ink = Color.lifeboard(role == .destructive ? .statusDanger : .textPrimary)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        return Button(role: role, action: action) {
            layout {
                Label(title, systemImage: systemImage)
                    .lifeboardFont(.body)
                    .foregroundStyle(ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let fact {
                    Text(fact)
                        .lifeboardFont(.support)
                        .monospacedDigit()
                        .foregroundStyle(Color.lifeboard(.textSecondary))
                }
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private var dayPicker: some View {
        ScrollView {
            VStack(spacing: 16) {
                failureNotice
                DatePicker(
                    "Day",
                    selection: $pickedDay,
                    in: Calendar.current.startOfDay(for: Date())...,
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .labelsHidden()
            }
            .padding(16)
        }
        .navigationTitle("Pick a day")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Move") { commit(.destination(.day(pickedDay))) }
                    .disabled(isSaving)
                    .accessibilityIdentifier("task.move.day.confirm")
            }
        }
    }

    @ViewBuilder
    private var failureNotice: some View {
        if let failure {
            HStack(spacing: 12) {
                Text(failure == .load ? "Couldn’t load task." : "Couldn’t move task.")
                    .lifeboardFont(.support)
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Try again") { retry(failure) }
                    .lifeboardFont(.buttonSmall)
                    .frame(minHeight: 44)
                    .disabled(isSaving)
                    .accessibilityIdentifier("task.move.retry")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("task.move.error")
        }
    }

    private func retry(_ failure: Failure) {
        switch failure {
        case .load: _Concurrency.Task { await load() }
        case .save(let choice): commit(choice)
        }
    }

    private func load() async {
        guard let moveTasks else {
            failure = .load
            return
        }
        let now = Date()
        do {
            let tasks = try await moveTasks.useCase.tasks(ids: taskIDs)
            let windows = await moveTasks.freeWindows(now)
            options = MoveOptions.available(for: tasks, now: now, freeWindows: windows)
            failure = nil
        } catch {
            logError(event: "task_move_load_unavailable", message: "Could not load tasks to move", fields: ["error": String(describing: error)])
            failure = .load
        }
    }

    private func commit(_ choice: Choice) {
        guard isSaving == false, let moveTasks else { return }
        isSaving = true
        _Concurrency.Task {
            defer { isSaving = false }
            do {
                let result = switch choice {
                case .destination(let destination):
                    try await moveTasks.useCase.move(taskIDs: taskIDs, to: destination)
                case .action(let action):
                    try await moveTasks.useCase.perform(action, taskIDs: taskIDs)
                }
                failure = nil
                if let text = result.receiptText {
                    Haptic.commit.play()
                    UIAccessibility.post(notification: .announcement, argument: text)
                    onMoved(result)
                }
                onClose()
            } catch {
                Haptic.fail.play()
                logError(event: "task_move_unsaved", message: "Could not save a task move", fields: ["error": String(describing: error)])
                failure = .save(choice)
            }
        }
    }
}

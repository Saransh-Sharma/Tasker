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
        /// `answers` are for the tasks whose third move this is.
        case destination(MoveDestination, answers: [UUID: ThirdMoveChoice] = [:])
        case action(MoveSecondaryAction)
    }

    /// A move waiting for its third-move answers, one task at a time.
    private struct Asking: Equatable {
        let destination: MoveDestination
        var answers: [UUID: ThirdMoveChoice]
        let question: ThirdMoveQuestion
        let title: String?
    }

    private enum Failure: Equatable {
        case load
        case save(Choice)
    }

    let taskIDs: [UUID]
    var initialQuestion: ThirdMoveQuestion? = nil
    let onMoved: @MainActor (MoveResult) -> Void
    let onClose: @MainActor () -> Void

    @Environment(\.moveTasks) private var moveTasks
    @Environment(\.makeItFit) private var makeItFit
    @Environment(\.homeStartFocus) private var startFocus
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var asking: Asking?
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
                    if let asking {
                        thirdMove(asking)
                    } else if let options {
                        rows(options)
                    }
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

    private func thirdMove(_ asking: Asking) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title = asking.title {
                Text(title)
                    .lifeboardFont(.headline)
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ThirdMoveCard(
                title: asking.title ?? "",
                moveCount: asking.question.moveCount,
                since: asking.question.since,
                offersFocus: startFocus != nil,
                onPickDay: {
                    failure = nil
                    picksDay = true
                },
                onChoose: answer
            )
        }
        .disabled(isSaving)
    }

    private func answer(_ choice: ThirdMoveChoice) {
        guard let asking else { return }
        var answers = asking.answers
        answers[asking.question.taskID] = choice
        commit(.destination(asking.destination, answers: answers))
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
                Button("Move") {
                    if asking == nil { commit(.destination(.day(pickedDay))) } else { answer(.day(pickedDay)) }
                }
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
            if let initialQuestion {
                guard let makeItFit, let task = tasks.first, !task.isComplete,
                      task.id == initialQuestion.taskID, task.state.moveCount == initialQuestion.moveCount
                else {
                    onClose()
                    return
                }
                let title = try await makeItFit.titles([task.id])[task.id]
                asking = Asking(destination: .today, answers: [:], question: initialQuestion, title: title)
                failure = nil
                return
            }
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
        // The sheet is closed by the time a session starts.
        let startFocus = startFocus
        _Concurrency.Task {
            defer { isSaving = false }
            do {
                if let next = try await nextQuestion(for: choice) {
                    failure = nil
                    picksDay = false
                    asking = next
                    return
                }
                let result = try await save(choice, using: moveTasks.useCase)
                failure = nil
                if let text = result.receiptText {
                    Haptic.commit.play()
                    UIAccessibility.post(notification: .announcement, argument: text)
                    onMoved(result)
                }
                onClose()
                await Self.startFirstTenMinutes(for: choice, using: startFocus)
            } catch {
                Haptic.fail.play()
                logError(event: "task_move_unsaved", message: "Could not save a task move", fields: ["error": String(describing: error)])
                failure = .save(choice)
            }
        }
    }

    private func nextQuestion(for choice: Choice) async throws -> Asking? {
        guard case .destination(let destination, let answers) = choice, let makeItFit else { return nil }
        let open = try await makeItFit.plan.questions(moving: taskIDs, to: destination)
        guard let question = open.first(where: { answers[$0.taskID] == nil }) else { return nil }
        let title = try await makeItFit.titles([question.taskID])[question.taskID]
        return Asking(destination: destination, answers: answers, question: question, title: title)
    }

    private func save(_ choice: Choice, using moves: MoveTaskUseCase) async throws -> MoveResult {
        switch choice {
        case .destination(let destination, let answers):
            guard let makeItFit, destination != .alreadyDone else {
                return try await moves.move(taskIDs: taskIDs, to: destination)
            }
            return try await makeItFit.plan.move(taskIDs: taskIDs, to: destination, answers: answers)
        case .action(let action):
            return try await moves.perform(action, taskIDs: taskIDs)
        }
    }

    private static func startFirstTenMinutes(for choice: Choice, using startFocus: HomeStartFocusAction?) async {
        guard case .destination(_, let answers) = choice,
              let taskID = answers.first(where: { $0.value == .firstTenMinutes })?.key else { return }
        _ = await startFocus?.start(taskID, .init(timeBlockID: nil, duration: ThirdMoveChoice.focusDuration))
    }
}

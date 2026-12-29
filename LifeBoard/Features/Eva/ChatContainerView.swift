import Combine
import LifeBoardDomain
import SwiftData
import SwiftUI
import UIKit

extension Notification.Name {
    static let toggleChatHistory = Notification.Name("toggleChatHistory")
    static let requestEvaChatSettings = Notification.Name("requestEvaChatSettings")
    static let requestEvaChatNewThread = Notification.Name("requestEvaChatNewThread")
}

struct ChatContainerView: View {
    @EnvironmentObject var appManager: AppManager
    @Environment(LLMEvaluator.self) var llm
    @Environment(\.modelContext) private var modelContext

    var presentationMode: ChatPresentationMode = .normal
    var promptFocusRequestID: UInt64 = 0
    var onActivationChatEvent: ((EvaActivationChatEvent) -> Void)? = nil
    var onNavigationChromeChange: ((EvaChatNavigationChromeState) -> Void)? = nil
    var onComposerFocusChange: ((Bool) -> Void)? = nil
    var onOpenTaskDetail: (TaskDefinition) -> Void
    var onOpenHabitDetail: ((UUID) -> Void)? = nil
    var onOpenRecordFromCard: ((EvaRecordReference) -> Void)? = nil
    var onOpenNavigationTargetFromCard: ((EvaNavigationTarget) -> Void)? = nil
    var onPerformDayTaskAction: EvaDayTaskActionHandler? = nil
    var onPerformDayHabitAction: EvaDayHabitActionHandler? = nil

    @State private var currentThread: Thread? = nil
    @FocusState private var isPromptFocused: Bool
    @State private var showChats = false
    @State private var showSettings = false

    /// Chat history is one sheet at every width, over a single `ChatView`.
    ///
    /// This used to swap between a `NavigationSplitView` and a bare `ChatView`
    /// behind an `if`, gated on a layout class that was never injected. Once the
    /// shell did inject it, the split would have nested a second sidebar inside
    /// the shell's own navigation, and a Split View or Mac window resize across
    /// the breakpoint would have rebuilt `ChatView` and dropped the unsent draft.
    ///
    /// Not `.inspector`: it re-hosts the main content, which loses the shell's
    /// custom environment — `evaComposerBottomClearance` fell to 0 and the
    /// composer dropped onto the dock (and the layout class and tokens went with
    /// it).
    var body: some View {
        ChatView(
            currentThread: $currentThread,
            isPromptFocused: $isPromptFocused,
            showChats: $showChats,
            showSettings: $showSettings,
            presentationMode: presentationMode,
            onActivationChatEvent: onActivationChatEvent,
            onOpenTaskDetail: onOpenTaskDetail,
            onOpenHabitDetail: onOpenHabitDetail,
            onOpenRecordFromCard: onOpenRecordFromCard,
            onOpenNavigationTargetFromCard: onOpenNavigationTargetFromCard,
            onPerformDayTaskAction: onPerformDayTaskAction,
            onPerformDayHabitAction: onPerformDayHabitAction,
            showsHistoryAction: true,
            promptFocusRequestID: promptFocusRequestID,
            storageDegradedReason: LLMDataController.isDegradedModeActive
                ? LLMDataController.degradedModeReason ?? "unknown"
                : nil,
            onNavigationChromeChange: onNavigationChromeChange,
            onComposerFocusChange: onComposerFocusChange
        )
        .environmentObject(appManager)
        .environment(llm)
        .sheet(isPresented: $showChats) {
            ChatsListView(currentThread: $currentThread, isPromptFocused: $isPromptFocused)
                .environmentObject(appManager)
                .presentationSizing(.form)
                .presentationDragIndicator(.hidden)
                .presentationDetents([.medium, .large])
                .presentationBackground { EvaSheetPaint() }
                .presentationCornerRadius(Theme.CornerRadius.modal)
        }
        .onReceive(NotificationCenter.default.publisher(for: .toggleChatHistory)) { _ in
            showChats.toggle()
        }
        .task {
            openReadmeScreenshotThreadIfNeeded()
            if let thread = EvaProposalDayReturn.shared.takeThread(in: modelContext) { currentThread = thread }
        }
    }

    @MainActor
    private func openReadmeScreenshotThreadIfNeeded() {
        guard currentThread == nil,
              ProcessInfo.processInfo.arguments.contains("-LIFEBOARD_TEST_README_LIFE_OS_TOUR") else {
            return
        }
        var descriptor = FetchDescriptor<Thread>(
            predicate: #Predicate<Thread> { thread in
                thread.title == "Launch day rescue plan"
            }
        )
        descriptor.fetchLimit = 1
        currentThread = try? modelContext.fetch(descriptor).first
    }
}

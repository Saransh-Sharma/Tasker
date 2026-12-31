import Foundation

enum ChatPendingResponsePhase: String, Equatable {
    case idle
    case buildingContext
    case assemblingPrompt
    case preparingModel
    case generating

    var isActive: Bool {
        self != .idle
    }
}

enum ChatPendingResponseStatusText {
    static func status(
        for phase: ChatPendingResponsePhase,
        isActivationPresentation: Bool,
        readingTaskCount: Int? = nil
    ) -> String? {
        guard phase.isActive else { return nil }
        // Shown only until the first words arrive, while those tasks are read.
        if phase == .generating, let readingTaskCount, readingTaskCount > 0 {
            return readingTaskCount == 1
                ? String(localized: "Reading 1 task…")
                : String(localized: "Reading \(readingTaskCount) tasks…")
        }

        let name = AssistantIdentityText.currentSnapshot().displayName
        if isActivationPresentation {
            switch phase {
            case .idle:
                return nil
            case .buildingContext:
                return String(localized: "Reading your tasks…")
            case .assemblingPrompt:
                return String(localized: "Thinking…")
            case .preparingModel:
                return String(localized: "Starting \(name)…")
            case .generating:
                return String(localized: "Drafting a plan…")
            }
        }

        switch phase {
        case .idle:
            return nil
        case .buildingContext:
            return String(localized: "Reading your tasks…")
        case .assemblingPrompt:
            return String(localized: "Thinking…")
        case .preparingModel:
            return String(localized: "Starting \(name)…")
        case .generating:
            return String(localized: "Writing…")
        }
    }
}

struct ChatMessageRenderModel: Identifiable, Equatable, Sendable {
    let id: UUID
    let role: Role
    let originalContent: String
    let displayContent: String
    let generatingTime: TimeInterval?
    let cardPayload: AssistantCardPayload?
    let thinkingText: String?
    let answerText: String?
    let isThinkingOpenEnded: Bool
    let markdownSourceHash: Int
    let sourceModelName: String?
    let contextReceipt: EvaContextReceiptSnapshot?
    let memoryCandidate: EvaMemoryCandidate?

    init(message: Message) {
        self.id = message.id
        self.role = message.role
        self.originalContent = message.content
        self.generatingTime = message.generatingTime
        self.cardPayload = AssistantCardCodec.decode(from: message.content)
        self.sourceModelName = message.sourceModelName
        self.contextReceipt = message.contextReceiptData.flatMap {
            try? JSONDecoder.evaCloud.decode(EvaContextReceiptSnapshot.self, from: $0)
        }
        self.memoryCandidate = message.memoryCandidateData.flatMap {
            try? JSONDecoder.evaCloud.decode(EvaMemoryCandidate.self, from: $0)
        }

        let cardFingerprint = Self.cardFingerprint(from: self.cardPayload)

        let displayContent: String
        if message.role == .assistant {
            displayContent = EvaModelSelection.isCloud(message.sourceModelName)
                ? EvaCloudOutputNormalizer.normalize(message.content)
                : LLMChatTextSanitizer.sanitizeForDisplay(
                    message.content,
                    modelName: message.sourceModelName
                )
        } else {
            displayContent = message.content
        }
        self.displayContent = displayContent

        let thinkingSplit = Self.processThinkingContent(displayContent, modelName: message.sourceModelName)
        self.thinkingText = thinkingSplit.thinking
        self.answerText = thinkingSplit.answer
        self.isThinkingOpenEnded = thinkingSplit.isOpenEnded

        var hasher = Hasher()
        hasher.combine(message.role.rawValue)
        hasher.combine(displayContent)
        hasher.combine(cardFingerprint)
        hasher.combine(self.sourceModelName ?? "")
        self.markdownSourceHash = hasher.finalize()
    }

    init(
        id: UUID = UUID(),
        role: Role,
        originalContent: String,
        displayContent: String,
        generatingTime: TimeInterval? = nil,
        sourceModelName: String? = nil
    ) {
        self.id = id
        self.role = role
        self.originalContent = originalContent
        self.displayContent = displayContent
        self.generatingTime = generatingTime
        self.sourceModelName = sourceModelName
        self.contextReceipt = nil
        self.memoryCandidate = nil
        self.cardPayload = AssistantCardCodec.decode(from: originalContent)
        let cardFingerprint = Self.cardFingerprint(from: self.cardPayload)
        let thinkingSplit = Self.processThinkingContent(displayContent, modelName: sourceModelName)
        self.thinkingText = thinkingSplit.thinking
        self.answerText = thinkingSplit.answer
        self.isThinkingOpenEnded = thinkingSplit.isOpenEnded

        var hasher = Hasher()
        hasher.combine(role.rawValue)
        hasher.combine(displayContent)
        hasher.combine(cardFingerprint)
        hasher.combine(sourceModelName ?? "")
        self.markdownSourceHash = hasher.finalize()
    }

    private static func processThinkingContent(_ content: String) -> (
        thinking: String?,
        answer: String?,
        isOpenEnded: Bool
    ) {
        processThinkingContent(content, modelName: nil)
    }

    private static func processThinkingContent(
        _ content: String,
        modelName: String?
    ) -> (
        thinking: String?,
        answer: String?,
        isOpenEnded: Bool
    ) {
        if EvaModelSelection.isCloud(modelName) {
            return (nil, content, false)
        }
        let extraction = LLMVisibleThinkingExtractor.extract(
            from: content,
            modelName: modelName,
            closeOpenThinkingBlock: false
        )
        if extraction.hasVisibleThinking {
            if EvaThinkingVisibilityPolicy.showsVisibleThinking == false {
                let answer = extraction.answerText?.trimmingCharacters(in: .whitespacesAndNewlines)
                return (
                    nil,
                    answer?.isEmpty == false ? answer : nil,
                    extraction.isOpenEnded
                )
            }
            return (
                extraction.thinkingText,
                extraction.answerText,
                extraction.isOpenEnded
            )
        }
        let answer = content.trimmingCharacters(in: .whitespacesAndNewlines)
        return (nil, answer.isEmpty ? nil : answer, false)
    }

    private static func cardFingerprint(from payload: AssistantCardPayload?) -> String? {
        guard let payload else { return nil }
        return AssistantCardCodec.encode(payload)
    }
}

struct ChatTranscriptSnapshot: Equatable, Sendable {
    let threadID: UUID?
    let title: String
    let recentUserMessageFragments: [String]
    let messages: [ChatMessageRenderModel]
    let containsUndoCard: Bool
    let identityHash: Int

    static let empty = ChatTranscriptSnapshot(
        threadID: nil,
        title: String(localized: "New chat"),
        recentUserMessageFragments: [],
        messages: [],
        containsUndoCard: false,
        identityHash: 0
    )

    init(thread: Thread?) {
        guard let thread else {
            self = .empty
            return
        }

        let sortedMessages = thread.sortedMessagesSnapshot()
        let renderMessages = sortedMessages.map(ChatMessageRenderModel.init(message:))
        let firstTitle = sortedMessages.first?.content.trimmingCharacters(in: .whitespacesAndNewlines)
        let recentUserMessageFragments = sortedMessages
            .filter { $0.role == .user }
            .suffix(2)
            .map { $0.content.lowercased() }

        var hasher = Hasher()
        hasher.combine(thread.id)
        for renderMessage in renderMessages {
            hasher.combine(renderMessage.id)
            hasher.combine(renderMessage.markdownSourceHash)
            hasher.combine(renderMessage.generatingTime?.bitPattern ?? 0)
        }

        self.threadID = thread.id
        self.title = firstTitle?.isEmpty == false ? firstTitle! : String(localized: "New chat")
        self.recentUserMessageFragments = recentUserMessageFragments
        self.messages = renderMessages
        self.containsUndoCard = renderMessages.contains { $0.cardPayload?.cardType == .undo }
        self.identityHash = hasher.finalize()
    }

    private init(
        threadID: UUID?,
        title: String,
        recentUserMessageFragments: [String],
        messages: [ChatMessageRenderModel],
        containsUndoCard: Bool,
        identityHash: Int
    ) {
        self.threadID = threadID
        self.title = title
        self.recentUserMessageFragments = recentUserMessageFragments
        self.messages = messages
        self.containsUndoCard = containsUndoCard
        self.identityHash = identityHash
    }
}

struct ChatLiveOutputState: Equatable {
    let responseID: UUID?
    let threadID: UUID?
    let text: String
    let sourceModelName: String?
    let runtimePhase: LLMChatRuntimePhase
    let isRunning: Bool
    let pendingPhase: ChatPendingResponsePhase
    let pendingStatusText: String?

    static let empty = ChatLiveOutputState(
        responseID: nil,
        threadID: nil,
        text: "",
        sourceModelName: nil,
        runtimePhase: .idle,
        isRunning: false,
        pendingPhase: .idle,
        pendingStatusText: nil
    )

    var isPreparingResponse: Bool {
        pendingPhase.isActive
    }

    var shouldRender: Bool {
        threadID != nil && (isRunning || isPreparingResponse)
    }

    var renderModel: ChatMessageRenderModel {
        ChatMessageRenderModel(
            id: responseID ?? threadID ?? UUID(),
            role: .assistant,
            originalContent: text,
            displayContent: text,
            sourceModelName: sourceModelName
        )
    }
}

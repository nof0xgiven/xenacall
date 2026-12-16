import Foundation
import os.log

private let logger = Logger(subsystem: "ai.xena.app", category: "ChatDetailViewModel")

@MainActor
@Observable
public final class ChatDetailViewModel {
    public var messages: [ChatMessage] = []
    public var inputText: String = ""
    public var isGenerating: Bool = false
    public var errorMessage: String?

    public let chat: ChatRecord

    private(set) var isLoadingModels = false
    private(set) var modelLoadFailed = false
    private let localEmbeddings = EmbeddingEngine()
    private let localGenerator = TextGenerationEngine()
    private let database: XenaDatabase
    private let chatMessageRepository: ChatMessageRepository
    private let chatRepository: ChatRepository

    public init(chat: ChatRecord, database: XenaDatabase) {
        self.chat = chat
        self.database = database
        chatMessageRepository = ChatMessageRepository(database: database)
        chatRepository = ChatRepository(database: database)
    }

    private func preparePipeline() async throws -> RAGPipeline {
        isLoadingModels = true
        defer { isLoadingModels = false }
        let providers = ProviderRegistry(transcriptionEngine: TranscriptionEngine(), textGenerationEngine: localGenerator,
                                         embeddingEngine: localEmbeddings, ocrEngine: OCREngine())
        let embeddings: any EmbeddingProviding
        if providers.isCloudProvider(for: .embedding) {
            let cloud = providers.activeEmbeddingProvider()
            guard !(cloud is LocalEmbeddingProvider) else { throw ProviderError.notConfigured }
            embeddings = CloudEmbeddings(provider: cloud)
        } else {
            if !localEmbeddings.isLoaded { try await localEmbeddings.load() }
            embeddings = localEmbeddings
        }
        let generator = providers.activeTextGenProvider()
        if providers.isCloudProvider(for: .textGeneration) {
            guard !(generator is LocalTextGenerationProvider) else { throw ProviderError.notConfigured }
        } else if !localGenerator.isLoaded { try await localGenerator.load() }
        return RAGPipeline(
            embeddingEngine: embeddings,
            vectorSearchService: VectorSearchService(database: database),
            textGenProvider: generator,
            meetingRepository: MeetingRepository(database: database),
            documentRepository: DocumentRepository(database: database)
        )
    }

    public func loadMessages() async {
        do {
            let records = try await chatMessageRepository.listForChat(chatId: chat.id)
            messages = records.map {
                ChatMessage(id: $0.id, role: $0.role, content: $0.content, createdAt: $0.createdAt)
            }
        } catch {
            errorMessage = "Failed to load messages: \(error.localizedDescription)"
        }
    }

    public func sendMessage() async {
        guard !isGenerating, !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isGenerating = true
        defer { isGenerating = false }
        errorMessage = nil
        modelLoadFailed = false
        let ragPipeline: RAGPipeline
        do {
            ragPipeline = try await preparePipeline()
        } catch {
            modelLoadFailed = !(error is ProviderError)
            errorMessage = modelLoadFailed ? "Couldn’t load a local chat model. Check your downloads in Models." : error.localizedDescription
            return
        }

        let userMessage = ChatMessage(
            id: UUID().uuidString,
            role: "user",
            content: inputText,
            createdAt: Date()
        )

        messages.append(userMessage)

        let userRecord = ChatMessageRecord(
            id: userMessage.id,
            role: userMessage.role,
            content: userMessage.content,
            meetingId: meetingIdFromChat,
            chatId: chat.id,
            createdAt: userMessage.createdAt
        )

        do {
            try await chatMessageRepository.create(userRecord)
        } catch {
            errorMessage = "Failed to save message: \(error.localizedDescription)"
        }

        let question = inputText
        inputText = ""

        let assistantId = UUID().uuidString
        var assistantContent = ""

        let assistantMessage = ChatMessage(
            id: assistantId,
            role: "assistant",
            content: "",
            createdAt: Date()
        )
        messages.append(assistantMessage)

        let scope = chat.ragScope
        let responseStream = ragPipeline.query(question: question, scope: scope)

        do {
            for try await token in responseStream {
                assistantContent += token

                if let index = messages.firstIndex(where: { $0.id == assistantId }) {
                    messages[index] = ChatMessage(
                        id: assistantId,
                        role: "assistant",
                        content: assistantContent,
                        createdAt: assistantMessage.createdAt
                    )
                }
            }
        } catch {
            messages.removeAll { $0.id == assistantId }
            errorMessage = error.localizedDescription
            return
        }

        if assistantContent.isEmpty {
            messages.removeAll { $0.id == assistantId }
            errorMessage = "No response received. Check your active models in Settings."
            return
        }

        let assistantRecord = ChatMessageRecord(
            id: assistantId,
            role: "assistant",
            content: assistantContent,
            meetingId: meetingIdFromChat,
            chatId: chat.id,
            createdAt: assistantMessage.createdAt
        )

        do {
            try await chatMessageRepository.create(assistantRecord)
        } catch {
            errorMessage = "Failed to save assistant message: \(error.localizedDescription)"
        }

        do {
            try await chatRepository.markActive(id: chat.id)
        } catch {
            logger.error("Failed to update chat timestamp: \(error.localizedDescription)")
        }
    }

    public func clearMessages() async {
        do {
            try await chatMessageRepository.deleteAllForChat(chatId: chat.id)
            messages.removeAll()
        } catch {
            errorMessage = "Failed to clear messages: \(error.localizedDescription)"
        }
    }

    public func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private var meetingIdFromChat: String? {
        if chat.chatContextType == .meeting {
            return chat.contextId
        }
        return nil
    }
}

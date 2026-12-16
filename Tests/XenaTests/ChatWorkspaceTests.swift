import Foundation
import Testing
@testable import Xena

@MainActor
struct ChatWorkspaceTests {
    @Test("History opens without running inference and clearing one source keeps the others")
    func sourceHistory() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let db = try XenaDatabase(storageManager: StorageManager(baseDirectory: folder))
        let list = ChatListViewModel(chatRepository: ChatRepository(database: db))
        await list.loadChats()
        let meetings = try #require(list.predefinedChats.first { $0.chatContextType == .meetings })
        let documents = try #require(list.predefinedChats.first { $0.chatContextType == .documents })
        let messages = ChatMessageRepository(database: db)
        for (chat, question) in [(meetings, "Who agreed to the review?"), (documents, "What is the cancellation policy?")] {
            try await messages.create(ChatMessageRecord(id: UUID().uuidString, role: "user", content: question,
                                                        meetingId: nil, chatId: chat.id, createdAt: Date()))
        }
        let detail = ChatDetailViewModel(chat: meetings, database: db)
        await detail.loadMessages()
        #expect(detail.errorMessage == nil)
        #expect(detail.messages.map(\.content) == ["Who agreed to the review?"])
        await detail.clearMessages()
        #expect(try await messages.listForChat(chatId: meetings.id).isEmpty)
        let remaining = try await messages.listForChat(chatId: documents.id)
        #expect(remaining.map(\.content) == ["What is the cancellation policy?"])
    }
}

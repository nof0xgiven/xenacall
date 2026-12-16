import Foundation
import os.log

private let logger = Logger(subsystem: "ai.xena.app", category: "NavigationCoordinator")

@MainActor
@Observable
final class NavigationCoordinator {
    var selectedItem: SidebarItem? = .meetings
    var meetingRevision = 0
    var preparation: MeetingPreparation?
    var selectedChatId: String?
    var chatDrafts: [String: String] = [:]
    var sidebarVisible = true

    private var chatRepository: ChatRepository?
    private var database: XenaDatabase?

    init() {}

    func openChat(contextType: ChatContextType, contextId: String?, title: String) async {
        let repo = try? ensureChatRepository()
        guard let repo else { return }

        do {
            if let contextId, let existing = try await repo.findByContextId(contextId) {
                selectedChatId = existing.id
                selectedItem = .chat
                return
            }

            let now = Date()
            let newChat = ChatRecord(
                id: UUID().uuidString,
                title: title,
                contextType: contextType.rawValue,
                contextId: contextId,
                isPredefined: false,
                createdAt: now,
                updatedAt: now
            )
            try await repo.create(newChat)
            selectedChatId = newChat.id
            selectedItem = .chat
        } catch {
            logger.error("openChat failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func navigateToChat(_ chatId: String) {
        selectedChatId = chatId
        selectedItem = .chat
    }

    private func ensureChatRepository() throws -> ChatRepository {
        if let chatRepository {
            return chatRepository
        }

        let storageManager = StorageManager()
        let db = try XenaDatabase(storageManager: storageManager)
        let repo = ChatRepository(database: db)
        self.database = db
        self.chatRepository = repo
        return repo
    }
}

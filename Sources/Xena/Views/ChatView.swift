import SwiftUI

@MainActor
struct ChatView: View {
    var initialChatId: String?
    @State private var database: XenaDatabase?
    @State private var list: ChatListViewModel?
    @State private var selectedChatId: String?
    @State private var showingHistory = false
    @State private var loadError: String?
    @Environment(NavigationCoordinator.self) private var navigation

    var body: some View {
        VStack(spacing: 0) {
            if let database, let list {
                WorkspaceHeader(title: "Chat") {
                    Button("History", systemImage: "clock.arrow.circlepath") {
                        showingHistory = true
                        Task { await list.loadChats() }
                    }
                    .popover(isPresented: $showingHistory, arrowEdge: .bottom) {
                        ChatListView(viewModel: list, selectedChatId: $selectedChatId)
                            .onDisappear { list.searchText = "" }
                    }
                    Menu {
                        ForEach(list.chats.filter(\.isPredefined)) { preset in
                            Button(preset.scopeName) {
                                Task {
                                    let chat = await list.createChat(title: "New chat", contextType: preset.chatContextType ?? .all, contextId: nil)
                                    if let chat { selectedChatId = chat.id }
                                }
                            }
                        }
                    } label: {
                        Label("New chat", systemImage: "plus")
                    }
                    .fixedSize()
                }
                if let chat = list.chats.first(where: { $0.id == selectedChatId }) {
                    ChatDetailView(chat: chat, database: database, presets: list.chats.filter(\.isPredefined),
                                   selectChat: { selectedChatId = $0 }, navigation: navigation)
                        .id(chat.id)
                } else {
                    ContentUnavailableView("Choose a chat", systemImage: "bubble.left.and.bubble.right",
                                           description: Text("Open History or start a new chat."))
                }
            } else if let loadError {
                ContentUnavailableView {
                    Label("Couldn’t open chats", systemImage: "exclamationmark.triangle")
                } description: { Text(loadError) } actions: {
                    Button("Try again") { Task { await initialize() } }
                }
            } else {
                SwiftUI.ProgressView().controlSize(.small)
            }
        }
        .task { if database == nil { await initialize() } }
        .onChange(of: initialChatId) { _, id in
            if let id, selectedChatId != id {
                Task { await list?.loadChats(); selectedChatId = id }
            }
        }
        .onChange(of: selectedChatId) { _, id in
            showingHistory = false
            navigation.selectedChatId = id
        }
        .alert("Chat", isPresented: Binding(get: { list?.errorMessage != nil }, set: { if !$0 { list?.errorMessage = nil } })) {
            Button("OK") { list?.errorMessage = nil }
        } message: { Text(list?.errorMessage ?? "") }
    }

    private func initialize() async {
        loadError = nil
        do {
            let db = try XenaDatabase(storageManager: .shared)
            let vm = ChatListViewModel(chatRepository: ChatRepository(database: db))
            await vm.loadChats()
            if let error = vm.errorMessage { loadError = error; return }
            selectedChatId = vm.chats.first { $0.id == initialChatId }?.id
                ?? vm.predefinedChats.first { $0.chatContextType == .all }?.id
            database = db
            list = vm
        } catch { loadError = error.localizedDescription }
    }
}

extension ChatRecord {
    var scopeName: String {
        switch chatContextType {
        case .meetings: "Meetings"
        case .documents: "Documents"
        case .meeting: "Meeting"
        case .document: "Document"
        default: "All sources"
        }
    }
}

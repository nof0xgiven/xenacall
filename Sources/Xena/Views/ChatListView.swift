import SwiftUI

@MainActor
struct ChatListView: View {
    @Bindable var viewModel: ChatListViewModel
    @Binding var selectedChatId: String?
    @State private var renaming: ChatRecord?
    @State private var renameText = ""
    @State private var deleting: ChatRecord?
    @Environment(NavigationCoordinator.self) private var navigation
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WorkspaceSearch(prompt: "Search chats", text: $viewModel.searchText)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    section("Pinned", chats: viewModel.predefinedChats)
                    section("Conversations", chats: viewModel.userChats)
                    if viewModel.filteredChats.isEmpty {
                        Text("No matching chats").foregroundStyle(.secondary).padding()
                    }
                }
            }
        }
        .padding(16).frame(width: 320, height: 360)
        .alert("Rename chat", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { chat in
            TextField("Chat name", text: $renameText)
            Button("Rename") { Task { await viewModel.renameChat(id: chat.id, title: renameText) } }
                .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this conversation?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { chat in
            Button("Delete chat", role: .destructive) {
                Task {
                    await viewModel.deleteChat(id: chat.id)
                    guard !viewModel.chats.contains(where: { $0.id == chat.id }) else { return }
                    navigation.chatDrafts[chat.id] = nil
                    if selectedChatId == chat.id {
                        selectedChatId = viewModel.chats.first(where: \.isPredefined)?.id
                    }
                }
            }
        }
    }

    @ViewBuilder private func section(_ title: String, chats: [ChatRecord]) -> some View {
        if !chats.isEmpty {
            Text(title).font(.caption.bold()).foregroundStyle(.secondary).padding(.top, 6)
            ForEach(chats) { chat in
                HStack {
                    Button {
                        selectedChatId = chat.id
                        dismiss()
                    } label: {
                        HStack {
                            Image(systemName: chat.chatContextType?.displayIcon ?? "bubble.left").frame(width: 24)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(chat.isPredefined ? chat.scopeName : chat.title).lineLimit(1)
                                if !chat.isPredefined {
                                    Text("\(chat.scopeName) · \(chat.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer()
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if !chat.isPredefined {
                        Menu {
                            Button("Rename") { renameText = chat.title; renaming = chat }
                            Button("Delete", role: .destructive) { deleting = chat }
                        } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .accessibilityLabel("Chat actions")
                    }
                }
                .padding(9)
                .background(chat.id == selectedChatId ? Color.accentColor.opacity(0.12) : .clear, in: .rect(cornerRadius: 9))
            }
        }
    }
}

import SwiftUI

@MainActor
struct ChatDetailView: View {
    let chat: ChatRecord
    let database: XenaDatabase
    var presets: [ChatRecord] = []
    var selectChat: (@MainActor @Sendable (String) -> Void)?
    var navigation: NavigationCoordinator?

    @State private var viewModel: ChatDetailViewModel?
    @State private var showClearConfirmation = false
    @FocusState private var composing: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let viewModel {
                HStack {
                    if chat.isPredefined, let selectChat {
                        Picker("Chat scope", selection: Binding(get: { chat.id }, set: selectChat)) {
                            ForEach(presets) { preset in
                                Text(preset.scopeName).tag(preset.id)
                            }
                        }
                        .labelsHidden().pickerStyle(.segmented).fixedSize()
                        .disabled(viewModel.isGenerating)
                    } else {
                        Label(chat.title, systemImage: chat.chatContextType?.displayIcon ?? "bubble.left")
                            .font(.headline).lineLimit(1)
                        if chat.contextId == nil {
                            Text(chat.scopeName).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if !viewModel.messages.isEmpty {
                        Button("Clear chat", systemImage: "trash") { showClearConfirmation = true }
                            .buttonStyle(.borderless).disabled(viewModel.isGenerating)
                    }
                }
                .padding(.horizontal, Workspace.inset)
                if viewModel.messages.isEmpty {
                    starter(viewModel)
                } else {
                    messages(viewModel)
                }
                if let error = viewModel.errorMessage {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(error).font(.callout).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        if let navigation, viewModel.modelLoadFailed {
                            Button("Models") { navigation.selectedItem = .models }
                        }
                        Button("Dismiss", systemImage: "xmark.circle.fill") { viewModel.errorMessage = nil }
                            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                    .padding(12).cardSurface().padding(.horizontal, Workspace.inset).padding(.bottom, 12)
                }
                composer(viewModel)
                    .onChange(of: viewModel.inputText) { _, draft in
                        navigation?.chatDrafts[chat.id] = draft.isEmpty ? nil : draft
                    }
                    .confirmationDialog("Clear all messages in this chat?", isPresented: $showClearConfirmation, titleVisibility: .visible) {
                        Button("Clear messages", role: .destructive) { Task { await viewModel.clearMessages() } }
                    }
            } else {
                SwiftUI.ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: chat.id) {
            let vm = ChatDetailViewModel(chat: chat, database: database)
            vm.inputText = navigation?.chatDrafts[chat.id] ?? ""
            await vm.loadMessages()
            if !Task.isCancelled { viewModel = vm }
        }
    }

    private var prompts: [(icon: String, tint: Color, question: String)] {
        switch chat.chatContextType {
        case .document, .documents:
            [("text.alignleft", .blue, "Summarize the key points."),
             ("calendar", .purple, "Which deadlines should I know about?"),
             ("questionmark.bubble", .teal, "What questions should I ask about this material?")]
        default:
            [("checkmark.circle", .teal, chat.chatContextType == .meeting ? "What did we agree on in this meeting?" : "What did we agree on in our last meeting?"),
             ("list.bullet", .blue, "List the action items and who owns them."),
             ("questionmark.bubble", .purple, "What questions are still open?")]
        }
    }

    private var hint: String {
        switch chat.chatContextType {
        case .meeting: "Ask about this meeting."
        case .document: "Ask about this document."
        case .meetings: "Search your meeting transcripts."
        case .documents: "Search your indexed documents."
        default: "Search across your meetings and documents."
        }
    }

    private func starter(_ vm: ChatDetailViewModel) -> some View {
        GeometryReader { area in
            ScrollView {
                VStack(spacing: 10) {
                    Image(systemName: "waveform")
                        .font(.system(size: 42, weight: .semibold))
                        .foregroundStyle(LinearGradient(colors: Workspace.spectrum, startPoint: .leading, endPoint: .trailing))
                        .accessibilityHidden(true)
                    Text("Ask Xena").font(.system(size: 26, weight: .bold, design: .rounded))
                    Text(hint).foregroundStyle(.secondary)
                    WorkspaceCard {
                        ForEach(prompts, id: \.question) { prompt in
                            if prompt.question != prompts.first?.question { Divider().padding(.leading, 60) }
                            Button {
                                vm.inputText = prompt.question
                                composing = true
                            } label: {
                                HStack(spacing: 12) {
                                    FeatureIcon(icon: prompt.icon, tint: prompt.tint)
                                    Text(prompt.question).multilineTextAlignment(.leading)
                                    Spacer()
                                    Image(systemName: "arrow.up.left").foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 10).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).disabled(vm.isGenerating)
                        }
                    }.padding(.top, 14)
                }
                .frame(maxWidth: 450).padding(.vertical, 18)
                .frame(maxWidth: .infinity, minHeight: area.size.height)
            }.scrollBounceBehavior(.basedOnSize)
        }.padding(.horizontal, Workspace.inset)
    }

    private func messages(_ vm: ChatDetailViewModel) -> some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                ForEach(vm.messages) { message in
                    if !message.content.isEmpty { ChatMessageBubble(message: message) }
                }
            }
            .frame(maxWidth: 760).padding(Workspace.inset)
        }
        .defaultScrollAnchor(.bottom)
    }

    private func composer(_ vm: ChatDetailViewModel) -> some View {
        @Bindable var vm = vm
        let canSend = !vm.isGenerating && !vm.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(spacing: 12) {
            TextField("Ask a question…", text: $vm.inputText, axis: .vertical)
                .font(.system(size: 15)).textFieldStyle(.plain).lineLimit(1...5)
                .focused($composing).disabled(vm.isGenerating)
                .onSubmit { if canSend { Task { await vm.sendMessage() } } }
            if vm.isGenerating {
                SwiftUI.ProgressView().controlSize(.small)
                Text(vm.isLoadingModels ? "Loading models…" : "Answering…").foregroundStyle(.secondary)
            } else {
                Button { Task { await vm.sendMessage() } } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 28))
                        .foregroundStyle(canSend ? Color.accentColor : Color.secondary.opacity(0.55))
                }
                .buttonStyle(.plain).disabled(!canSend).accessibilityLabel("Send question")
            }
        }
        .padding(.leading, 18).padding(.trailing, 12).padding(.vertical, 13)
        .cardSurface()
        .overlay { if composing { RoundedRectangle(cornerRadius: Workspace.radius).strokeBorder(Color.accentColor.opacity(0.65)) } }
        .shadow(color: .black.opacity(0.045), radius: 8, y: 3)
        .frame(maxWidth: 760).padding(.horizontal, Workspace.inset).padding(.bottom, Workspace.inset)
    }
}

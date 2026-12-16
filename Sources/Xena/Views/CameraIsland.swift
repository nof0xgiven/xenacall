import AppKit
import SwiftUI

@MainActor
@Observable
final class CameraIsland {
    private var panel: NSPanel?
    private(set) var expanded = false
    private var pinned = false
    private var collapseTask: Task<Void, Never>?

    func show(_ meeting: MeetingViewModel) {
        present(IslandView(meeting: meeting, island: self))
    }

    func prompt(_ prompt: MeetingDetection.Prompt, start: @escaping (MeetingPlan) -> Void,
                prepare: @escaping (MeetingContextSelection?) -> Void, expired: @escaping () -> Void) {
        isPrompt = true
        present(MeetingInvitation(prompt: prompt, start: { plan in
            self.hide()
            start(plan)
        }, prepare: { selection in
            self.hide()
            prepare(selection)
        }, dismiss: { self.hide() }, interacted: { self.collapseTask?.cancel() }))
        collapseTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(45)) } catch { return }
            self?.hide()
            expired()
        }
    }

    private var isPrompt = false
    var visible: Bool { panel != nil }

    private func present<Content: View>(_ content: Content) {
        guard panel == nil else { return }
        let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.hidesOnDeactivate = false
        window.worksWhenModal = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        window.hasShadow = true
        let host = IslandHost(rootView: content)
        host.sizingOptions = []
        window.contentView = host
        panel = window
        position()
        window.orderFrontRegardless()
    }

    func hide() {
        collapseTask?.cancel()
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        isPrompt = false
        expanded = false
        pinned = false
    }

    func position(animated: Bool = false) {
        guard let panel, let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 })
                ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let width: CGFloat = isPrompt || expanded ? 442 : 204
        let height: CGFloat = isPrompt ? 198 : (expanded ? 196 : 38)
        let top = min(screen.frame.maxY - screen.safeAreaInsets.top, screen.visibleFrame.maxY) - 6
        let frame = NSRect(x: screen.frame.midX - width / 2, y: top - height, width: width, height: height)
        panel.setFrame(frame, display: true, animate: animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    func toggle() {
        pinned = !expanded
        setExpanded(!expanded)
    }

    func pin() {
        pinned = true
        collapseTask?.cancel()
    }

    func reveal() {
        guard !pinned else { return }
        setExpanded(true)
    }

    func scheduleCollapse() {
        guard !pinned, expanded else { return }
        collapseTask?.cancel()
        collapseTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(14)) } catch { return }
            self?.setExpanded(false)
        }
    }

    private func setExpanded(_ value: Bool) {
        collapseTask?.cancel()
        expanded = value
        position(animated: true)
    }
}

private final class IslandHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct MeetingInvitation: View {
    let prompt: MeetingDetection.Prompt
    let start: (MeetingPlan) -> Void
    let prepare: (MeetingContextSelection?) -> Void
    let dismiss: () -> Void
    let interacted: () -> Void
    @State private var plan: MeetingPlan?
    @State private var selection = MeetingContextSelection()
    @State private var folders: [String] = []
    @State private var failed = false
    @State private var saving = false
    @State private var repository: MeetingPlanRepository?

    private var title: String {
        if let event = prompt.event {
            return event.title + "  ·  " + event.startDate.formatted(date: .omitted, time: .shortened)
        }
        return "Possible call in \(prompt.client ?? "progress")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                FeatureIcon(icon: "waveform", tint: .mint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Want Xena to listen and help?").font(.system(.headline, design: .rounded))
                    Text(title).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Not recording").font(.caption.weight(.medium))
                    Text(MeetingPreferences.systemAudio ? "Mic + system audio" : "Mic only").font(.caption2)
                }.fixedSize().foregroundStyle(.secondary)
            }
            if failed {
                Text("Couldn’t load or save meeting context. Open preparation to retry.")
                    .foregroundStyle(.orange).frame(height: 71)
            } else if plan != nil {
                MeetingContextPicker(selection: $selection, folders: folders, island: true) {
                    var newFolder = MeetingContextSelection()
                    newFolder.scope = .folder
                    newFolder.creating = true
                    prepare(newFolder)
                }
                .onChange(of: selection) { _, _ in interacted() }
            } else {
                SwiftUI.ProgressView("Loading context…").frame(height: 71)
            }
            HStack(spacing: 14) {
                Button {
                    prepare(plan == nil ? nil : selection)
                } label: {
                    Label(failed ? "Open preparation" : (plan?.focus.isEmpty == false ? "Edit focus" : "Add focus"), systemImage: "scope")
                }.buttonStyle(.plain).foregroundStyle(.mint).disabled(plan == nil && !failed)
                Spacer()
                Button("Dismiss", action: dismiss).buttonStyle(.plain)
                Button(action: confirm) {
                    Text("Start recording").fontWeight(.semibold).foregroundStyle(.black)
                        .padding(.horizontal, 14).frame(height: 32).background(.mint, in: .capsule)
                }.buttonStyle(.plain).disabled(plan == nil || !selection.isValid || failed)
            }.controlSize(.large)
        }
        .disabled(saving)
        .islandStyle()
        .task {
            do {
                let repo = MeetingPlanRepository(database: try XenaDatabase(storageManager: .shared))
                let plans = try await repo.plans()
                folders = try await MeetingPlan.folders(plans: plans, documents: repo.folderDocuments())
                let key = prompt.event?.planKey ?? UUID().uuidString
                let draft = plans[key] ?? MeetingPlan(eventId: key)
                selection = MeetingContextSelection(folder: draft.folder)
                plan = draft
                repository = repo
            } catch { failed = true }
        }
    }

    private func confirm() {
        guard var plan, let repository, selection.isValid, !saving else { return }
        saving = true
        interacted()
        plan.folder = selection.folder
        Task {
            do {
                try await repository.saveSelection(plan)
                start(plan)
            } catch {
                failed = true
                saving = false
            }
        }
    }
}

private struct IslandView: View {
    let meeting: MeetingViewModel
    let island: CameraIsland
    private let mint = Color(red: 0.39, green: 0.97, blue: 0.82)
    private let violet = Color(red: 0.72, green: 0.65, blue: 1)
    private var starting: Bool { meeting.status == .starting }
    private var paused: Bool { meeting.status == .paused }
    private var text: String {
        if starting { return "Preparing transcription…" }
        if paused { return "Paused. Resume when you’re ready." }
        if let error = meeting.suggestionError { return error }
        if !meeting.streamingText.isEmpty { return meeting.streamingText }
        if meeting.isGeneratingSuggestion { return "Checking the conversation…" }
        return meeting.suggestions.last?.content ?? "Listening for a moment where I can help."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { island.toggle() } label: {
                HStack(spacing: 9) {
                    Image(systemName: paused ? "pause.fill" : "waveform")
                        .foregroundStyle(paused ? .orange : mint)
                        .symbolEffect(.variableColor.iterative, isActive: meeting.isGeneratingSuggestion)
                    Text("Xena").font(.system(.headline, design: .rounded))
                    if island.expanded {
                        Text(meeting.plan.contextLabel)
                            .foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    Circle().fill(starting || paused ? .orange : .red).frame(width: 6, height: 6)
                    Text(starting ? "Starting…" : meeting.formattedDuration).monospacedDigit().font(.callout.weight(.medium))
                    Image(systemName: island.expanded ? "chevron.up" : "chevron.down")
                        .font(.caption.bold()).foregroundStyle(.secondary)
                }.frame(height: 38).contentShape(Rectangle())
            }
            .help(island.expanded ? "Collapse Xena" : "Keep Xena open")
            if island.expanded {
                Divider()
                IslandAnswer(text: text, onOpen: island.pin)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.vertical, 7)
                if !starting, !paused, meeting.suggestionError == nil, !meeting.isGeneratingSuggestion,
                   let suggestion = meeting.suggestions.last, suggestion.sources?.isEmpty == false {
                    SuggestionSourcesView(suggestion: suggestion, repository: meeting.chatMessageRepository, onOpen: island.pin)
                        .foregroundStyle(mint).padding(.bottom, 10).id(suggestion.id)
                }
                HStack(spacing: 12) {
                    if !meeting.plan.focus.isEmpty {
                        Label("Focus set", systemImage: "scope").font(.caption.weight(.medium)).foregroundStyle(violet)
                    }
                    Spacer()
                    if !starting {
                        MeetingPauseButton(meeting: meeting)
                        Button("Stop", systemImage: "stop.fill") { Task { await meeting.stopMeeting() } }
                            .foregroundStyle(.red)
                    }
                    Button { meeting.refreshSuggestions() } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }.disabled(!meeting.canSuggest)
                    Button { meeting.islandEnabled = false } label: {
                        Label("Hide", systemImage: "eye.slash")
                    }
                }.font(.callout).padding(.bottom, 13)
            }
        }
        .buttonStyle(.plain)
        .islandStyle(alignment: .top)
        .onChange(of: meeting.status) { _, status in
            if status == .active { island.reveal(); island.scheduleCollapse() }
        }
        .onChange(of: meeting.suggestionError) { _, message in
            if message != nil { island.reveal(); island.scheduleCollapse() }
        }
        .onChange(of: meeting.suggestions.last?.id) { _, id in
            if id != nil { island.reveal(); island.scheduleCollapse() }
        }
        .onChange(of: meeting.streamingText.isEmpty) { _, empty in
            if !empty { island.reveal() }
        }
        .onChange(of: meeting.isGeneratingSuggestion) { _, running in
            if !running { island.scheduleCollapse() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            island.position()
        }
    }
}

private struct IslandAnswer: View {
    let text: String
    let onOpen: () -> Void
    @State private var showingFullAnswer = false

    var body: some View {
        ViewThatFits(in: .vertical) {
            answer.font(.system(size: 14, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            answer.fixedSize(horizontal: false, vertical: true)
            Button {
                onOpen()
                showingFullAnswer = true
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    answer.lineLimit(4)
                    Label("Full answer", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }
            .popover(isPresented: $showingFullAnswer, arrowEdge: .bottom) {
                ScrollView {
                    answer.font(.body).textSelection(.enabled)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: 380, height: 220)
                .padding(16)
            }
        }
        .font(.body.weight(.medium))
    }

    private var answer: some View {
        Text(text).lineSpacing(1).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension View {
    func islandStyle(alignment: Alignment = .center) -> some View {
        let mint = Color(red: 0.39, green: 0.97, blue: 0.82)
        let violet = Color(red: 0.72, green: 0.65, blue: 1)
        return self
        .padding(.horizontal, 17)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .background {
            ZStack {
                Color.black
                LinearGradient(colors: [mint.opacity(0.10), .clear, violet.opacity(0.16)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .clipShape(.rect(cornerRadius: 19))
        .overlay {
            RoundedRectangle(cornerRadius: 19).strokeBorder(
                LinearGradient(colors: [mint.opacity(0.55), .white.opacity(0.12), violet.opacity(0.6)],
                               startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .environment(\.colorScheme, .dark)
    }
}

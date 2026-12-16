import SwiftUI

@MainActor
struct MeetingView: View {
    @Bindable var viewModel: MeetingViewModel
    @State private var island = CameraIsland()
    @State private var shouldAutoScroll = true
    var ttsPlaybackService: TTSPlaybackService?
    let close: () -> Void

    private var statusText: String {
        switch viewModel.status {
        case .idle:
            return "Ready"
        case .starting:
            return "Starting..."
        case .active:
            return "Recording"
        case .paused:
            return "Paused"
        case .stopping:
            return "Stopping..."
        case .completed:
            return "Completed"
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            topBar
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    Label("Transcript", systemImage: "text.alignleft").font(.headline).padding(16)
                    Divider()
                    transcriptArea
                }.cardSurface()
                SuggestionPanelView(
                    suggestions: viewModel.suggestions,
                    repository: viewModel.chatMessageRepository,
                    isGenerating: viewModel.isGeneratingSuggestion,
                    onRefresh: { viewModel.refreshSuggestions() },
                    streamingText: viewModel.streamingText,
                    error: viewModel.suggestionError,
                    canRefresh: viewModel.canSuggest,
                    status: viewModel.status,
                    ttsPlaybackService: ttsPlaybackService
                ).cardSurface()
            }
            MeetingControlBar(meeting: viewModel, close: close)
        }
        .padding(20)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: viewModel.islandEnabled && [.starting, .active, .paused].contains(viewModel.status), initial: true) { _, visible in
            if visible { island.show(viewModel) } else { island.hide() }
        }
        .onDisappear { island.hide() }
        .alert("Meeting error", isPresented: .constant(viewModel.errorMessage != nil)) {
            Button("OK") { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            FeatureIcon(icon: "waveform", tint: .indigo)
            VStack(alignment: .leading, spacing: 5) {
                Text(viewModel.title).font(.title2.bold()).lineLimit(1)
                HStack(spacing: 12) {
                    Label(viewModel.plan.contextLabel, systemImage: viewModel.plan.folder.isEmpty ? MeetingScope.all.icon : MeetingScope.folder.icon)
                        .foregroundStyle(.indigo).layoutPriority(1)
                    if !viewModel.plan.focus.isEmpty {
                        Label(viewModel.plan.focus, systemImage: "scope").foregroundStyle(.secondary).help(viewModel.plan.focus)
                    }
                }.font(.callout).lineLimit(1)
            }
            Spacer(minLength: 0)
            if viewModel.status != .completed {
                Toggle("Island", systemImage: "capsule", isOn: $viewModel.islandEnabled)
                    .toggleStyle(.button).help("Show Xena below the camera during the call")
                Picker("Language", selection: Binding(
                    get: { viewModel.selectedLanguage },
                    set: { language in Task { await viewModel.updateLanguage(language) } }
                )) {
                    ForEach(AppLanguage.allCases, id: \.self) { language in
                        Text(language.displayName).tag(language)
                    }
                }.labelsHidden().pickerStyle(.menu).frame(width: 115)
            }
            HStack(spacing: 7) {
                Circle().fill(statusColor).frame(width: 7, height: 7)
                Text(statusText).foregroundStyle(.secondary)
                Text(viewModel.formattedDuration).font(.headline.monospacedDigit())
            }.fixedSize()
        }
    }

    private var statusColor: Color {
        switch viewModel.status {
        case .idle, .completed:
            return .gray
        case .starting, .stopping:
            return .yellow
        case .active:
            return .red
        case .paused:
            return .orange
        }
    }

    private var transcriptArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if viewModel.transcriptSegments.isEmpty {
                        VStack(spacing: 12) {
                            FeatureIcon(icon: "waveform", tint: .indigo)
                            Text(viewModel.status == .active ? "Listening for speech…" : "No transcript yet")
                                .font(.title3)
                                .foregroundStyle(.secondary)

                            if viewModel.status == .starting {
                                Text("Preparing transcription…").foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.top, 60)
                    } else {
                        ForEach(Array(viewModel.transcriptSegments.enumerated()), id: \.element.id) { index, segment in
                            VStack(spacing: 0) {
                                TranscriptRowView(
                                    segment: segment,
                                    meetingStartTime: Date()
                                )
                                .id(segment.id)

                                if index < viewModel.transcriptSegments.count - 1 {
                                    Divider()
                                        .padding(.leading, 12)
                                }
                            }
                        }
                    }
                }
            }
            .background(
                GeometryReader { geometry in
                    Color.clear.preference(
                        key: ScrollOffsetPreferenceKey.self,
                        value: geometry.frame(in: .named("scroll")).minY
                    )
                }
            )
            .coordinateSpace(name: "scroll")
            .onPreferenceChange(ScrollOffsetPreferenceKey.self) { offset in
                handleScrollOffset(offset)
            }
            .onChange(of: viewModel.transcriptSegments.count) { oldValue, newValue in
                if shouldAutoScroll, let lastSegment = viewModel.transcriptSegments.last {
                    withAnimation {
                        proxy.scrollTo(lastSegment.id, anchor: .bottom)
                    }
                }
            }
        }
        .padding(6)
    }

    private func handleScrollOffset(_ offset: CGFloat) {
        if offset < -50 {
            shouldAutoScroll = false
        } else if offset > -10 {
            shouldAutoScroll = true
        }
    }
}

struct ScrollOffsetPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

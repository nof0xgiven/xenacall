import SwiftUI

@MainActor
struct SuggestionPanelView: View {
    let suggestions: [ChatMessageRecord]
    var repository: ChatMessageRepository?
    let isGenerating: Bool
    let onRefresh: () async -> Void
    var streamingText = ""
    var error: String?
    var canRefresh = true
    var status: MeetingStatus?
    var ttsPlaybackService: TTSPlaybackService?

    @State private var collapsedSuggestions: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Suggestions", systemImage: "sparkles")
                    .font(.headline)
                    .foregroundStyle(.primary)

                Spacer()

                if status != .completed {
                    Button("Refresh", systemImage: "arrow.clockwise") { Task { await onRefresh() } }
                        .disabled(isGenerating || !canRefresh)
                }
            }

            if let error {
                Text(error).font(.callout).foregroundStyle(.secondary)
            } else if !streamingText.isEmpty {
                Text(streamingText).textSelection(.enabled)
            } else if isGenerating {
                HStack(spacing: 8) {
                    SwiftUI.ProgressView()
                        .controlSize(.small)

                    Text("Generating suggestion...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if suggestions.isEmpty && !isGenerating && error == nil {
                        VStack(spacing: 8) {
                            Image(systemName: "lightbulb")
                                .font(.title)
                                .foregroundStyle(.secondary)

                            Text(status == .completed ? "No suggestions this call" : "No suggestions yet")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)

                            if status == .active {
                                Text("Listening for relevant moments").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    } else {
                        ForEach(suggestions.reversed(), id: \.id) { suggestion in
                            SuggestionItemView(
                                suggestion: suggestion,
                                repository: repository,
                                isExpanded: !collapsedSuggestions.contains(suggestion.id),
                                onToggle: {
                                    toggleExpanded(suggestion.id)
                                },
                                ttsPlaybackService: ttsPlaybackService
                            )
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding()
        .frame(width: 300)
        .background(status == nil ? Color(nsColor: .controlBackgroundColor) : .clear)
    }

    private func toggleExpanded(_ id: String) {
        if collapsedSuggestions.contains(id) {
            collapsedSuggestions.remove(id)
        } else {
            collapsedSuggestions.insert(id)
        }
    }
}

@MainActor
struct SuggestionItemView: View {
    let suggestion: ChatMessageRecord
    let repository: ChatMessageRepository?
    let isExpanded: Bool
    let onToggle: () -> Void
    var ttsPlaybackService: TTSPlaybackService?

    private var timeAgo: String {
        let interval = Date().timeIntervalSince(suggestion.createdAt)
        if interval < 60 {
            return "Just now"
        } else if interval < 3600 {
            let minutes = Int(interval / 60)
            return "\(minutes)m ago"
        } else {
            let hours = Int(interval / 3600)
            return "\(hours)h ago"
        }
    }

    private var isPlayingThis: Bool {
        guard let service = ttsPlaybackService else { return false }
        return service.isPlaying && service.currentText == suggestion.content
    }

    private var isLoadingThis: Bool {
        guard let service = ttsPlaybackService else { return false }
        return service.isLoading && service.currentText == suggestion.content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "lightbulb.fill")
                    .font(.caption)
                    .foregroundStyle(.yellow)

                Text(timeAgo)
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Spacer()

                if let service = ttsPlaybackService {
                    ttsButton(service: service)
                }

                Button(action: onToggle) {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                }
                .buttonStyle(.plain)
            }

            if isExpanded {
                Text(suggestion.content)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .lineLimit(nil)
                if let repository {
                    SuggestionSourcesView(suggestion: suggestion, repository: repository).foregroundStyle(.tint)
                }
            } else {
                Text(suggestion.content)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .lineLimit(2)
            }
        }
        .padding(12)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func ttsButton(service: TTSPlaybackService) -> some View {
        if isLoadingThis {
            SwiftUI.ProgressView()
                .controlSize(.small)
                .frame(width: 16, height: 16)
        } else if isPlayingThis {
            Button(action: {
                service.stop()
            }) {
                Image(systemName: "stop.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
            .help("Stop reading")
        } else {
            Button(action: {
                service.play(text: suggestion.content)
            }) {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .disabled(service.isPlaying || service.isLoading)
            .help("Read aloud")
        }
    }
}

#Preview {
    SuggestionPanelView(
        suggestions: [
            ChatMessageRecord(
                id: "1",
                role: "assistant",
                content: "Consider asking about the project timeline to ensure alignment with the team's expectations.",
                meetingId: "meeting1",
                createdAt: Date().addingTimeInterval(-300)
            ),
            ChatMessageRecord(
                id: "2",
                role: "assistant",
                content: "Based on the discussion, it might be helpful to clarify the budget constraints before moving forward.",
                meetingId: "meeting1",
                createdAt: Date().addingTimeInterval(-60)
            )
        ],
        isGenerating: false,
        onRefresh: {}
    )
    .frame(height: 500)
}

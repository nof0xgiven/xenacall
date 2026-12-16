import SwiftUI

@MainActor
struct ModelManagerView: View {
    @State private var viewModel = ModelManagerViewModel()

    var body: some View {
        VStack(spacing: 0) {
            WorkspaceHeader(title: "Models") {
                Label("\(viewModel.totalDiskUsageGB.formatted(.number.precision(.fractionLength(1)))) GB on disk",
                      systemImage: "externaldrive").foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                WorkspaceSearch(prompt: "Search models", text: $viewModel.searchQuery)
                    .onChange(of: viewModel.searchQuery) { _, value in viewModel.updateSearchQuery(value) }
                Picker("Model type", selection: $viewModel.selectedTypeFilter) {
                    Text("All types").tag(nil as ModelType?)
                    ForEach([ModelType.stt, .textGen, .embedding, .ocr, .tts], id: \.self) { type in
                        Text(type.displayName).tag(type as ModelType?)
                    }
                }
                .labelsHidden().frame(width: 174).controlSize(.large)
                .onChange(of: viewModel.selectedTypeFilter) { _, value in viewModel.updateTypeFilter(value) }
            }
            .padding(.horizontal, Workspace.inset).padding(.bottom, 16)

            if let errorMessage = viewModel.errorMessage {
                ErrorBanner(message: errorMessage)
                    .padding()
            }

            if viewModel.models.isEmpty {
                ContentUnavailableView.search(text: viewModel.searchQuery)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(viewModel.models) { model in
                            if model.id != viewModel.models.first?.id { Divider().padding(.leading, 62) }
                            ModelRow(
                                model: model,
                                isDownloaded: viewModel.isDownloaded(model),
                                isDownloading: viewModel.isDownloading(model),
                                isSelected: viewModel.isSelectedModel(model),
                                progress: viewModel.downloadProgress[model.id],
                                onDownload: { viewModel.downloadModel(model) },
                                onCancel: { viewModel.cancelDownload(model) },
                                onDelete: { viewModel.deleteModel(model) },
                                onSelect: { viewModel.useLocalModel(model) }
                            )
                        }
                    }
                    .cardSurface().padding(.horizontal, Workspace.inset).padding(.bottom, Workspace.inset)
                }.id(viewModel.selectedTypeFilter)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

struct ErrorBanner: View {
    let message: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(.primary)

            Spacer()
        }
        .padding()
        .background(Color.red.opacity(0.1))
        .cornerRadius(8)
    }
}

struct ModelRow: View {
    let model: ModelDefinition
    let isDownloaded: Bool
    let isDownloading: Bool
    let isSelected: Bool
    let progress: DownloadProgress?
    let onDownload: () -> Void
    let onCancel: () -> Void
    let onDelete: () -> Void
    let onSelect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                FeatureIcon(icon: modelIcon, tint: modelIconColor)
                VStack(alignment: .leading, spacing: 5) {
                    Text(model.name).font(.headline).lineLimit(2).help(model.name)
                    HStack(spacing: 6) {
                        Text(model.type.displayName)
                        if let size = model.approximateSizeGB {
                            Text("·  \(size.formatted(.number.precision(.fractionLength(1)))) GB")
                        }
                        if isSelected && isDownloaded {
                            Label("Active", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        } else if isDownloaded {
                            Text("·  Installed")
                        }
                    }.font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)

                HStack(spacing: 8) {
                    if isDownloaded && !isSelected {
                        Button(action: onSelect) {
                            Text("Use")
                                .frame(width: 50)
                        }
                        .buttonStyle(.bordered)
                    }

                    ActionButton(
                        isDownloaded: isDownloaded,
                        isDownloading: isDownloading,
                        onDownload: onDownload,
                        onCancel: onCancel,
                        onDelete: onDelete
                    )
                }
            }

            if isDownloading, let progress = progress {
                ProgressView(
                    model: model,
                    progress: progress
                )
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
    }

    private var modelIcon: String {
        switch model.type {
        case .stt:
            return "mic.fill"
        case .textGen:
            return "text.bubble"
        case .ocr:
            return "doc.viewfinder"
        case .embedding:
            return "circle.grid.3x3"
        case .tts:
            return "speaker.wave.2.fill"
        }
    }

    private var modelIconColor: Color {
        switch model.type {
        case .stt:
            return .blue
        case .textGen:
            return .green
        case .ocr:
            return .orange
        case .embedding:
            return .purple
        case .tts:
            return .pink
        }
    }
}

struct ActionButton: View {
    let isDownloaded: Bool
    let isDownloading: Bool
    let onDownload: () -> Void
    let onCancel: () -> Void
    let onDelete: () -> Void

    var body: some View {
        if isDownloading {
            Button(action: onCancel) {
                Text("Cancel")
                    .frame(width: 80)
            }
            .buttonStyle(.bordered)
        } else if isDownloaded {
            Button(action: onDelete) {
                Text("Delete")
                    .frame(width: 80)
            }
            .buttonStyle(.bordered)
            .foregroundStyle(.red)
        } else {
            Button(action: onDownload) {
                Text("Download")
                    .frame(width: 80)
            }
            .buttonStyle(.bordered)
        }
    }
}

struct ProgressView: View {
    let model: ModelDefinition
    let progress: DownloadProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SwiftUI.ProgressView(value: progress.fractionCompleted) {
                HStack {
                    Text(String(format: "%.0f%%", progress.fractionCompleted * 100))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Spacer()

                    if progress.totalBytes > 0 {
                        Text("\(formattedBytes(progress.bytesDownloaded)) / \(formattedBytes(progress.totalBytes))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .progressViewStyle(.linear)
        }
    }

    private func formattedBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

extension ModelType {
    var displayName: String {
        switch self {
        case .stt:
            return "Transcription"
        case .textGen:
            return "Text generation"
        case .ocr:
            return "OCR & Vision"
        case .embedding:
            return "Context search"
        case .tts:
            return "Text to speech"
        }
    }
}

#Preview {
    ModelManagerView()
}

import Foundation
import Observation

@MainActor
@Observable
final class ModelManagerViewModel {
    private let registry: ModelRegistryProtocol
    private let downloadManager: ModelDownloadManager
    private let storageManager: StorageManager

    var models: [ModelDefinition] = []
    var downloadProgress: [String: DownloadProgress] = [:]
    var totalDiskUsageGB: Double = 0.0
    var errorMessage: String?
    var searchQuery: String = ""
    var selectedTypeFilter: ModelType?

    // Per-task model selection (UserDefaults keys shared with SettingsViewModel)
    var selectedSTTModelId: String = ""
    var selectedTextGenModelId: String = ""
    var selectedOCRModelId: String = ""
    var selectedEmbeddingModelId: String = ""
    var selectedTTSModelId: String = ""

    private var remoteTasks: Set<ProviderCapability> = []
    private var downloadTasks: [String: Task<Void, Never>] = [:]
    private var allModels: [ModelDefinition] = []

    init(
        registry: ModelRegistryProtocol = ModelRegistry.shared,
        downloadManager: ModelDownloadManager = ModelDownloadManager(),
        storageManager: StorageManager = .shared
    ) {
        self.registry = registry
        self.downloadManager = downloadManager
        self.storageManager = storageManager

        loadModels()
        calculateDiskUsage()
        loadModelSelections()
    }

    func loadModels() {
        allModels = registry.availableModels()
        applyFilters()
    }

    func applyFilters() {
        var filtered = allModels

        // Apply search query
        if !searchQuery.isEmpty {
            if let dynamicRegistry = registry as? DynamicModelRegistry {
                filtered = dynamicRegistry.search(query: searchQuery)
            } else {
                let lowercaseQuery = searchQuery.lowercased()
                filtered = filtered.filter { model in
                    model.name.lowercased().contains(lowercaseQuery) ||
                    model.huggingFaceID.lowercased().contains(lowercaseQuery)
                }
            }
        }

        // Apply type filter
        if let typeFilter = selectedTypeFilter {
            filtered = filtered.filter { $0.type == typeFilter }
        }

        models = filtered
    }

    func updateSearchQuery(_ query: String) {
        searchQuery = query
        applyFilters()
    }

    func updateTypeFilter(_ type: ModelType?) {
        selectedTypeFilter = type
        applyFilters()
    }

    func isDownloaded(_ model: ModelDefinition) -> Bool {
        return registry.isDownloaded(model)
    }

    func isDownloading(_ model: ModelDefinition) -> Bool {
        return downloadProgress[model.id]?.status.isTerminal == false
    }

    func downloadModel(_ model: ModelDefinition) {
        guard downloadTasks[model.id] == nil else { return }
        errorMessage = nil
        downloadProgress[model.id] = DownloadProgress(
            model: model, bytesDownloaded: 0, totalBytes: 0, status: .downloading
        )

        let task = Task {
            guard !Task.isCancelled else { return }
            let progressStream = downloadManager.download(model)

            for await progress in progressStream {
                guard !Task.isCancelled else { return }
                self.downloadProgress[model.id] = progress

                if case .completed = progress.status {
                    self.calculateDiskUsage()
                } else if case .failed(let error) = progress.status {
                    self.errorMessage = error.localizedDescription
                }
            }

            guard !Task.isCancelled else { return }
            downloadTasks.removeValue(forKey: model.id)
        }

        downloadTasks[model.id] = task
    }

    func cancelDownload(_ model: ModelDefinition) {
        downloadManager.cancel(model)
        downloadTasks[model.id]?.cancel()
        downloadTasks.removeValue(forKey: model.id)
        downloadProgress.removeValue(forKey: model.id)
    }

    func deleteModel(_ model: ModelDefinition) {
        let path = registry.downloadPath(for: model)
        let fileManager = FileManager.default

        do {
            try fileManager.removeItem(at: path)
            calculateDiskUsage()
            errorMessage = nil
        } catch {
            errorMessage = "Failed to delete model: \(error.localizedDescription)"
        }
    }

    func calculateDiskUsage() {
        let fileManager = FileManager.default
        var totalSize: Int64 = 0

        for model in allModels {
            let path = registry.downloadPath(for: model)

            if let enumerator = fileManager.enumerator(at: path, includingPropertiesForKeys: [.fileSizeKey]) {
                for case let fileURL as URL in enumerator {
                    if let resourceValues = try? fileURL.resourceValues(forKeys: [.fileSizeKey]),
                       let fileSize = resourceValues.fileSize {
                        totalSize += Int64(fileSize)
                    }
                }
            }
        }

        totalDiskUsageGB = Double(totalSize) / 1_000_000_000
    }

    var hasDownloadedModels: Bool {
        allModels.contains { registry.isDownloaded($0) }
    }

    // MARK: - Per-Task Model Selection

    private func loadModelSelections() {
        remoteTasks = Set(ProviderCapability.allCases.filter { (UserDefaults.standard.string(forKey: $0.defaultsKeys.providerKey) ?? "local") != "local" })
        selectedSTTModelId = ModelType.stt.selectedID(in: registry)
        selectedTextGenModelId = ModelType.textGen.selectedID(in: registry)
        selectedOCRModelId = ModelType.ocr.selectedID(in: registry)
        selectedEmbeddingModelId = ModelType.embedding.selectedID(in: registry)
        selectedTTSModelId = ModelType.tts.selectedID(in: registry)
    }

    func isSelectedModel(_ model: ModelDefinition) -> Bool {
        guard !remoteTasks.contains(model.type.capability) else { return false }
        switch model.type {
        case .stt: return model.id == selectedSTTModelId
        case .textGen: return model.id == selectedTextGenModelId
        case .ocr: return model.id == selectedOCRModelId
        case .embedding: return model.id == selectedEmbeddingModelId
        case .tts: return model.id == selectedTTSModelId
        }
    }

    func useLocalModel(_ model: ModelDefinition) {
        let keys = model.type.capability.defaultsKeys
        UserDefaults.standard.set("local", forKey: keys.providerKey)
        UserDefaults.standard.removeObject(forKey: keys.modelKey)
        remoteTasks.remove(model.type.capability)
        selectModel(model)
    }

    func selectModel(_ model: ModelDefinition) {
        let defaults = UserDefaults.standard
        switch model.type {
        case .stt:
            selectedSTTModelId = model.id
            defaults.set(model.id, forKey: ModelType.stt.selectionKey)
        case .textGen:
            selectedTextGenModelId = model.id
            defaults.set(model.id, forKey: ModelType.textGen.selectionKey)
        case .ocr:
            selectedOCRModelId = model.id
            defaults.set(model.id, forKey: ModelType.ocr.selectionKey)
        case .embedding:
            selectedEmbeddingModelId = model.id
            defaults.set(model.id, forKey: ModelType.embedding.selectionKey)
        case .tts:
            selectedTTSModelId = model.id
            defaults.set(model.id, forKey: ModelType.tts.selectionKey)
        }
    }
}

private extension ModelType {
    var capability: ProviderCapability {
        switch self {
        case .stt: .speechToText
        case .textGen: .textGeneration
        case .ocr: .vision
        case .embedding: .embedding
        case .tts: .textToSpeech
        }
    }
}

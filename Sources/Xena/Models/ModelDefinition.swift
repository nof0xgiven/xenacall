import Foundation

public enum ModelType: String, Codable, Sendable {
    case stt
    case textGen
    case ocr
    case embedding
    case tts
}

public enum ModelSource: String, Codable, Sendable {
    case curated
    case llmRegistry
    case vlmRegistry
    case embeddersRegistry
    case audioRegistry
}

public struct ModelDefinition: Sendable, Identifiable {
    public let id: String
    public let name: String
    public let type: ModelType
    public let huggingFaceID: String
    public let approximateSizeGB: Double?
    public let memoryUsageGB: Double?
    public let source: ModelSource

    public init(
        id: String,
        name: String,
        type: ModelType,
        huggingFaceID: String,
        approximateSizeGB: Double?,
        memoryUsageGB: Double?,
        source: ModelSource = .curated
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.huggingFaceID = huggingFaceID
        self.approximateSizeGB = approximateSizeGB
        self.memoryUsageGB = memoryUsageGB
        self.source = source
    }
}

extension ModelType {
    var selectionKey: String {
        switch self {
        case .stt: "selectedSTTModelId"
        case .textGen: "selectedTextGenModelId"
        case .ocr: "selectedOCRModelId"
        case .embedding: "selectedEmbeddingModelId"
        case .tts: "selectedTTSModelId"
        }
    }

    func selectedID(in registry: any ModelRegistryProtocol = ModelRegistry.shared) -> String {
        let models = registry.availableModels().filter { $0.type == self }
        if let saved = UserDefaults.standard.string(forKey: selectionKey), models.contains(where: { $0.id == saved }) {
            return saved
        }
        // Older versions never persisted the implicit choice. Keep installed defaults and their index.
        let legacyID = switch self {
        case .stt: "whisperkit-large-v3-turbo"
        case .textGen: "qwen2.5-7b-instruct-4bit"
        case .ocr: "qwen2.5-vl-7b-instruct-4bit"
        case .embedding: "multilingual-e5-small"
        case .tts: "soprano-80m-bf16"
        }
        if let legacy = models.first(where: { $0.id == legacyID }), registry.isDownloaded(legacy) {
            return legacyID
        }
        return models.first?.id ?? legacyID
    }
}

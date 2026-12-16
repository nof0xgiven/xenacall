import Foundation
import MLXLLM
import MLXVLM
import MLXEmbedders
import MLXLMCommon
import os

private let logger = Logger(subsystem: "ai.xena.app", category: "DynamicModelRegistry")

public final class DynamicModelRegistry: ModelRegistryProtocol, Sendable {
    public static let shared: any ModelRegistryProtocol = DynamicModelRegistry()

    private let storageManager: StorageManager
    private let allModels: [ModelDefinition]

    public init(storageManager: StorageManager = .shared) {
        self.storageManager = storageManager

        var models: [ModelDefinition] = []

        // 1. Add curated models first (hardcoded with known sizes)
        models.append(contentsOf: [
            .mlx("Qwen3.5-4B-4bit", "Qwen3.5 4B", .textGen, size: 3.1, memory: 5),
            .mlx("Qwen4-35B-A3B-4bit-text", "Qwen4 35B A3B", .textGen, size: 31.3, memory: 40),
            .mlx("Qwen3.8-27B-4bit", "Qwen3.8 27B", .textGen, size: 16.1, memory: 22),
            .mlx("Qwen3.5-9B-4bit", "Qwen3.5 9B", .textGen, size: 6, memory: 9),
            .mlx("Qwen3.5-2B-4bit", "Qwen3.5 2B", .textGen, size: 1.8, memory: 3),
            .mlx("Qwen3-VL-4B-Instruct-4bit", "Qwen3 VL 4B", .ocr, size: 3.1, memory: 5),
            .mlx("Qwen3-VL-8B-Instruct-4bit", "Qwen3 VL 8B", .ocr, size: 5.8, memory: 8),
            .mlx("Qwen3-Embedding-0.6B-4bit-DWQ", "Qwen3 Embedding 0.6B", .embedding, size: 0.4, memory: 1),
            .mlx("LFM2.5-Embedding-350M-4bit", "LFM2.5 Embedding 350M", .embedding, size: 0.2, memory: 0.6),
            .mlx("parakeet-tdt-0.6b-v3", "Parakeet TDT v3 · MLX", .stt, size: 2.5, memory: 3.5),
            .mlx("parakeet-tdt-0.6b-v2", "Parakeet TDT v2 · MLX", .stt, size: 2.5, memory: 3.5),
            ModelDefinition(
                id: "whisperkit-large-v3-turbo",
                name: "WhisperKit large-v3-turbo",
                type: .stt,
                huggingFaceID: "argmaxinc/whisperkit-coreml-large-v3-turbo",
                approximateSizeGB: 1.6,
                memoryUsageGB: 2.0,
                source: .curated
            ),
            ModelDefinition(
                id: "qwen2.5-7b-instruct-4bit",
                name: "Qwen2.5 7B Instruct 4-bit",
                type: .textGen,
                huggingFaceID: "mlx-community/Qwen2.5-7B-Instruct-4bit",
                approximateSizeGB: 4.3,
                memoryUsageGB: 5.5,
                source: .curated
            ),
            ModelDefinition(
                id: "qwen3-8b-instruct-4bit",
                name: "Qwen3 8B Instruct 4-bit",
                type: .textGen,
                huggingFaceID: "mlx-community/Qwen3-8B-4bit",
                approximateSizeGB: 4.6,
                memoryUsageGB: 6.0,
                source: .curated
            ),
            ModelDefinition(
                id: "qwen2.5-vl-7b-instruct-4bit",
                name: "Qwen2.5-VL 7B Instruct 4-bit",
                type: .ocr,
                huggingFaceID: "mlx-community/Qwen2.5-VL-7B-Instruct-4bit",
                approximateSizeGB: 5.6,
                memoryUsageGB: 7.0,
                source: .curated
            ),
            ModelDefinition(
                id: "multilingual-e5-small",
                name: "Multilingual E5 Small (Embeddings)",
                type: .embedding,
                huggingFaceID: "intfloat/multilingual-e5-small",
                approximateSizeGB: 0.9,
                memoryUsageGB: 1.0,
                source: .curated
            ),
            // TTS models
            ModelDefinition(
                id: "soprano-80m-bf16",
                name: "Soprano 80M",
                type: .tts,
                huggingFaceID: "mlx-community/Soprano-80M-bf16",
                approximateSizeGB: 0.2,
                memoryUsageGB: 0.3,
                source: .curated
            ),
            ModelDefinition(
                id: "marvis-tts-250m-8bit",
                name: "Marvis TTS 250M",
                type: .tts,
                huggingFaceID: "Marvis-AI/marvis-tts-250m-v0.2-MLX-8bit",
                approximateSizeGB: 0.7,
                memoryUsageGB: 0.9,
                source: .curated
            ),
            ModelDefinition(
                id: "orpheus-3b-bf16",
                name: "Orpheus 3B",
                type: .tts,
                huggingFaceID: "mlx-community/orpheus-3b-0.1-ft-bf16",
                approximateSizeGB: 6.6,
                memoryUsageGB: 7.5,
                source: .curated
            ),
            ModelDefinition(
                id: "vyvotts-en-beta-4bit",
                name: "VyvoTTS EN",
                type: .tts,
                huggingFaceID: "mlx-community/VyvoTTS-EN-Beta-4bit",
                approximateSizeGB: 1.0,
                memoryUsageGB: 1.5,
                source: .curated
            ),
            ModelDefinition(
                id: "pocket-tts",
                name: "PocketTTS",
                type: .tts,
                huggingFaceID: "mlx-community/pocket-tts",
                approximateSizeGB: 0.2,
                memoryUsageGB: 0.3,
                source: .curated
            ),
            .mlx("Qwen3-ASR-1.7B-4bit", "Qwen3 ASR 1.7B · 4-bit", .stt, size: 1.6, memory: 3),
            .mlx("GLM-ASR-Nano-2512-4bit", "GLM ASR Nano · 4-bit", .stt, size: 1.3, memory: 3),
            .mlx("whisper-large-v3-turbo", "Whisper v3 Turbo · MLX", .stt, size: 1.6, memory: 2),
            ModelDefinition(
                id: "voxtral-mini",
                name: "Voxtral Mini",
                type: .stt,
                huggingFaceID: "mlx-community/Voxtral-Mini-3B-2507-bf16",
                approximateSizeGB: 9.4,
                memoryUsageGB: 10.5,
                source: .audioRegistry
            ),
            ModelDefinition(
                id: "voxtral-mini-4b-realtime",
                name: "Voxtral Mini 4B Realtime",
                type: .stt,
                huggingFaceID: "mlx-community/Voxtral-Mini-4B-Realtime-6bit",
                approximateSizeGB: 3.6,
                memoryUsageGB: 6.0,
                source: .audioRegistry
            )
        ])

        func appendModels(from registry: AbstractModelRegistry, type: ModelType, source: ModelSource) {
            for config in registry.models.sorted(by: { $0.name < $1.name }) {
                let id = Self.sanitizeModelId(config.name)
                guard !models.contains(where: { $0.id == id || $0.huggingFaceID == config.name }) else { continue }
                models.append(ModelDefinition(id: id, name: Self.displayName(from: config.name), type: type,
                                              huggingFaceID: config.name, approximateSizeGB: nil,
                                              memoryUsageGB: nil, source: source))
            }
        }
        appendModels(from: LLMRegistry.shared, type: .textGen, source: .llmRegistry)
        appendModels(from: VLMRegistry.shared, type: .ocr, source: .vlmRegistry)
        appendModels(from: EmbedderRegistry.shared, type: .embedding, source: .embeddersRegistry)

        self.allModels = models
        logger.info("DynamicModelRegistry initialized with \(models.count) models")
    }

    // MARK: - ModelRegistryProtocol

    public func availableModels() -> [ModelDefinition] {
        return allModels
    }

    public func isDownloaded(_ model: ModelDefinition) -> Bool {
        let primaryPath = downloadPath(for: model)
        logger.info("isDownloaded(\(model.id, privacy: .public)): checking primary=\(primaryPath.path, privacy: .public)")

        if isModelAt(primaryPath) {
            logger.info("isDownloaded(\(model.id, privacy: .public)): found at primary path")
            return true
        }
        if let altPath = alternativeDownloadPath(for: model) {
            logger.info("isDownloaded(\(model.id, privacy: .public)): checking alt=\(altPath.path, privacy: .public)")
            if isModelAt(altPath) {
                logger.info("isDownloaded(\(model.id, privacy: .public)): found at alternative path")
                return true
            }
        }
        logger.warning("isDownloaded(\(model.id, privacy: .public)): NOT FOUND at any path")
        return false
    }

    public func downloadPath(for model: ModelDefinition) -> URL {
        // If model exists in alternative path but not primary, return alternative
        let primaryPath = storageManager.modelsDirectory.appendingPathComponent(model.id)
        if let altPath = alternativeDownloadPath(for: model),
           !isModelAt(primaryPath) && isModelAt(altPath) {
            return altPath
        }
        return primaryPath
    }

    // MARK: - Search/Filter

    public func search(query: String) -> [ModelDefinition] {
        let lowercaseQuery = query.lowercased()
        return allModels.filter { model in
            model.name.lowercased().contains(lowercaseQuery) ||
            model.huggingFaceID.lowercased().contains(lowercaseQuery)
        }
    }

    public func filterByType(_ type: ModelType) -> [ModelDefinition] {
        return allModels.filter { $0.type == type }
    }

    // MARK: - Private Helpers

    private func isModelAt(_ path: URL) -> Bool {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: path.path) else {
            logger.info("isModelAt: directory does not exist: \(path.path, privacy: .public)")
            return false
        }
        do {
            let contents = try fileManager.contentsOfDirectory(
                at: path,
                includingPropertiesForKeys: nil,
                options: .skipsHiddenFiles
            )
            let fileNames = contents.map { $0.lastPathComponent }
            logger.info("isModelAt: \(path.lastPathComponent, privacy: .public) top-level (\(contents.count, privacy: .public) items): \(fileNames.joined(separator: ", "), privacy: .public)")

            // Check top-level first
            let hasWeights = contents.contains { url in
                url.pathExtension == "safetensors" || url.pathExtension == "mlmodelc"
            }
            if hasWeights {
                logger.info("isModelAt: found weights at top level")
                return true
            }

            // Check one level of subdirectories (HuggingFace snapshot structure)
            for url in contents {
                var isDir: ObjCBool = false
                if fileManager.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                    if let subContents = try? fileManager.contentsOfDirectory(
                        at: url,
                        includingPropertiesForKeys: nil,
                        options: .skipsHiddenFiles
                    ) {
                        let subHasWeights = subContents.contains { subUrl in
                            subUrl.pathExtension == "safetensors" || subUrl.pathExtension == "mlmodelc"
                        }
                        if subHasWeights {
                            logger.info("isModelAt: found weights in subdirectory \(url.lastPathComponent, privacy: .public)")
                            return true
                        }
                    }
                }
            }

            logger.info("isModelAt: no weights found at \(path.lastPathComponent, privacy: .public)")
            return false
        } catch {
            logger.error("isModelAt: failed to list directory \(path.path, privacy: .public): \(error, privacy: .public)")
            return false
        }
    }

    private func alternativeDownloadPath(for model: ModelDefinition) -> URL? {
        return storageManager.alternativeModelsDirectory?.appendingPathComponent(model.id)
    }

    private static func sanitizeModelId(_ name: String) -> String {
        // Convert HuggingFace ID to filesystem-safe ID
        // e.g., "mlx-community/Qwen3-8B-4bit" -> "mlx-community-qwen3-8b-4bit"
        return name
            .replacingOccurrences(of: "/", with: "-")
            .lowercased()
    }

    private static func displayName(from huggingFaceID: String) -> String {
        // Extract display name from HuggingFace ID
        // e.g., "mlx-community/Qwen3-8B-4bit" -> "Qwen3 8B 4-bit"
        let components = huggingFaceID.split(separator: "/")
        guard let modelName = components.last else {
            return huggingFaceID
        }
        // Replace hyphens with spaces for better readability
        return String(modelName).replacingOccurrences(of: "-", with: " ")
    }
}

private extension ModelDefinition {
    static func mlx(_ repository: String, _ name: String, _ type: ModelType,
                    size: Double, memory: Double) -> Self {
        let isSpeech = type == .stt
        let path = "mlx-community/" + repository
        let id = isSpeech ? repository.lowercased() : path.replacingOccurrences(of: "/", with: "-").lowercased()
        return Self(id: id, name: isSpeech ? name : name + " · 4-bit", type: type,
                    huggingFaceID: path, approximateSizeGB: size, memoryUsageGB: memory,
                    source: isSpeech ? .audioRegistry : .curated)
    }
}

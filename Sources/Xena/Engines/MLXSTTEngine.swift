import Foundation
import MLXAudioSTT
import MLX
import os.log

private let mlxSTTLogger = Logger(subsystem: "ai.xena.app", category: "MLXSTTEngine")

public enum MLXSTTError: Error, Sendable {
    case modelNotLoaded
    case noAudioRegistryModel
    case transcriptionFailed(String)
    case unsupportedModelType(String)
}

public enum MLXSTTModelType: String, Sendable {
    case glmasr
    case lasrCTC = "lasr_ctc"
    case whisper
    case parakeet
    case qwen3ASR = "qwen3_asr"
    case wav2vec
    case voxtral
    case voxtralRealtime = "voxtral_realtime"

    static func from(modelId: String) -> MLXSTTModelType? {
        let lowercased = modelId.lowercased()
        if lowercased.contains("glmasr") || lowercased.contains("glm-asr") {
            return .glmasr
        } else if lowercased.contains("parakeet") {
            return .parakeet
        } else if lowercased.contains("qwen3-asr") {
            return .qwen3ASR
        } else if lowercased.contains("wav2vec") {
            return .wav2vec
        } else if lowercased.contains("voxtral") && lowercased.contains("realtime") {
            return .voxtralRealtime
        } else if lowercased.contains("voxtral") {
            return .voxtral
        } else if lowercased.contains("whisper") {
            return .whisper
        } else if lowercased.contains("lasr") {
            return .lasrCTC
        }
        return nil
    }
}

public final class MLXSTTEngine: @unchecked Sendable {
    private var model: (any STTGenerationModel)?
    private(set) public var isLoaded: Bool = false
    private let modelRegistry: any ModelRegistryProtocol

    public init(
        modelRegistry: any ModelRegistryProtocol = ModelRegistry.shared
    ) {
        self.modelRegistry = modelRegistry
    }

    public func load() async throws {
        let selectedId = ModelType.stt.selectedID(in: modelRegistry)
        let sttModels = modelRegistry.availableModels().filter { $0.type == .stt && $0.source == .audioRegistry }

        guard let sttModel = sttModels.first(where: { $0.id == selectedId && modelRegistry.isDownloaded($0) }) else {
            throw MLXSTTError.noAudioRegistryModel
        }

        mlxSTTLogger.info("MLXSTTEngine loading model: \(sttModel.huggingFaceID, privacy: .public)")

        guard let modelType = MLXSTTModelType.from(modelId: sttModel.id) else {
            throw MLXSTTError.unsupportedModelType(sttModel.id)
        }

        let directory = modelRegistry.downloadPath(for: sttModel)
        model = try await STT.loadModel(modelRepo: directory.path, modelType: modelType.rawValue)
        isLoaded = true
        mlxSTTLogger.info("MLXSTTEngine loaded successfully: \(modelType.rawValue, privacy: .public)")
    }

    public func transcribe(audioArray: [Float], sampleRate: Int = 16000, language: String? = nil) async throws -> [TranscriptionSegment] {
        guard let model else {
            mlxSTTLogger.error("MLXSTTEngine.transcribe: model not loaded")
            throw MLXSTTError.modelNotLoaded
        }

        mlxSTTLogger.info("MLXSTTEngine.transcribe: processing \(audioArray.count, privacy: .public) samples")
        let parameters = STTGenerateParameters(maxTokens: 4096, language: language)
        let text = model.generate(audio: MLXArray(audioArray), generationParameters: parameters).text

        guard !text.isEmpty else {
            return []
        }

        let duration = Double(audioArray.count) / Double(sampleRate)
        let segment = TranscriptionSegment(
            text: text,
            startTime: 0.0,
            endTime: duration
        )

        mlxSTTLogger.info("MLXSTTEngine.transcribe: returning 1 segment")
        return [segment]
    }

    public func unload() {
        model = nil
        isLoaded = false
        mlxSTTLogger.info("MLXSTTEngine unloaded")
    }
}

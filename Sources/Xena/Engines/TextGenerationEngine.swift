import Foundation
import MLXLLM
import MLXHuggingFace
import Tokenizers
import MLXLMCommon

public final class TextGenerationEngine: @unchecked Sendable {
    private var modelContainer: ModelContainer?
    private(set) public var isLoaded: Bool = false
    private let modelRegistry: any ModelRegistryProtocol

    public init(modelRegistry: any ModelRegistryProtocol = ModelRegistry.shared) {
        self.modelRegistry = modelRegistry
    }

    public func load() async throws {
        let selectedId = ModelType.textGen.selectedID(in: modelRegistry)
        let textGenModels = modelRegistry.availableModels().filter { $0.type == .textGen }

        guard let textGenModel = textGenModels.first(where: { $0.id == selectedId && modelRegistry.isDownloaded($0) }) else {
            throw TextGenerationError.modelNotFound
        }

        let modelPath = modelRegistry.downloadPath(for: textGenModel)
        modelContainer = try await LLMModelFactory.shared.loadContainer(from: modelPath, using: #huggingFaceTokenizerLoader())
        isLoaded = true
    }

    public func generate(
        prompt: String,
        systemPrompt: String = "",
        maxTokens: Int = 512
    ) -> AsyncStream<String> {
        AsyncStream { continuation in
            guard let modelContainer else {
                continuation.finish()
                return
            }

            Task {
                do {
                    let messages: [[String: String]]
                    if systemPrompt.isEmpty {
                        messages = [["role": "user", "content": prompt]]
                    } else {
                        messages = [
                            ["role": "system", "content": systemPrompt],
                            ["role": "user", "content": prompt]
                        ]
                    }

                    // Live suggestions have a short token budget; reserve it for the answer.
                    let input = try await modelContainer.prepare(
                        input: .init(messages: messages, additionalContext: ["enable_thinking": false])
                    )

                    let temperature = UserDefaults.standard.double(forKey: "inference.temperature")
                    let parameters = GenerateParameters(
                        maxTokens: maxTokens,
                        temperature: temperature > 0 ? Float(temperature) : 0.7
                    )

                    var tokenCount = 0

                    let stream = try await modelContainer.generate(
                        input: input,
                        parameters: parameters
                    )

                    for await generation in stream {
                        switch generation {
                        case .chunk(let text):
                            continuation.yield(text)
                            tokenCount += 1
                            if tokenCount >= maxTokens {
                                continuation.finish()
                                return
                            }
                        case .info, .reasoning, .rejectedToolCall, .steering:
                            break
                        case .toolCall:
                            break
                        }
                    }

                    continuation.finish()
                } catch {
                    continuation.finish()
                }
            }
        }
    }

    public func generateWithTools(
        prompt: String,
        systemPrompt: String = "",
        tools: [[String: any Sendable]]? = nil,
        maxTokens: Int = 512
    ) -> AsyncStream<GenerationEvent> {
        AsyncStream { continuation in
            guard let modelContainer else {
                continuation.yield(.done)
                continuation.finish()
                return
            }

            Task {
                do {
                    let messages: [[String: String]]
                    if systemPrompt.isEmpty {
                        messages = [["role": "user", "content": prompt]]
                    } else {
                        messages = [
                            ["role": "system", "content": systemPrompt],
                            ["role": "user", "content": prompt],
                        ]
                    }

                    let thinkingEnabled = UserDefaults.standard.object(forKey: "inference.thinkingEnabled") == nil
                        ? true
                        : UserDefaults.standard.bool(forKey: "inference.thinkingEnabled")
                    let userInput = UserInput(messages: messages, tools: tools, additionalContext: ["enable_thinking": thinkingEnabled])
                    let input = try await modelContainer.prepare(input: userInput)

                    let temperature = UserDefaults.standard.double(forKey: "inference.temperature")
                    let parameters = GenerateParameters(
                        maxTokens: maxTokens,
                        temperature: temperature > 0 ? Float(temperature) : 0.7
                    )

                    var tokenCount = 0

                    let stream = try await modelContainer.generate(
                        input: input,
                        parameters: parameters
                    )

                    for await generation in stream {
                        switch generation {
                        case .chunk(let text):
                            continuation.yield(.text(text))
                            tokenCount += 1
                            if tokenCount >= maxTokens {
                                continuation.yield(.done)
                                continuation.finish()
                                return
                            }
                        case .toolCall(let toolCall):
                            continuation.yield(.toolCall(toolCall))
                        case .info, .reasoning, .rejectedToolCall, .steering:
                            break
                        }
                    }

                    continuation.yield(.done)
                    continuation.finish()
                } catch {
                    continuation.yield(.done)
                    continuation.finish()
                }
            }
        }
    }

    public func unload() {
        modelContainer = nil
        isLoaded = false
    }
}

extension TextGenerationEngine: TextGenerationWithToolsProviding {}

public enum TextGenerationError: Error, Sendable {
    case modelNotLoaded
    case modelNotFound
}

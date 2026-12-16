import Foundation

public protocol TextGenerationCapable: TextGenerationEngineProtocol {
    func generate(prompt: String, systemPrompt: String, maxTokens: Int) -> AsyncStream<String>
}

extension TextGenerationEngine: TextGenerationCapable {}

public final class LocalTextGenerationProvider: TextGenerationProvider, @unchecked Sendable {
    private let engine: any TextGenerationCapable

    private let loadOnDemand: Bool

    public init(engine: any TextGenerationCapable, loadOnDemand: Bool = false) {
        self.loadOnDemand = loadOnDemand
        self.engine = engine
    }

    public func generate(
        prompt: String,
        systemPrompt: String,
        maxTokens: Int,
        temperature: Double
    ) -> AsyncThrowingStream<String, Error> {
        let engine = self.engine
        let loadOnDemand = self.loadOnDemand
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    if !engine.isLoaded {
                        guard loadOnDemand else { throw ProviderError.notConfigured }
                        try await engine.load()
                    }
                    try Task.checkCancellation()
                    for await token in engine.generate(prompt: prompt, systemPrompt: systemPrompt, maxTokens: maxTokens) {
                        continuation.yield(token)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

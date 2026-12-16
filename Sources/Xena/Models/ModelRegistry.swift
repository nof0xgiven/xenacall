import Foundation

public protocol ModelRegistryProtocol: Sendable {
    func availableModels() -> [ModelDefinition]
    func isDownloaded(_ model: ModelDefinition) -> Bool
    func downloadPath(for model: ModelDefinition) -> URL
}

public typealias ModelRegistry = DynamicModelRegistry

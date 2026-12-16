import Foundation

public enum ProviderCapability: String, Codable, Sendable, Hashable, CaseIterable {
    case textGeneration
    case embedding
    case speechToText
    case vision
    case textToSpeech
}

public struct CloudModelDefinition: Sendable, Codable, Identifiable {
    public let id: String
    public let name: String
    public let capability: ProviderCapability
    public let contextWindow: Int?
    public let inputPricePer1MTokens: Double?
    public let outputPricePer1MTokens: Double?

    public init(
        id: String,
        name: String,
        capability: ProviderCapability,
        contextWindow: Int? = nil,
        inputPricePer1MTokens: Double? = nil,
        outputPricePer1MTokens: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.capability = capability
        self.contextWindow = contextWindow
        self.inputPricePer1MTokens = inputPricePer1MTokens
        self.outputPricePer1MTokens = outputPricePer1MTokens
    }
}

public enum ProviderAPI: String, Codable, Sendable, CaseIterable {
    case responses = "OpenAI Responses"
    case anthropic = "Anthropic Messages"
    case chat = "OpenAI Chat Completions"

    var endpoint: String {
        switch self {
        case .responses: "responses"
        case .anthropic: "messages"
        case .chat: "chat/completions"
        }
    }
}

public struct ProviderConfiguration: Sendable, Codable, Identifiable {
    public let id: String
    public let name: String
    public let baseURL: URL
    public let api: ProviderAPI
    public var availableModels: [CloudModelDefinition]
    public var supportedCapabilities: Set<ProviderCapability> { Set(availableModels.map(\.capability)) }
    var isCustom: Bool { id.hasPrefix("custom-") }

    static func custom() -> Self {
        .init(id: "custom-" + UUID().uuidString, name: "", baseURL: URL(string: "https://example.com/v1")!, api: .responses, availableModels: [])
    }

    static func validatedBaseURL(_ input: String) -> URL? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var url = URL(string: value, encodingInvalidCharacters: false), let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1", "[::1]"].contains(host)) else { return nil }
        if url.path.isEmpty || url.path == "/" { url.appendPathComponent("v1") }
        guard !["models", "responses", "messages", "completions"].contains(url.lastPathComponent) else { return nil }
        return url
    }
}

struct ProviderStore {
    var defaults: UserDefaults = .standard
    private static let key = "providerCatalogOverrides"

    private var overrides: [ProviderConfiguration] {
        guard let data = defaults.data(forKey: Self.key) else { return [] }
        return (try? JSONDecoder().decode([ProviderConfiguration].self, from: data)) ?? []
    }

    var providers: [ProviderConfiguration] {
        let saved = overrides
        return saved.filter { $0.isCustom && ProviderConfiguration.validatedBaseURL($0.baseURL.absoluteString) != nil } + ProviderCatalog.all.map { builtIn in
            var provider = builtIn
            if let cached = saved.first(where: { $0.id == builtIn.id }) { provider.availableModels = cached.availableModels }
            return provider
        }
    }

    func update(id: String, with config: ProviderConfiguration?) throws {
        var saved = overrides.filter { $0.id != id }
        if let config { saved.insert(config, at: 0) }
        defaults.set(try JSONEncoder().encode(saved), forKey: Self.key)
    }
}

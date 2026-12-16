import Foundation
import Testing
@testable import Xena

struct ProviderConnectionTests {
    @Test("Custom provider survives restart, uses the selected protocol and keeps the key out of preferences",
          arguments: ProviderAPI.allCases)
    func customConnection(api: ProviderAPI) throws {
        let suite = "ai.xena.connection-tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let keychain = KeychainService(serviceName: suite)
        let id = ProviderConfiguration.custom().id
        defer {
            try? keychain.delete(for: id)
            defaults.removePersistentDomain(forName: suite)
        }
        let base = try #require(ProviderConfiguration.validatedBaseURL("http://127.0.0.1:8080/gateway/v1/"))
        let model = try #require(ProviderCatalog.openRouter.availableModels.first)
        let provider = ProviderConfiguration(id: id, name: "Gateway", baseURL: base, api: api, availableModels: [model])
        let store = ProviderStore(defaults: defaults)
        try store.update(id: id, with: provider)
        func registry() -> ProviderRegistry {
            ProviderRegistry(keychainService: keychain, userDefaults: defaults, transcriptionEngine: TranscriptionEngine(),
                             textGenerationEngine: TextGenerationEngine(), embeddingEngine: EmbeddingEngine(), ocrEngine: OCREngine())
        }
        let key = UUID().uuidString
        let original = registry()
        try original.configureProvider(id: id, apiKey: key)
        original.selectProvider(for: .textGeneration, providerId: id, modelId: model.id)
        let preferences = try PropertyListSerialization.data(fromPropertyList: defaults.persistentDomain(forName: suite) ?? [:], format: .binary, options: 0)
        #expect(preferences.range(of: Data(key.utf8)) == nil)
        let restarted = registry()
        let active = try #require(restarted.activeTextGenProvider() as? EndpointProvider)
        #expect(active.model == model.id)
        #expect(active.connection.config.api == api)
        let request = active.connection.request(api.endpoint)
        #expect(active.connection.request("models").url?.path == "/gateway/v1/models")
        switch api {
        case .anthropic:
            #expect(request.url?.path == "/gateway/v1/messages")
            #expect(request.value(forHTTPHeaderField: "x-api-key") == key)
            #expect(request.value(forHTTPHeaderField: "anthropic-version") != nil)
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        case .responses, .chat:
            #expect(request.url?.path == (api == .responses ? "/gateway/v1/responses" : "/gateway/v1/chat/completions"))
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(key)")
            #expect(request.value(forHTTPHeaderField: "x-api-key") == nil)
        }
        let nextMeeting = try #require(registry().activeTextGenProvider() as? EndpointProvider)
        #expect(nextMeeting.connection === active.connection)

        keychain.clearConnections()
        let afterSleep = try #require(registry().activeTextGenProvider() as? EndpointProvider)
        #expect(afterSleep.connection !== active.connection)
        #expect(afterSleep.connection.apiKey == key)

        let replacement = UUID().uuidString
        try keychain.save(apiKey: replacement, for: id)
        let changed = try #require(registry().activeTextGenProvider() as? EndpointProvider)
        #expect(changed.connection.apiKey == replacement)
        try restarted.removeProvider(id: id)
        #expect(try keychain.connection(for: provider) == nil)
        #expect(registry().activeTextGenProvider() is LocalTextGenerationProvider)
        #expect(try keychain.retrieve(for: id) == nil)
    }

    @Test("Reject insecure remote and credential-bearing base URLs without losing custom prefixes")
    func baseURL() {
        for endpoint in ["http://api.openai.com/v1", "https://user:password@api.openai.com/v1", "https://api.openai.com/v1?key=value", "file:///tmp/api"] {
            #expect(ProviderConfiguration.validatedBaseURL(endpoint) == nil)
        }
        #expect(ProviderConfiguration.validatedBaseURL("https://api.anthropic.com") == ProviderCatalog.anthropic.baseURL)
        #expect(ProviderConfiguration.validatedBaseURL(ProviderCatalog.openRouter.baseURL.absoluteString) == ProviderCatalog.openRouter.baseURL)
    }
}

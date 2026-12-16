import Foundation

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}

public final class ProviderConnection: Sendable {
    let config: ProviderConfiguration
    let apiKey: String

    init(config: ProviderConfiguration, apiKey: String) {
        self.config = config
        self.apiKey = apiKey
    }

    private static let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)

    func request(_ path: String) -> URLRequest {
        var request = URLRequest(url: config.baseURL.appendingPathComponent(path))
        if config.api == .anthropic {
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        } else if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func validate(_ response: URLResponse) throws {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200..<300: return
        case 401, 403: throw ProviderError.invalidAPIKey
        case 429: throw ProviderError.rateLimited(retryAfter: 60)
        default: throw ProviderError.serverError(status, "Check the base URL, API format and model access.")
        }
    }

    func fetchModels() async throws -> [CloudModelDefinition] {
        var result: [CloudModelDefinition] = []
        var seen = Set<String>()
        var cursors = Set<String>()
        var next = request("models")
        next.timeoutInterval = 20
        while true {
            let (data, response) = try await Self.session.data(for: next)
            try validate(response)
            let page = try ModelPage(data: data, config: config)
            result += page.models.filter { seen.insert($0.id).inserted }
            guard config.api == .anthropic, let cursor = page.next else { break }
            guard cursors.insert(cursor).inserted, cursors.count < 100 else { break }
            next.url = request("models").url?.appending(queryItems: [URLQueryItem(name: "after_id", value: cursor)])
        }
        guard !result.isEmpty else { throw ProviderError.modelNotAvailable("No compatible text models were returned. Enter a model ID manually.") }
        return result
    }

    private struct ModelPage {
        let models: [CloudModelDefinition]
        let next: String?

        init(data: Data, config: ProviderConfiguration) throws {
            typealias Object = [String: Any]
            let root = try JSONSerialization.jsonObject(with: data)
            let envelope = root as? Object
            next = envelope?["has_more"] as? Bool == true ? envelope?["last_id"] as? String : nil
            guard let entries = (envelope?["data"] ?? envelope?["models"] ?? root) as? [Object] else {
                throw ProviderError.streamingError("Expected a model list. Check the API base URL.")
            }
            models = entries.compactMap { item in
                guard var id = (item["id"] ?? item["name"]) as? String else { return nil }
                if config.id == ProviderCatalog.googleGemini.id, id.hasPrefix("models/") { id.removeFirst(7) }
                let lower = id.lowercased()
                guard !id.isEmpty, !id.contains(where: \.isNewline), !lower.hasSuffix(":batch") else { return nil }
                let architecture = item["architecture"] as? Object
                if let outputs = architecture?["output_modalities"] as? [String], outputs != ["text"] { return nil }
                if let caps = item["capabilities"] as? Object, caps["completion_chat"] as? Bool == false { return nil }
                if !config.isCustom {
                    let unsupported = ["embedding", "-embed", "whisper", "transcribe", "-tts", "moderation", "realtime", "dall-e", "gpt-image", "rerank", "-audio", "-image-", "sora-"]
                    guard !unsupported.contains(where: lower.contains) else { return nil }
                }
                let name = (item["display_name"] ?? item["name"]) as? String ?? id
                let pricing = item["pricing"] as? Object
                func cost(_ key: String) -> Double? {
                    guard let price = pricing?[key] as? String, let value = Double(price), value.isFinite, value >= 0 else { return nil }
                    return value * 1_000_000
                }
                return CloudModelDefinition(id: id, name: name.isEmpty ? id : name, capability: .textGeneration,
                                            contextWindow: item["context_length"] as? Int,
                                            inputPricePer1MTokens: cost("prompt"), outputPricePer1MTokens: cost("completion"))
            }
        }
    }

    func stream(body: [String: Any]) throws -> AsyncThrowingStream<String, Error> {
        var post = request(config.api.endpoint)
        post.httpMethod = "POST"
        post.setValue("application/json", forHTTPHeaderField: "Content-Type")
        post.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        post.httpBody = try JSONSerialization.data(withJSONObject: body)
        let request = post
        return AsyncThrowingStream { continuation in
            let task = Task { [self] in
                do {
                    let (bytes, response) = try await Self.session.bytes(for: request)
                    try validate(response)
                    var receivedText = false
                    for try await line in bytes.lines where line.hasPrefix("data:") {
                        try Task.checkCancellation()
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { break }
                        guard !payload.isEmpty else { continue }
                        if let token = try config.api.token(from: Data(payload.utf8)), !token.isEmpty {
                            continuation.yield(token)
                            receivedText = true
                        }
                    }
                    guard receivedText else { throw ProviderError.streamingError("No text received. Check the model and API format.") }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

extension ProviderAPI {
    func token(from data: Data) throws -> String? {
        typealias Object = [String: Any]
        guard let event = try JSONSerialization.jsonObject(with: data) as? Object else { return nil }
        let type = event["type"] as? String
        if (event["error"] != nil && !(event["error"] is NSNull)) || type == "error" || type == "response.failed" || type == "response.incomplete" {
            throw ProviderError.streamingError("Generation did not complete. Check the model, token limit and account access.")
        }
        switch self {
        case .responses:
            return type == "response.output_text.delta" ? event["delta"] as? String : nil
        case .anthropic:
            guard type == "content_block_delta", let delta = event["delta"] as? Object, delta["type"] as? String == "text_delta" else { return nil }
            return delta["text"] as? String
        case .chat:
            let first = (event["choices"] as? [Object])?.first
            return (first?["delta"] as? Object)?["content"] as? String
        }
    }
}

struct EndpointProvider: TextGenerationProvider, VisionProvider {
    let connection: ProviderConnection
    let model: String

    func generate(prompt: String, systemPrompt: String, maxTokens: Int, temperature: Double) -> AsyncThrowingStream<String, Error> {
        send(prompt: prompt, system: systemPrompt, limit: maxTokens, temperature: temperature)
    }

    func extractText(from imageData: Data, prompt: String) async throws -> String {
        var result = ""
        for try await token in analyzeImage(imageData: imageData, prompt: prompt) { result += token }
        return result
    }

    func analyzeImage(imageData: Data, prompt: String) -> AsyncThrowingStream<String, Error> {
        send(prompt: prompt, system: "", limit: 4096, temperature: 0.1, image: imageData)
    }

    private func send(prompt: String, system: String, limit: Int, temperature: Double, image: Data? = nil) -> AsyncThrowingStream<String, Error> {
        var body: [String: Any] = ["model": model, "stream": true]
        switch connection.config.api {
        case .responses:
            body["store"] = false
            body["max_output_tokens"] = limit
            if !system.isEmpty { body["instructions"] = system }
            if let image {
                let parts = [["type": "input_text", "text": prompt], ["type": "input_image", "image_url": "data:image/jpeg;base64,\(image.base64EncodedString())"]]
                body["input"] = [["role": "user", "content": parts] as [String: Any]]
            } else { body["input"] = prompt }
        case .anthropic:
            if !system.isEmpty { body["system"] = system }
            body["messages"] = [["role": "user", "content": prompt]]
            body["max_tokens"] = limit
        case .chat:
            var messages = [["role": "user", "content": prompt]]
            if !system.isEmpty { messages.insert(["role": "system", "content": system], at: 0) }
            body["messages"] = messages
            body["max_tokens"] = limit
            body["temperature"] = temperature
        }
        do { return try connection.stream(body: body) }
        catch { return AsyncThrowingStream { $0.finish(throwing: error) } }
    }
}

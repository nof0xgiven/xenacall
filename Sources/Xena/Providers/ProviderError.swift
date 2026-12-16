import Foundation

public enum ProviderError: Error, Sendable {
    case notConfigured
    case invalidAPIKey
    case rateLimited(retryAfter: TimeInterval)
    case modelNotAvailable(String)
    case networkError(String)
    case serverError(Int, String)
    case streamingError(String)
}

public protocol OpenAIHTTPError: Error {
    var statusCode: Int { get }
    var message: String { get }
}

public protocol AnthropicHTTPError: Error {
    var statusCode: Int { get }
    var message: String { get }
}

extension ProviderError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notConfigured: "Choose a provider and model in Settings → Providers."
        case .invalidAPIKey: "Access denied. Check the API key and account permissions."
        case .rateLimited: "Rate limit reached. Try again in a minute."
        case .modelNotAvailable(let message), .streamingError(let message): message
        case .networkError: "Could not reach the provider. Check your connection and API settings."
        case .serverError(let code, _): "Provider returned HTTP \(code). Check the base URL, API format and model access."
        }
    }
}

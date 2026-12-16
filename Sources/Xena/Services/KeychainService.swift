import Foundation
import Security

public protocol KeychainServiceProtocol: Sendable {
    func save(apiKey: String, for providerId: String) throws
    func retrieve(for providerId: String) throws -> String?
    func delete(for providerId: String) throws
    func listProviderIds() throws -> [String]
    func connection(for config: ProviderConfiguration) throws -> ProviderConnection?
}

extension KeychainServiceProtocol {
    public func connection(for config: ProviderConfiguration) throws -> ProviderConnection? {
        guard let key = try retrieve(for: config.id), !key.isEmpty else { return nil }
        return ProviderConnection(config: config, apiKey: key)
    }
}

public final class KeychainService: KeychainServiceProtocol, @unchecked Sendable {
    public static let shared = KeychainService()
    private let lock = NSLock()
    private var connections: [String: ProviderConnection] = [:]
    private let serviceName: String

    public init(serviceName: String = "ai.xena.api-keys") {
        self.serviceName = serviceName
    }

    public func connection(for config: ProviderConfiguration) throws -> ProviderConnection? {
        try lock.withLock {
            if let current = connections[config.id], current.config.baseURL == config.baseURL,
               current.config.api == config.api { return current }
            guard let key = try retrieve(for: config.id), !key.isEmpty else { return nil }
            let connection = ProviderConnection(config: config, apiKey: key)
            connections[config.id] = connection
            return connection
        }
    }

    func clearConnections() {
        lock.withLock { connections.removeAll() }
    }

    private func query(for providerId: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: serviceName,
         kSecAttrAccount as String: providerId]
    }

    public func save(apiKey: String, for providerId: String) throws {
        try lock.withLock {
            let item = query(for: providerId)
            let update = [kSecValueData as String: Data(apiKey.utf8)]
            var status = SecItemUpdate(item as CFDictionary, update as CFDictionary)
            if status == errSecItemNotFound {
                let newItem = item.merging(update) { _, value in value }
                status = SecItemAdd(newItem as CFDictionary, nil)
            }
            guard status == errSecSuccess else { throw KeychainError.operationFailed(status) }
            connections[providerId] = nil
        }
    }

    public func retrieve(for providerId: String) throws -> String? {
        var query = query(for: providerId)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound {
            return nil
        }

        guard status == errSecSuccess else {
            throw KeychainError.operationFailed(status)
        }

        guard let data = result as? Data,
              let string = String(data: data, encoding: .utf8) else {
            throw KeychainError.decodingFailed
        }

        return string
    }

    public func delete(for providerId: String) throws {
        try lock.withLock {
            let status = SecItemDelete(query(for: providerId) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw KeychainError.operationFailed(status)
            }
            connections[providerId] = nil
        }
    }

    public func listProviderIds() throws -> [String] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound {
            return []
        }

        guard status == errSecSuccess else {
            throw KeychainError.operationFailed(status)
        }

        guard let items = result as? [[String: Any]] else {
            return []
        }

        return items.compactMap { $0[kSecAttrAccount as String] as? String }
    }
}

public enum KeychainError: Error, Sendable {
    case encodingFailed
    case decodingFailed
    case operationFailed(OSStatus)
}

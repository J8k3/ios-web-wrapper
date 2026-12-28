import Foundation
import Security

/// Where device credentials are kept.
public protocol TokenStore {
    func token(for deviceID: String) throws -> String?
    func setToken(_ token: String, for deviceID: String) throws
    func removeToken(for deviceID: String) throws
    func removeAll() throws
}

public enum TokenStoreError: Error, Equatable {
    case keychain(OSStatus)
}

/// Keychain-backed token storage.
///
/// Tokens are readable only while the phone is unlocked and are bound to this
/// device: they are excluded from backups and never move to a new phone
/// (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`).
public struct KeychainTokenStore: TokenStore {
    private let service: String

    public init(service: String) {
        self.service = service
    }

    private func baseQuery(_ deviceID: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecUseDataProtectionKeychain as String: true
        ]
        if let deviceID { query[kSecAttrAccount as String] = deviceID }
        return query
    }

    public func token(for deviceID: String) throws -> String? {
        var query = baseQuery(deviceID)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        case errSecItemNotFound:
            return nil
        default:
            throw TokenStoreError.keychain(status)
        }
    }

    public func setToken(_ token: String, for deviceID: String) throws {
        let data = Data(token.utf8)
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(baseQuery(deviceID) as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var add = baseQuery(deviceID)
            add.merge(update) { _, new in new }
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw TokenStoreError.keychain(addStatus) }
        } else if status != errSecSuccess {
            throw TokenStoreError.keychain(status)
        }
    }

    public func removeToken(for deviceID: String) throws {
        let status = SecItemDelete(baseQuery(deviceID) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw TokenStoreError.keychain(status) }
    }

    public func removeAll() throws {
        let status = SecItemDelete(baseQuery(nil) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw TokenStoreError.keychain(status) }
    }
}

/// In-memory store for tests and previews.
public final class InMemoryTokenStore: TokenStore {
    private var tokens: [String: String] = [:]
    public init() {}
    public func token(for deviceID: String) throws -> String? { tokens[deviceID] }
    public func setToken(_ token: String, for deviceID: String) throws { tokens[deviceID] = token }
    public func removeToken(for deviceID: String) throws { tokens[deviceID] = nil }
    public func removeAll() throws { tokens.removeAll() }
}

/// Rules for a credential typed or pasted by a person.
public enum TokenInput {
    public static let maximumLength = 4096

    /// Trims surrounding whitespace and returns nil when the result is empty,
    /// too long, or contains characters that can't travel in an HTTP header.
    public static func normalize(_ raw: String) -> String? {
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, token.count <= maximumLength else { return nil }
        let allowed = token.unicodeScalars.allSatisfy { $0.value >= 0x21 && $0.value <= 0x7E }
        return allowed ? token : nil
    }
}

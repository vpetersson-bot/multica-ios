import Foundation

#if canImport(Security)
    import Security
#endif

/// What survives an app restart: which server, which session token, which workspace.
public struct StoredSession: Codable, Hashable, Sendable {
    public var server: ServerConfiguration
    public var token: String
    public var workspaceSlug: String?

    public init(server: ServerConfiguration, token: String, workspaceSlug: String? = nil) {
        self.server = server
        self.token = token
        self.workspaceSlug = workspaceSlug
    }
}

public protocol CredentialStore: Sendable {
    func load() throws -> StoredSession?
    func save(_ session: StoredSession) throws
    func clear() throws
}

/// Process-lifetime store for tests and SwiftUI previews.
public final class InMemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var session: StoredSession?

    public init(_ session: StoredSession? = nil) {
        self.session = session
    }

    public func load() throws -> StoredSession? { lock.withLock { session } }
    public func save(_ session: StoredSession) throws { lock.withLock { self.session = session } }
    public func clear() throws { lock.withLock { session = nil } }
}

#if canImport(Security)
    /// Keeps the session in the Keychain, readable only while the device is
    /// unlocked and never migrated to another device through a backup.
    public struct KeychainCredentialStore: CredentialStore {
        private let service: String
        private let account = "session"

        public init(service: String = "multica-ios.session") {
            self.service = service
        }

        private var baseQuery: [String: Any] {
            [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
            ]
        }

        public func load() throws -> StoredSession? {
            var query = baseQuery
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &item)
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess, let data = item as? Data else { throw KeychainError(status: status) }
            return try JSONDecoder().decode(StoredSession.self, from: data)
        }

        public func save(_ session: StoredSession) throws {
            let data = try JSONEncoder().encode(session)
            let attributes: [String: Any] = [
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ]
            let status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
            if status == errSecItemNotFound {
                let addStatus = SecItemAdd(baseQuery.merging(attributes) { $1 } as CFDictionary, nil)
                guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
            } else if status != errSecSuccess {
                throw KeychainError(status: status)
            }
        }

        public func clear() throws {
            let status = SecItemDelete(baseQuery as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
        }
    }

    public struct KeychainError: Error, Sendable {
        public let status: OSStatus
    }
#endif

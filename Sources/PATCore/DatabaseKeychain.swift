#if os(macOS)
import Foundation
import Security

public enum DatabaseKeyError: Error, CustomStringConvertible {
    case randomFailed(OSStatus)
    case saveFailed(OSStatus)
    case readFailed(OSStatus)
    case rejectedShortKey

    public var description: String {
        switch self {
        case .randomFailed(let code):
            return "Could not generate a database key (OSStatus \(code))."
        case .saveFailed(let code):
            return "Could not save the database key in the Keychain (OSStatus \(code))."
        case .readFailed(let code):
            return "Could not read the database key from the Keychain (OSStatus \(code))."
        case .rejectedShortKey:
            return "The Keychain key is too short to open the database."
        }
    }
}

/// The SQLCipher passphrase. It stays in the Keychain on this Mac.
/// PAT does not copy it into the repo, the database, or a log.
public enum DatabaseKeychain {
    public static let service = "com.hilleldror.pat"
    public static let account = "sqlcipher-key"

    public static func loadOrCreateKey() throws -> Data {
        if let existing = try read() {
            guard existing.count >= 32 else { throw DatabaseKeyError.rejectedShortKey }
            return existing
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = bytes.withUnsafeMutableBytes { buffer -> OSStatus in
            guard let base = buffer.baseAddress else { return errSecAllocate }
            return SecRandomCopyBytes(kSecRandomDefault, buffer.count, base)
        }
        guard status == errSecSuccess else { throw DatabaseKeyError.randomFailed(status) }
        let data = Data(bytes)
        try save(data)
        return data
    }

    private static func query() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false,
        ]
    }

    private static func read() throws -> Data? {
        var query = query()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw DatabaseKeyError.readFailed(status) }
        return item as? Data
    }

    private static func save(_ data: Data) throws {
        var query = query()
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        query[kSecValueData as String] = data
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw DatabaseKeyError.saveFailed(status) }
    }
}
#endif

import Foundation
import Security

/// Secrets. They never leave this device: not synced, not in backups restored elsewhere.
enum Keychain {
    enum Item: String {
        case hevyKey = "hevy-api-key"
        /// Claude's API key, for the coach.
        case claudeAPIKey = "claude-api-key"
        /// Has the password of the user's server in it.
        case serverAddress = "server-address"
        /// The Secure Enclave's handle to the key that signs what goes to the server.
        case deviceKey = "device-key"

        fileprivate var query: [String: Any] {
            [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: rawValue]
        }
    }

    /// Readable with the phone locked (after the first unlock): leaving home wakes the app in the pocket, and it must reach the server.
    private static var accessible: CFString { kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly }

    static func read(_ item: Item = .hevyKey) -> String? {
        var result: AnyObject?
        let query = item.query.merging([kSecReturnData as String: true, kSecReturnAttributes as String: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let found = result as? [String: Any], let data = found[kSecValueData as String] as? Data else { return nil }
        // Items saved before this could only be read unlocked. A failed update is tried again on the next read.
        if found[kSecAttrAccessible as String] as? String != accessible as String {
            let new: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: accessible]
            SecItemUpdate(item.query as CFDictionary, new as CFDictionary)
        }
        return String(data: data, encoding: .utf8)
    }

    /// True only when nothing was ever stored: `read` also gives nil when the keychain can't be read.
    static func isMissing(_ item: Item) -> Bool {
        SecItemCopyMatching(item.query as CFDictionary, nil) == errSecItemNotFound
    }

    /// nil or an empty value deletes the stored one.
    static func write(_ value: String?, to item: Item = .hevyKey) -> Bool {
        let deleted = SecItemDelete(item.query as CFDictionary)
        guard let value, !value.isEmpty else { return deleted == errSecSuccess || deleted == errSecItemNotFound }
        let new = item.query.merging([
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: accessible,
        ]) { $1 }
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }
}

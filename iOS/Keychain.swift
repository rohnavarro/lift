import Foundation
import Security

/// The Hevy api key. Never leaves this device: not synced, not in backups restored elsewhere.
enum Keychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "hevy-api-key",
    ]

    static func read() -> String? {
        var result: AnyObject?
        let status = SecItemCopyMatching(query.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// nil or an empty key deletes the stored one.
    static func write(_ key: String?) -> Bool {
        let deleted = SecItemDelete(query as CFDictionary)
        guard let key, !key.isEmpty else { return deleted == errSecSuccess || deleted == errSecItemNotFound }
        let item = query.merging([
            kSecValueData as String: Data(key.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]) { $1 }
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}

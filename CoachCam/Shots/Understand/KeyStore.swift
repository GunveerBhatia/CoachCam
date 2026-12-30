import Foundation
import Security

/// The owner's Gemini key, in the Keychain on this device only (no iCloud sync, no access
/// group, so free-Apple-ID sideloading keeps working). The key is never logged.
enum KeyStore {
    static let service = "com.gunveer.coachcam.gemini"
    static let account = "gemini-api-key"

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    /// Saves the trimmed key (an empty one deletes it). True on success.
    @discardableResult
    static func save(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return delete() }
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        if status == errSecSuccess {
            Log.info("[UNDERSTAND] Gemini key saved")
            return true
        }
        Log.error("[UNDERSTAND] Couldn't save the Gemini key (Keychain status \(status))")
        return false
    }

    static func load() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data,
              let key = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else {
            if status != errSecItemNotFound, status != errSecSuccess {
                Log.warn("[UNDERSTAND] Couldn't read the Gemini key (Keychain status \(status))")
            }
            return nil
        }
        return key
    }

    @discardableResult
    static func delete() -> Bool {
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    /// "••••1a2B": only the last 4 characters, and only when the key is long enough that they
    /// give nothing away.
    static func masked(_ key: String) -> String {
        let t = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 12 else { return "••••" }
        return "••••" + t.suffix(4)
    }
}

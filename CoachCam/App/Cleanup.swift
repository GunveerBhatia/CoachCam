import Foundation
import Security

/// One-time cleanup when the v2 app first runs over the old version:
/// removes the Claude API key from the Keychain, the old saved corrections and naming
/// memory, and every old setting. Your photos are never touched.
enum Cleanup {
    private static let doneKey = "cleanupV2Done"

    static func runOnce() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }
        var removed: [String] = []

        // 1. The old Claude API key (and anything else this app kept in the Keychain).
        let keyQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "CoachCam",
            kSecAttrAccount as String: "anthropic-api-key"
        ]
        let keyStatus = SecItemDelete(keyQuery as CFDictionary)
        let allStatus = SecItemDelete([kSecClass as String: kSecClassGenericPassword] as CFDictionary)
        if keyStatus == errSecSuccess || allStatus == errSecSuccess {
            removed.append("API key")
        } else if keyStatus != errSecItemNotFound || allStatus != errSecItemNotFound {
            Log.warn("Keychain cleanup returned \(keyStatus)/\(allStatus)")
        }

        // 2. Old saved corrections and naming memory.
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        for name in ["person-type-corrections.json", "object-memory.json"] {
            let url = support.appendingPathComponent(name)
            if (try? FileManager.default.removeItem(at: url)) != nil { removed.append(name) }
        }

        // 3. Every old setting (all belonged to removed features).
        if let bundleID = Bundle.main.bundleIdentifier,
           let old = defaults.persistentDomain(forName: bundleID), !old.isEmpty {
            defaults.removePersistentDomain(forName: bundleID)
            removed.append("\(old.count) old settings")
        }

        defaults.set(true, forKey: doneKey)
        Log.info("v2 cleanup: " + (removed.isEmpty ? "nothing to remove" : "removed " + removed.joined(separator: ", ")))
    }
}

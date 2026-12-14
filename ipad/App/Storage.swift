import Foundation
import LamplightCore
import Security

/// Keeps the session on the device. Sign-in tokens go in the keychain. Everything else goes in the app's preferences.
final class DeviceStore: KeyValueStore {
    private let defaults = UserDefaults.standard
    private let secretKeys: Set<String> = ["token", "profiles", "seerrCookie"]
    private let prefix = "session."

    init() {
        // The keychain outlives the app. A fresh install starts signed out.
        if defaults.string(forKey: prefix + "installed") == nil {
            for key in secretKeys {
                Keychain.remove(key)
            }
            defaults.set("yes", forKey: prefix + "installed")
        }
    }

    func read(_ key: String) -> String {
        if secretKeys.contains(key), let secret = Keychain.read(key) {
            return secret
        }
        return defaults.string(forKey: prefix + key) ?? ""
    }

    func write(_ key: String, _ value: String) {
        if secretKeys.contains(key), Keychain.write(key, value) {
            defaults.removeObject(forKey: prefix + key)
            return
        }
        defaults.set(value, forKey: prefix + key)
    }
}

enum Keychain {
    private static let service = "com.etducky.lamplight"

    private static func query(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }

    static func read(_ key: String) -> String? {
        var search = query(key)
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: AnyObject?
        guard SecItemCopyMatching(search as CFDictionary, &found) == errSecSuccess, let data = found as? Data else {
            return nil
        }
        return String(decoding: data, as: UTF8.self)
    }

    static func write(_ key: String, _ value: String) -> Bool {
        remove(key)
        var entry = query(key)
        entry[kSecValueData as String] = Data(value.utf8)
        entry[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(entry as CFDictionary, nil) == errSecSuccess
    }

    static func remove(_ key: String) {
        SecItemDelete(query(key) as CFDictionary)
    }
}

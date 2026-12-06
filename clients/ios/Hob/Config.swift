import Foundation
import Security

/// Where hob is and who this phone is: the server URL in defaults, the
/// person's key in the keychain. Both are also kept in the keychain group
/// the share extension (HobShare) belongs to, which has no defaults of
/// the app's: see `share()`.
enum Config {
    /// HOB_SERVER_URL at build time (project.yml, or on the xcodebuild line);
    /// the settings screen can change it either way.
    static let defaultServerURL = Bundle.main.object(forInfoDictionaryKey: "HobServerURL") as? String ?? ""

    /// The same names the Ruby clients use. Set for a simulator launch
    /// (`SIMCTL_CHILD_HOB_URL=… SIMCTL_CHILD_HOB_KEY=… xcrun simctl launch …`)
    /// to skip the settings screen; a saved key still wins.
    private static let environment = ProcessInfo.processInfo.environment

    static var serverURL: String {
        get { UserDefaults.standard.string(forKey: "hobServerURL") ?? Keychain.read("server-url") ?? environment["HOB_URL"] ?? defaultServerURL }
        set {
            UserDefaults.standard.set(newValue, forKey: "hobServerURL")
            Keychain.write(newValue, account: "server-url")
        }
    }

    static var apiKey: String? {
        get { Keychain.read("api-key") ?? environment["HOB_KEY"] }
        set {
            if let newValue, !newValue.isEmpty { Keychain.write(newValue, account: "api-key") } else { Keychain.delete("api-key") }
        }
    }

    /// Re-save what the app holds, so it lands in the keychain group the
    /// share extension reads: with `keychain-access-groups` in both targets'
    /// entitlements, an item written without a group goes to the first
    /// listed, the shared one. A key saved before the extension existed sits
    /// in the app's own group until this runs. Only a saved key, never one
    /// from the environment.
    static func share() {
        if let key = Keychain.read("api-key") { Keychain.write(key, account: "api-key") }
        if let url = UserDefaults.standard.string(forKey: "hobServerURL") { Keychain.write(url, account: "server-url") }
    }

    static func client() -> HobClient? {
        guard let key = apiKey, !key.isEmpty, let url = URL(string: serverURL), url.host != nil else { return nil }
        return HobClient(baseURL: url, key: key)
    }
}

enum Keychain {
    private static let service = "place.amber.hob"

    static func read(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String, account: String) {
        delete(account)
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func delete(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

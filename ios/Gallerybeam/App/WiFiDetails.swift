import Foundation
import Security

/// The network guests should join, for the "Join Wi-Fi" QR code. iOS doesn't
/// let apps read the Personal Hotspot name or password, so the owner types
/// them once. The name lives in UserDefaults; the password in the Keychain.
final class WiFiDetails: ObservableObject {
    @Published var name: String {
        didSet { UserDefaults.standard.set(name, forKey: "wifiName") }
    }
    @Published var password: String {
        didSet { Keychain.set(password, account: "wifiPassword") }
    }

    init() {
        name = UserDefaults.standard.string(forKey: "wifiName") ?? ""
        password = Keychain.get(account: "wifiPassword") ?? ""
    }

    /// Set up enough to show the Wi-Fi QR code.
    var isConfigured: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }
}

/// A tiny wrapper over the Keychain for one app-private string per account.
enum Keychain {
    private static let service = "com.gallerybeam.app"

    static func set(_ value: String, account: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty else { return }
        var add = query
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(account: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account,
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

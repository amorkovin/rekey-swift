import Foundation
import Security

/// Keychain implementation of `SecretsStoring`: one generic-password item per provider,
/// service = bundle id (injectable), account `apiKey.<providerId>`. Spec 01 §2.3.
/// Keys are never logged.
///
/// Reading a key's *data* is what macOS guards: the build is signed without a Team ID, so the login keychain
/// ties each item to the binary's cdhash (`partition_id`) and asks for the login password after every rebuild or
/// update. So that this prompt never comes up from the status menu (while a menu is open the user can't type
/// into it) or any other UI that only needs to know whether a key exists, the last four characters are kept
/// in the item's non-secret `kSecAttrGeneric` attribute and `hint` reads attributes only. Key data is read only
/// when a request needs it, and kept in memory for the rest of the session.
@MainActor
final class KeychainSecretsStore: SecretsStoring {
    private let service: String
    /// Keys read or written in this session, so the data is read (and the user possibly asked) once per launch.
    private var cache: [ProviderID: String] = [:]

    init(service: String = Bundle.main.bundleIdentifier ?? "com.andreymorkovin.rekey.swift") {
        self.service = service
    }

    private func query(_ provider: ProviderID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "apiKey.\(provider.rawValue)",
        ]
    }

    func apiKey(for provider: ProviderID) throws(SecretsError) -> String? {
        if let cached = cache[provider] { return cached }
        var q = query(provider)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw .keychain(status: status) }
        guard let data = result as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty else { return nil }
        cache[provider] = key
        return key
    }

    func setAPIKey(_ key: String, for provider: ProviderID) throws(SecretsError) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try deleteAPIKey(for: provider)
            return
        }
        let data = Data(trimmed.utf8)
        let last4 = Data(KeyHint(key: trimmed).last4.utf8)
        let updateStatus = SecItemUpdate(
            query(provider) as CFDictionary,
            [kSecValueData as String: data, kSecAttrGeneric as String: last4] as CFDictionary)
        if updateStatus == errSecSuccess {
            cache[provider] = trimmed
            return
        }
        guard updateStatus == errSecItemNotFound else { throw .keychain(status: updateStatus) }

        var item = query(provider)
        item[kSecValueData as String] = data
        item[kSecAttrGeneric as String] = last4
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        let addStatus = SecItemAdd(item as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw .keychain(status: addStatus) }
        cache[provider] = trimmed
    }

    func deleteAPIKey(for provider: ProviderID) throws(SecretsError) {
        let status = SecItemDelete(query(provider) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw .keychain(status: status) }
        cache[provider] = nil
    }

    /// Attributes only, never the key data (see the type's comment), so it never asks for a password. An item
    /// saved before the last four characters were kept as an attribute reports a key without them, until the
    /// key is read in this session or saved again.
    func hint(for provider: ProviderID) -> KeyHint {
        if let cached = cache[provider] { return KeyHint(key: cached) }
        var q = query(provider)
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
              let attributes = result as? [String: Any] else { return .none }
        let last4 = (attributes[kSecAttrGeneric as String] as? Data).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        return KeyHint(hasKey: true, last4: last4)
    }
}

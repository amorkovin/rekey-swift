import Foundation
import Security

/// Keychain implementation of `SecretsStoring`: one generic-password item per provider,
/// service = bundle id (injectable), account `apiKey.<providerId>`. Spec 01 §2.3.
/// Keys are never logged.
@MainActor
final class KeychainSecretsStore: SecretsStoring {
    private let service: String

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
        var q = query(provider)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw .keychain(status: status) }
        guard let data = result as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty else { return nil }
        return key
    }

    func setAPIKey(_ key: String, for provider: ProviderID) throws(SecretsError) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try deleteAPIKey(for: provider)
            return
        }
        let data = Data(trimmed.utf8)
        let updateStatus = SecItemUpdate(query(provider) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else { throw .keychain(status: updateStatus) }

        var item = query(provider)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        let addStatus = SecItemAdd(item as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw .keychain(status: addStatus) }
    }

    func deleteAPIKey(for provider: ProviderID) throws(SecretsError) {
        let status = SecItemDelete(query(provider) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw .keychain(status: status) }
    }

    func hint(for provider: ProviderID) -> KeyHint {
        KeyHint(key: (try? apiKey(for: provider)) ?? nil)
    }
}

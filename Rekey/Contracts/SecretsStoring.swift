import Foundation

/// Per-provider API keys in the Keychain. Implemented in `Core/Secrets`. Spec 01 §2.3.
///
/// One generic-password item per provider (`kSecClassGenericPassword`, service = bundle id,
/// account `apiKey.<providerId>`, `kSecAttrAccessibleWhenUnlocked`). Keys never reach UI layers
/// (they get `KeyHint`) and are never logged.
@MainActor
protocol SecretsStoring: AnyObject {
    /// The stored key, or nil when there is none.
    func apiKey(for provider: ProviderID) throws(SecretsError) -> String?

    /// Stores the trimmed key, replacing any previous one. A blank key deletes the item.
    func setAPIKey(_ key: String, for provider: ProviderID) throws(SecretsError)

    /// Removes the key; no error if there was none.
    func deleteAPIKey(for provider: ProviderID) throws(SecretsError)

    /// What the UI may show about the key (`getApiKeyHint`). Never throws: errors read as "no key".
    func hint(for provider: ProviderID) -> KeyHint
}

/// `{hasKey, last4}`. Spec 01 §2.1.
struct KeyHint: Equatable, Sendable {
    var hasKey: Bool
    /// Last four characters of the key, or "" when there is no key.
    var last4: String

    static let none = KeyHint(hasKey: false, last4: "")

    init(hasKey: Bool, last4: String) {
        self.hasKey = hasKey
        self.last4 = last4
    }

    init(key: String?) {
        let key = key ?? ""
        self.init(hasKey: !key.isEmpty, last4: String(key.suffix(4)))
    }
}

enum SecretsError: Error, Equatable, Sendable {
    /// A Keychain call failed with this `OSStatus`.
    case keychain(status: Int32)
}

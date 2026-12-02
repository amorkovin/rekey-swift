import Foundation

/// The API key status next to the key field. Spec 03 §3.1 "API key", spec 01 §3.7 `checkApiKey`.
enum KeyCheckState: Equatable, Sendable {
    /// No key saved for the provider.
    case notSet
    /// A models-list request with the key is running.
    case checking
    /// The provider listed its models.
    case connected
    /// HTTP 401.
    case rejected(ProviderID)
    /// Any other failure (offline, 5xx, timeout…).
    case unreachable(ProviderID)
    /// The key couldn't be written to the Keychain (not in the Electron UI).
    case saveFailed

    enum Tone: Equatable, Sendable { case muted, ok, warn, bad }

    var text: String {
        switch self {
        case .notSet: "Not set"
        case .checking: "Checking…"
        case .connected: "Connected"
        case .rejected(let provider): "Key rejected by \(provider.shortName)"
        case .unreachable(let provider): "Couldn’t reach \(provider.shortName)"
        case .saveFailed: "Couldn’t save the key"
        }
    }

    var tone: Tone {
        switch self {
        case .notSet, .checking: .muted
        case .connected: .ok
        case .rejected, .saveFailed: .bad
        case .unreachable: .warn
        }
    }

    /// The outcome of `listModels` for the key check: 401 → rejected, anything else → unreachable.
    static func from(_ error: LLMError, provider: ProviderID) -> KeyCheckState {
        if case .noAPIKey = error { return .notSet }
        return error.status == 401 ? .rejected(provider) : .unreachable(provider)
    }
}

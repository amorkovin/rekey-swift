import Foundation

/// Talks to the four LLM providers over `URLSession`. Implemented in `Core/LLM`. Spec 01 §3.
///
/// Stateless with respect to settings: callers resolve provider, model and key (from
/// `SettingsStoring` / `SecretsStoring`) and pass them in. Implementations must never log keys,
/// request headers or URLs carrying keys, and must map every failure to `LLMError`.
protocol LLMClient: Sendable {
    /// One-shot completion of a single user message (system prompt "You are a helpful assistant."),
    /// no streaming, no retries. Spec 01 §3.2–3.5.
    ///
    /// - A blank `model` means the provider's default model.
    /// - An empty `apiKey` throws `.noAPIKey(provider)` without a request.
    /// - Cancelling the calling task cancels the request and throws `.canceled` (Esc during an action).
    /// - Requests time out after 60 s (an improvement over Electron, which had none; spec 02 §3.3).
    /// - The answer is returned as is (not trimmed); an empty answer throws `.emptyAnswer`.
    func complete(prompt: String, provider: ProviderID, model: String, apiKey: String) async throws(LLMError) -> String

    /// Model ids offered by the provider, filtered and ordered as in spec 01 §3.7. 15 s timeout.
    /// Also serves as the API key check (a 401 means the key is rejected).
    func listModels(provider: ProviderID, apiKey: String) async throws(LLMError) -> [String]
}

/// Every failure an `LLMClient` reports. Mirrors `toApiError` and its predicates. Spec 01 §3.6.
enum LLMError: Error, Equatable, Sendable {
    /// No key stored for the provider (`NO_API_KEY`).
    case noAPIKey(ProviderID)
    /// The calling task was cancelled (`CANCELED`).
    case canceled
    /// The provider answered with an error, or (Google) with no answer. `message` follows spec 01
    /// §3.6 step 6, e.g. `429 (insufficient_quota): You exceeded your current quota…`. For Google,
    /// a 400 with `API_KEY_INVALID` is reported as status 401; a blocked prompt as
    /// `status: nil, apiCode: <reason>, message: "Google returned no answer (<reason>)"`.
    case api(provider: ProviderID, status: Int?, apiCode: String?, message: String)
    /// No HTTP response: offline, DNS, refused connection, timeout (`URLError`).
    case network(provider: ProviderID, message: String)
    /// The response had no text.
    case emptyAnswer(ProviderID)

    var provider: ProviderID? {
        switch self {
        case .noAPIKey(let provider), .emptyAnswer(let provider): provider
        case .api(let provider, _, _, _), .network(let provider, _): provider
        case .canceled: nil
        }
    }

    var status: Int? {
        if case .api(_, let status, _, _) = self { return status }
        return nil
    }

    var apiCode: String? {
        if case .api(_, _, let apiCode, _) = self { return apiCode }
        return nil
    }

    /// Full message for dialogs ("Details") and logs. Never contains a key.
    var message: String {
        switch self {
        case .noAPIKey(let provider):
            "No \(provider.shortName) API key — add one in Settings → General"
        case .canceled:
            "Canceled"
        case .api(_, _, _, let message), .network(_, let message):
            message
        case .emptyAnswer(let provider):
            "\(provider.shortName) returned an empty answer"
        }
    }

    /// `isKeyError`: no key, or the key was rejected (401). The UI offers "Settings".
    var isKeyError: Bool {
        if case .noAPIKey = self { return true }
        return status == 401
    }

    /// `isModelError`: 404, or the provider says the model doesn't exist. The UI offers "Settings".
    var isModelError: Bool {
        if status == 404 { return true }
        return matches(#"model_not_found|not_found_error|model not exist|model .*not (found|supported)"#)
    }

    /// `shortErrorText`: the indicator label. Spec 01 §3.6 (the osascript permission rules 7–8 are
    /// not LLM errors any more; the action flow reports Accessibility problems itself).
    var shortText: String {
        let name = (provider ?? .default).shortName
        switch self {
        case .noAPIKey:
            return "Add your \(name) API key"
        case .canceled:
            return "Canceled"
        case .network:
            return "No connection to \(name)"
        case .api, .emptyAnswer:
            break
        }
        if status == 401 { return "API key rejected" }
        if status == 402 || matches("insufficient_quota|insufficient balance|credit balance") {
            return "\(name): out of credit"
        }
        if status == 429 { return "Too many requests — try again" }
        if isModelError { return "Model not available" }
        if status == 529 || status == 503 { return "\(name) is overloaded — try again" }
        return "Request failed"
    }

    /// Case-insensitive regex over "`apiCode` `message`" (apiCode omitted when nil).
    private func matches(_ pattern: String) -> Bool {
        let haystack = [apiCode, message].compactMap { $0 }.joined(separator: " ")
        return haystack.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

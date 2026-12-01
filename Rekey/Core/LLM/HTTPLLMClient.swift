import Foundation
import os

/// `LLMClient` over `URLSession`. Spec 01 §3. Keys travel only in request headers and are never logged.
struct HTTPLLMClient: LLMClient {
    static let systemPrompt = "You are a helpful assistant."
    static let anthropicMaxTokens = 8192
    static let anthropicVersion = "2023-06-01"
    static let completeTimeout: TimeInterval = 60
    static let listTimeout: TimeInterval = 15

    private let session: URLSession
    private static let log = Logger.rekey("llm")

    init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: - LLMClient

    func complete(prompt: String, provider: ProviderID, model: String, apiKey: String) async throws(LLMError) -> String {
        guard !apiKey.isEmpty else { throw .noAPIKey(provider) }
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = trimmed.isEmpty ? provider.defaultModel : trimmed

        let request = LLMRequestBuilder.completion(prompt: prompt, provider: provider, model: model, apiKey: apiKey)
        let json = try await send(request, provider: provider)
        let text = try LLMResponseParser.answer(from: json, provider: provider)
        guard !text.isEmpty else { throw .emptyAnswer(provider) }
        return text
    }

    func listModels(provider: ProviderID, apiKey: String) async throws(LLMError) -> [String] {
        guard !apiKey.isEmpty else { throw .noAPIKey(provider) }
        let request = LLMRequestBuilder.modelList(provider: provider, apiKey: apiKey)
        let json = try await send(request, provider: provider)
        return try LLMResponseParser.models(from: json, provider: provider)
    }

    // MARK: - Transport

    private func send(_ request: URLRequest, provider: ProviderID) async throws(LLMError) -> Any {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw Self.map(transportError: error, provider: provider)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = try? JSONSerialization.jsonObject(with: data)
        guard (200..<300).contains(status) else {
            let error = LLMErrorMapper.apiError(provider: provider, status: status, json: json)
            Self.log.error("\(provider.rawValue, privacy: .public) request failed: \(error.message, privacy: .public)")
            throw error
        }
        return json ?? NSNull()
    }

    private static func map(transportError error: Error, provider: ProviderID) -> LLMError {
        if error is CancellationError || Task.isCancelled { return .canceled }
        if let urlError = error as? URLError {
            if urlError.code == .cancelled { return .canceled }
            return .network(provider: provider, message: urlError.localizedDescription)
        }
        return .network(provider: provider, message: error.localizedDescription)
    }
}

// MARK: - Request building

enum LLMRequestBuilder {
    static func completion(prompt: String, provider: ProviderID, model: String, apiKey: String) -> URLRequest {
        let system = HTTPLLMClient.systemPrompt
        let url: URL
        var headers: [String: String]
        var body: [String: Any]

        switch provider {
        case .openai, .deepseek:
            let base = provider == .openai ? "https://api.openai.com/v1" : "https://api.deepseek.com"
            url = URL(string: base + "/chat/completions")!
            headers = ["Authorization": "Bearer \(apiKey)"]
            body = [
                "model": model,
                "messages": [
                    ["role": "system", "content": system],
                    ["role": "user", "content": prompt],
                ],
            ]
            if provider == .deepseek { body["thinking"] = ["type": "disabled"] }
        case .anthropic:
            url = URL(string: "https://api.anthropic.com/v1/messages")!
            headers = anthropicHeaders(apiKey)
            body = [
                "model": model,
                "max_tokens": HTTPLLMClient.anthropicMaxTokens,
                "system": system,
                "messages": [["role": "user", "content": prompt]],
            ]
        case .google:
            var id = model
            if id.hasPrefix("models/") { id.removeFirst("models/".count) }
            // encodeURIComponent keeps only A-Z a-z 0-9 - _ . ! ~ * ' ( )
            var allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
            allowed.insert(charactersIn: "-_.!~*'()")
            let encoded = id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id
            url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(encoded):generateContent")!
            headers = ["x-goog-api-key": apiKey]
            body = [
                "systemInstruction": ["parts": [["text": system]]],
                "contents": [["role": "user", "parts": [["text": prompt]]]],
            ]
        }

        var request = URLRequest(url: url, timeoutInterval: HTTPLLMClient.completeTimeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return request
    }

    static func modelList(provider: ProviderID, apiKey: String) -> URLRequest {
        let url: URL
        let headers: [String: String]
        switch provider {
        case .openai:
            url = URL(string: "https://api.openai.com/v1/models")!
            headers = ["Authorization": "Bearer \(apiKey)"]
        case .anthropic:
            url = URL(string: "https://api.anthropic.com/v1/models?limit=100")!
            headers = anthropicHeaders(apiKey)
        case .google:
            url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1000")!
            headers = ["x-goog-api-key": apiKey]
        case .deepseek:
            url = URL(string: "https://api.deepseek.com/models")!
            headers = ["Authorization": "Bearer \(apiKey)"]
        }
        var request = URLRequest(url: url, timeoutInterval: HTTPLLMClient.listTimeout)
        request.httpMethod = "GET"
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        return request
    }

    private static func anthropicHeaders(_ apiKey: String) -> [String: String] {
        ["x-api-key": apiKey, "anthropic-version": HTTPLLMClient.anthropicVersion]
    }
}

// MARK: - Response parsing

enum LLMResponseParser {
    /// The answer text (possibly empty). Throws for a Google blocked prompt.
    static func answer(from json: Any, provider: ProviderID) throws(LLMError) -> String {
        let root = json as? [String: Any] ?? [:]
        switch provider {
        case .openai, .deepseek:
            let choices = root["choices"] as? [[String: Any]]
            let message = choices?.first?["message"] as? [String: Any]
            return message?["content"] as? String ?? ""
        case .anthropic:
            let blocks = root["content"] as? [[String: Any]] ?? []
            return blocks
                .filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }
                .joined()
        case .google:
            let candidate = (root["candidates"] as? [[String: Any]])?.first
            let content = candidate?["content"] as? [String: Any]
            let parts = content?["parts"] as? [[String: Any]] ?? []
            let text = parts
                .filter { ($0["thought"] as? Bool) != true }
                .compactMap { $0["text"] as? String }
                .joined()
            if text.isEmpty {
                let feedback = root["promptFeedback"] as? [String: Any]
                let blocked = feedback?["blockReason"] as? String
                let finish = candidate?["finishReason"] as? String
                let reason = (blocked?.isEmpty == false) ? blocked : finish
                if let reason, !reason.isEmpty, reason != "STOP" {
                    throw .api(provider: provider, status: nil, apiCode: reason,
                               message: "Google returned no answer (\(reason))")
                }
            }
            return text
        }
    }

    /// Filtered and ordered model ids. Spec 01 §3.7.
    static func models(from json: Any, provider: ProviderID) throws(LLMError) -> [String] {
        let root = json as? [String: Any]
        switch provider {
        case .openai:
            return try dataIDs(root, provider)
                .filter { matches($0, #"^(gpt-|o\d|chatgpt-)"#) }
                .filter { !matches($0, #"(audio|realtime|tts|transcribe|image|search|embedding|moderation|instruct|codex|-\d{4}-\d{2}-\d{2}$)"#) }
                .sortedByUTF16()
        case .anthropic:
            return try dataIDs(root, provider)
        case .deepseek:
            return try dataIDs(root, provider).sortedByUTF16()
        case .google:
            let models = root?["models"] as? [[String: Any]] ?? []
            return models
                .filter { ($0["supportedGenerationMethods"] as? [String] ?? []).contains("generateContent") }
                .compactMap { $0["name"] as? String }
                .map { $0.hasPrefix("models/") ? String($0.dropFirst("models/".count)) : $0 }
                .filter { matches($0, #"^gemini-"#) }
                .filter { !matches($0, #"(embedding|image|tts|audio|live|computer-use|robotics)"#) }
                .sortedByUTF16()
        }
    }

    private static func dataIDs(_ root: [String: Any]?, _ provider: ProviderID) throws(LLMError) -> [String] {
        guard let data = root?["data"] as? [[String: Any]] else {
            throw .api(provider: provider, status: nil, apiCode: nil, message: "Unexpected model list response")
        }
        return data.compactMap { $0["id"] as? String }
    }

    private static func matches(_ string: String, _ pattern: String) -> Bool {
        string.range(of: pattern, options: .regularExpression) != nil
    }
}

private extension Array where Element == String {
    /// JS default sort order (UTF-16 code units).
    func sortedByUTF16() -> [String] {
        sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }
    }
}

// MARK: - Error mapping

enum LLMErrorMapper {
    /// Spec 01 §3.6 steps 2-7 for a non-2xx response.
    static func apiError(provider: ProviderID, status: Int, json: Any?) -> LLMError {
        let apiError = (json as? [String: Any])?["error"] as? [String: Any]
        var status = status

        var apiCode: String?
        if let apiError {
            if let code = apiError["code"] as? String, !code.isEmpty {
                apiCode = code
            } else if let type = apiError["type"] as? String, !type.isEmpty {
                apiCode = type
            } else if let state = apiError["status"] as? String, !state.isEmpty {
                apiCode = state
            }
            let details = apiError["details"] as? [[String: Any]] ?? []
            if details.contains(where: { $0["reason"] as? String == "API_KEY_INVALID" }) {
                status = 401
            }
        }

        let generic = "Request failed with status code \(status)"
        let message: String
        if let apiError {
            let text = (apiError["message"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? generic
            message = "\(status)\(apiCode.map { " (\($0))" } ?? ""): \(text)"
        } else {
            message = generic
        }
        return .api(provider: provider, status: status, apiCode: apiCode, message: message)
    }
}

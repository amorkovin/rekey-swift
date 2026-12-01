import Foundation
import Testing

private func bodyJSON(_ request: URLRequest) -> [String: Any] {
    guard let data = request.httpBody,
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
    return object
}

private func complete(
    _ provider: ProviderID, model: String = "m1", key: String = "KEY", reply: MockURLProtocol.Reply
) async -> Result<String, LLMError> {
    await complete(with: HTTPLLMClient(session: MockURLProtocol.session(reply: reply)), provider, model: model, key: key)
}

private func complete(
    with client: HTTPLLMClient, _ provider: ProviderID, model: String = "m1", key: String = "KEY"
) async -> Result<String, LLMError> {
    do {
        return .success(try await client.complete(prompt: "Hi", provider: provider, model: model, apiKey: key))
    } catch {
        return .failure(error)
    }
}

private func list(_ provider: ProviderID, key: String = "KEY", reply: MockURLProtocol.Reply) async -> Result<[String], LLMError> {
    let client = HTTPLLMClient(session: MockURLProtocol.session(reply: reply))
    do {
        return .success(try await client.listModels(provider: provider, apiKey: key))
    } catch {
        return .failure(error)
    }
}

private let openAIOK = MockURLProtocol.Reply.json(["choices": [["message": ["content": "  Hello \n"]]]])

/// One parent suite: the mock URLProtocol handler is global, so everything using it runs serially.
@Suite(.serialized)
struct LLMClientTests {
    struct LLMCompleteRequestTests {
        @Test func openAIRequest() async throws {
            let result = await complete(.openai, model: " gpt-x ", reply: openAIOK)
            #expect(try result.get() == "  Hello \n")  // not trimmed
            let request = try #require(MockURLProtocol.requests.first)
            #expect(request.url?.absoluteString == "https://api.openai.com/v1/chat/completions")
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer KEY")
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
            #expect(request.timeoutInterval == 60)
            let body = bodyJSON(request)
            #expect(body["model"] as? String == "gpt-x")
            #expect(body["thinking"] == nil)
            let messages = try #require(body["messages"] as? [[String: String]])
            #expect(messages == [["role": "system", "content": "You are a helpful assistant."],
                                 ["role": "user", "content": "Hi"]])
        }

        @Test func blankModelUsesDefault() async throws {
            _ = await complete(.openai, model: "  ", reply: openAIOK)
            let body = bodyJSON(try #require(MockURLProtocol.requests.first))
            #expect(body["model"] as? String == ProviderID.openai.defaultModel)
        }

        @Test func deepSeekRequest() async throws {
            let result = await complete(.deepseek, reply: openAIOK)
            #expect(try result.get() == "  Hello \n")
            let request = try #require(MockURLProtocol.requests.first)
            #expect(request.url?.absoluteString == "https://api.deepseek.com/chat/completions")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer KEY")
            let body = bodyJSON(request)
            #expect((body["thinking"] as? [String: String]) == ["type": "disabled"])
            #expect(body["messages"] != nil)
        }

        @Test func anthropicRequestAndParsing() async throws {
            let reply = MockURLProtocol.Reply.json(["content": [
                ["type": "thinking", "text": "no"], ["type": "text", "text": "Foo"], ["type": "text", "text": "Bar"],
            ]])
            let result = await complete(.anthropic, reply: reply)
            #expect(try result.get() == "FooBar")
            let request = try #require(MockURLProtocol.requests.first)
            #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "x-api-key") == "KEY")
            #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            let body = bodyJSON(request)
            #expect(body["model"] as? String == "m1")
            #expect(body["max_tokens"] as? Int == 8192)
            #expect(body["system"] as? String == "You are a helpful assistant.")
            let messages = try #require(body["messages"] as? [[String: String]])
            #expect(messages == [["role": "user", "content": "Hi"]])
        }

        @Test func googleRequestAndParsing() async throws {
            let reply = MockURLProtocol.Reply.json(["candidates": [["content": ["parts": [
                ["text": "hidden", "thought": true], ["text": "A"], ["text": "B"],
            ]]]]])
            let result = await complete(.google, model: "models/gemini 2/x", reply: reply)
            #expect(try result.get() == "AB")
            let request = try #require(MockURLProtocol.requests.first)
            #expect(request.url?.absoluteString
                == "https://generativelanguage.googleapis.com/v1beta/models/gemini%202%2Fx:generateContent")
            #expect(request.url?.query == nil)  // the key is not in the URL
            #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "KEY")
            let body = bodyJSON(request)
            let system = body["systemInstruction"] as? [String: [[String: String]]]
            #expect(system?["parts"] == [["text": "You are a helpful assistant."]])
            let contents = try #require(body["contents"] as? [[String: Any]])
            #expect(contents.first?["role"] as? String == "user")
            let parts = contents.first?["parts"] as? [[String: String]]
            #expect(parts == [["text": "Hi"]])
        }

        @Test func emptyKeyThrowsWithoutRequest() async {
            for provider in ProviderID.allCases {
                let result = await complete(provider, key: "", reply: openAIOK)
                #expect(result == .failure(.noAPIKey(provider)))
            }
            #expect(MockURLProtocol.requests.isEmpty)
            let listed = await list(.openai, key: "", reply: openAIOK)
            #expect(listed == .failure(.noAPIKey(.openai)))
            #expect(MockURLProtocol.requests.isEmpty)
        }
    }

    struct LLMCompleteResultTests {
        @Test func emptyAnswers() async {
            let empties: [(ProviderID, Any)] = [
                (.openai, ["choices": [["message": ["content": ""]]]]),
                (.deepseek, ["choices": []]),
                (.anthropic, ["content": [["type": "text", "text": ""]]]),
                (.google, ["candidates": [["finishReason": "STOP"]]]),
            ]
            for (provider, json) in empties {
                let result = await complete(provider, reply: .json(json))
                #expect(result == .failure(.emptyAnswer(provider)), "\(provider)")
            }
        }

        @Test func googleBlockedPrompt() async {
            let blocked = await complete(.google, reply: .json(["promptFeedback": ["blockReason": "SAFETY"]]))
            #expect(blocked == .failure(.api(provider: .google, status: nil, apiCode: "SAFETY",
                                             message: "Google returned no answer (SAFETY)")))
            let finish = await complete(.google, reply: .json(["candidates": [["finishReason": "MAX_TOKENS"]]]))
            #expect(finish == .failure(.api(provider: .google, status: nil, apiCode: "MAX_TOKENS",
                                            message: "Google returned no answer (MAX_TOKENS)")))
        }

        @Test func openAIInsufficientQuota() async {
            let body: [String: Any] = ["error": ["message": "You exceeded your current quota.",
                                                 "type": "insufficient_quota", "code": "insufficient_quota"]]
            let result = await complete(.openai, reply: .json(body, status: 429))
            #expect(result == .failure(.api(provider: .openai, status: 429, apiCode: "insufficient_quota",
                                            message: "429 (insufficient_quota): You exceeded your current quota.")))
            if case .failure(let error) = result {
                #expect(error.shortText == "OpenAI: out of credit")
            }
        }

        @Test func unauthorized() async {
            let body: [String: Any] = ["error": ["message": "Incorrect API key", "type": "invalid_request_error",
                                                 "code": "invalid_api_key"]]
            let result = await complete(.openai, reply: .json(body, status: 401))
            guard case .failure(let error) = result else { Issue.record("expected failure"); return }
            #expect(error.status == 401)
            #expect(error.apiCode == "invalid_api_key")
            #expect(error.isKeyError)
            #expect(!error.message.contains("KEY"))
        }

        @Test func deepSeekPaymentRequired() async {
            let body: [String: Any] = ["error": ["message": "Insufficient Balance", "type": "unknown_error", "code": "invalid_request_error"]]
            let result = await complete(.deepseek, reply: .json(body, status: 402))
            guard case .failure(let error) = result else { Issue.record("expected failure"); return }
            #expect(error.status == 402)
            #expect(error.message == "402 (invalid_request_error): Insufficient Balance")
            #expect(error.shortText == "DeepSeek: out of credit")
        }

        @Test func anthropicModelNotFound() async {
            let body: [String: Any] = ["type": "error", "error": ["type": "not_found_error", "message": "model: nope"]]
            let result = await complete(.anthropic, reply: .json(body, status: 404))
            #expect(result == .failure(.api(provider: .anthropic, status: 404, apiCode: "not_found_error",
                                            message: "404 (not_found_error): model: nope")))
            if case .failure(let error) = result {
                #expect(error.isModelError)
                #expect(error.shortText == "Model not available")
            }
        }

        @Test func anthropicOverloaded() async {
            let body: [String: Any] = ["error": ["type": "overloaded_error", "message": "Overloaded"]]
            let result = await complete(.anthropic, reply: .json(body, status: 529))
            guard case .failure(let error) = result else { Issue.record("expected failure"); return }
            #expect(error.status == 529)
            #expect(error.apiCode == "overloaded_error")
            #expect(error.shortText == "Anthropic is overloaded — try again")
        }

        @Test func rateLimited() async {
            let body: [String: Any] = ["error": ["message": "Slow down", "type": "requests", "code": "rate_limit_exceeded"]]
            let result = await complete(.openai, reply: .json(body, status: 429))
            guard case .failure(let error) = result else { Issue.record("expected failure"); return }
            #expect(error.apiCode == "rate_limit_exceeded")
            #expect(error.shortText == "Too many requests — try again")
        }

        @Test func serviceUnavailableWithHTMLBody() async {
            let result = await complete(.deepseek, reply: .raw("<html>Bad gateway</html>", status: 503))
            #expect(result == .failure(.api(provider: .deepseek, status: 503, apiCode: nil,
                                            message: "Request failed with status code 503")))
        }

        @Test func googleAPIKeyInvalidBecomes401() async {
            let body: [String: Any] = ["error": [
                "code": 400, "message": "API key not valid.", "status": "INVALID_ARGUMENT",
                "details": [["@type": "type.googleapis.com/google.rpc.ErrorInfo", "reason": "API_KEY_INVALID"]],
            ]]
            let result = await complete(.google, reply: .json(body, status: 400))
            #expect(result == .failure(.api(provider: .google, status: 401, apiCode: "INVALID_ARGUMENT",
                                            message: "401 (INVALID_ARGUMENT): API key not valid.")))
            if case .failure(let error) = result { #expect(error.isKeyError) }
        }

        @Test func googleModelNotFound() async {
            let body: [String: Any] = ["error": ["code": 404, "message": "models/x is not found", "status": "NOT_FOUND"]]
            let result = await complete(.google, reply: .json(body, status: 404))
            guard case .failure(let error) = result else { Issue.record("expected failure"); return }
            #expect(error.apiCode == "NOT_FOUND")
            #expect(error.isModelError)
        }

        @Test func networkError() async {
            for code in [URLError.Code.notConnectedToInternet, .timedOut, .cannotFindHost] {
                let result = await complete(.anthropic, reply: .failure(code))
                guard case .failure(let error) = result, case .network(let provider, let message) = error else {
                    Issue.record("expected network error for \(code)"); continue
                }
                #expect(provider == .anthropic)
                #expect(!message.isEmpty)
                #expect(error.shortText == "No connection to Anthropic")
            }
        }

        @Test func taskCancellationMapsToCanceled() async {
            var reply = MockURLProtocol.Reply.json(["choices": [["message": ["content": "late"]]]])
            reply.delay = 5
            let client = HTTPLLMClient(session: MockURLProtocol.session(reply: reply))
            let task = Task { await complete(with: client, .openai) }
            try? await Task.sleep(for: .milliseconds(150))
            task.cancel()
            let result = await task.value
            #expect(result == .failure(.canceled))
        }

        @Test func cancelledURLErrorMapsToCanceled() async {
            let result = await complete(.openai, reply: .failure(.cancelled))
            #expect(result == .failure(.canceled))
        }
    }

    struct LLMListModelsTests {
        @Test func openAIFilteredAndSorted() async throws {
            let ids = ["whisper-1", "gpt-4o", "gpt-4o-2024-08-06", "text-embedding-3-small", "o3-mini", "gpt-4o-audio-preview",
                       "chatgpt-4o-latest", "gpt-4.1", "gpt-image-1", "gpt-4o-mini-tts", "o1", "gpt-5-codex", "dall-e-3",
                       "gpt-4o-search-preview", "gpt-3.5-turbo-instruct", "gpt-4o-realtime-preview", "omni-moderation-latest"]
            let result = await list(.openai, reply: .json(["data": ids.map { ["id": $0] }]))
            #expect(try result.get() == ["chatgpt-4o-latest", "gpt-4.1", "gpt-4o", "o1", "o3-mini"])
            let request = try #require(MockURLProtocol.requests.first)
            #expect(request.url?.absoluteString == "https://api.openai.com/v1/models")
            #expect(request.httpMethod == "GET")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer KEY")
            #expect(request.timeoutInterval == 15)
        }

        @Test func anthropicKeepsOrder() async throws {
            let result = await list(.anthropic, reply: .json(["data": [["id": "claude-z"], ["id": "claude-a"]]]))
            #expect(try result.get() == ["claude-z", "claude-a"])
            let request = try #require(MockURLProtocol.requests.first)
            #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/models?limit=100")
            #expect(request.value(forHTTPHeaderField: "x-api-key") == "KEY")
            #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
            #expect(request.timeoutInterval == 15)
        }

        @Test func googleFilteredAndSorted() async throws {
            let gen = ["generateContent", "countTokens"]
            let models: [[String: Any]] = [
                ["name": "models/gemini-3.8-flash", "supportedGenerationMethods": gen],
                ["name": "models/gemini-3.5-flash-lite", "supportedGenerationMethods": gen],
                ["name": "models/gemini-embedding-001", "supportedGenerationMethods": gen],
                ["name": "models/gemini-live-x", "supportedGenerationMethods": gen],
                ["name": "models/gemini-image-x", "supportedGenerationMethods": gen],
                ["name": "models/gemini-old", "supportedGenerationMethods": ["embedContent"]],
                ["name": "models/gemma-3", "supportedGenerationMethods": gen],
                ["name": "models/imagen-4", "supportedGenerationMethods": ["predict"]],
            ]
            let result = await list(.google, reply: .json(["models": models]))
            #expect(try result.get() == ["gemini-3.5-flash-lite", "gemini-3.8-flash"])
            let request = try #require(MockURLProtocol.requests.first)
            #expect(request.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1000")
            #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "KEY")
        }

        @Test func googleMissingModelsIsEmpty() async throws {
            let result = await list(.google, reply: .json([String: Any]()))
            #expect(try result.get().isEmpty)
        }

        @Test func deepSeekSorted() async throws {
            let result = await list(.deepseek, reply: .json(["data": [["id": "deepseek-v4-pro"], ["id": "deepseek-flash"]]]))
            #expect(try result.get() == ["deepseek-flash", "deepseek-v4-pro"])
            let request = try #require(MockURLProtocol.requests.first)
            #expect(request.url?.absoluteString == "https://api.deepseek.com/models")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer KEY")
        }

        @Test func listModelsErrors() async {
            let body: [String: Any] = ["error": ["type": "authentication_error", "message": "invalid x-api-key"]]
            let rejected = await list(.anthropic, reply: .json(body, status: 401))
            #expect(rejected == .failure(.api(provider: .anthropic, status: 401, apiCode: "authentication_error",
                                              message: "401 (authentication_error): invalid x-api-key")))
            let offline = await list(.openai, reply: .failure(.notConnectedToInternet))
            if case .failure(.network(.openai, _)) = offline {} else { Issue.record("expected network error") }
        }
    }
}

struct LLMErrorPredicateTests {
    private func api(_ status: Int?, _ code: String? = nil, _ message: String = "boom",
                     _ provider: ProviderID = .openai) -> LLMError {
        .api(provider: provider, status: status, apiCode: code, message: message)
    }

    @Test func shortText() {
        #expect(LLMError.noAPIKey(.anthropic).shortText == "Add your Anthropic API key")
        #expect(LLMError.canceled.shortText == "Canceled")
        #expect(LLMError.network(provider: .google, message: "x").shortText == "No connection to Google")
        #expect(api(401).shortText == "API key rejected")
        #expect(api(429, "insufficient_quota", "quota").shortText == "OpenAI: out of credit")
        #expect(api(402).shortText == "OpenAI: out of credit")
        #expect(api(400, nil, "Your credit balance is too low", .anthropic).shortText == "Anthropic: out of credit")
        #expect(api(429, "rate_limit_exceeded").shortText == "Too many requests — try again")
        #expect(api(404).shortText == "Model not available")
        #expect(api(400, "model_not_found").shortText == "Model not available")
        #expect(api(503).shortText == "OpenAI is overloaded — try again")
        #expect(api(529, nil, "x", .anthropic).shortText == "Anthropic is overloaded — try again")
        #expect(api(500).shortText == "Request failed")
        #expect(LLMError.emptyAnswer(.openai).shortText == "Request failed")
    }

    @Test func isKeyError() {
        #expect(LLMError.noAPIKey(.openai).isKeyError)
        #expect(api(401).isKeyError)
        #expect(!api(403).isKeyError)
        #expect(!LLMError.canceled.isKeyError)
        #expect(!LLMError.network(provider: .openai, message: "x").isKeyError)
    }

    @Test func isModelError() {
        #expect(api(404).isModelError)
        #expect(api(400, "model_not_found").isModelError)
        #expect(api(400, nil, "The model `x` does not exist").isModelError == false)
        #expect(api(400, nil, "model x is not supported").isModelError)
        #expect(api(404, "not_found_error", "model: x", .anthropic).isModelError)
        #expect(!api(500).isModelError)
        #expect(!LLMError.noAPIKey(.openai).isModelError)
    }

    @Test func messages() {
        #expect(LLMError.noAPIKey(.anthropic).message == "No Anthropic API key — add one in Settings → General")
        #expect(LLMError.emptyAnswer(.google).message == "Google returned an empty answer")
    }
}

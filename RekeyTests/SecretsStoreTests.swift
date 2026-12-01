import Foundation
import Testing

/// Uses a unique test service name and removes its items afterwards; never touches Rekey's real items.
@MainActor
struct SecretsStoreTests {
    private func makeStore() -> KeychainSecretsStore {
        KeychainSecretsStore(service: "com.andreymorkovin.rekey.tests.\(UUID().uuidString)")
    }

    private func cleanup(_ store: KeychainSecretsStore) {
        for provider in ProviderID.allCases { try? store.deleteAPIKey(for: provider) }
    }

    @Test func storesReadsAndHints() throws {
        let store = makeStore(); defer { cleanup(store) }
        #expect(try store.apiKey(for: .openai) == nil)
        #expect(store.hint(for: .openai) == .none)

        try store.setAPIKey("  sk-test-abcd1234\n", for: .openai)
        #expect(try store.apiKey(for: .openai) == "sk-test-abcd1234")
        #expect(store.hint(for: .openai) == KeyHint(hasKey: true, last4: "1234"))
        #expect(store.hint(for: .anthropic) == .none)
    }

    @Test func replacesExistingKey() throws {
        let store = makeStore(); defer { cleanup(store) }
        try store.setAPIKey("first-key-0001", for: .google)
        try store.setAPIKey("second-key-0002", for: .google)
        #expect(try store.apiKey(for: .google) == "second-key-0002")
    }

    @Test func providersAreIndependent() throws {
        let store = makeStore(); defer { cleanup(store) }
        try store.setAPIKey("aaaa", for: .anthropic)
        try store.setAPIKey("bbbb", for: .deepseek)
        try store.deleteAPIKey(for: .anthropic)
        #expect(try store.apiKey(for: .anthropic) == nil)
        #expect(try store.apiKey(for: .deepseek) == "bbbb")
    }

    @Test func blankKeyDeletesAndDeleteIsIdempotent() throws {
        let store = makeStore(); defer { cleanup(store) }
        try store.setAPIKey("some-key-9999", for: .openai)
        try store.setAPIKey("   ", for: .openai)
        #expect(try store.apiKey(for: .openai) == nil)
        try store.deleteAPIKey(for: .openai)
    }

    @Test func differentServicesDoNotShareItems() throws {
        let a = makeStore(), b = makeStore()
        defer { cleanup(a); cleanup(b) }
        try a.setAPIKey("only-in-a", for: .openai)
        #expect(try b.apiKey(for: .openai) == nil)
    }
}

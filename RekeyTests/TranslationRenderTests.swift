import AppKit
import SwiftUI
import Testing

/// Renders the translation window content off screen to PNGs for visual review. Opt-in (no window is shown):
/// `TEST_RUNNER_REKEY_RENDER_DIR=/some/dir scripts/test.sh -only-testing:RekeyTests/TranslationRenderTests`
@MainActor
struct TranslationRenderTests {
    private struct Reply: LLMClient {
        var result: Result<String, LLMError>?  // nil: never answers (stays "Translating…")

        func complete(prompt: String, provider: ProviderID, model: String, apiKey: String) async throws(LLMError) -> String {
            guard let result else {
                try? await Task.sleep(for: .seconds(3600))
                throw .canceled
            }
            if prompt.hasPrefix("Name the language") { return "German" }
            return try result.get()
        }

        func listModels(provider: ProviderID, apiKey: String) async throws(LLMError) -> [String] { [] }
    }

    nonisolated private static let renderDir = ProcessInfo.processInfo.environment["REKEY_RENDER_DIR"]

    @Test(.enabled(if: renderDir != nil))
    func renderStates() async throws {
        let dir = try #require(Self.renderDir)
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let source = "Guten Morgen! Wie geht es Ihnen heute? Ich hoffe, Sie haben gut geschlafen."
        let translation = "Good morning! How are you today? I hope you slept well."
        let quota = LLMError.api(
            provider: .openai, status: 429, apiCode: nil,
            message: "429 (insufficient_quota): You exceeded your current quota"
        )

        let states: [(String, Reply, Bool, String?)] = [
            ("empty", Reply(result: .success("")), false, nil),
            ("translating", Reply(result: nil), true, "KEY"),
            ("result", Reply(result: .success(translation)), true, "KEY"),
            ("error-nokey", Reply(result: .success("")), true, nil),
            ("error-failed", Reply(result: .failure(quota)), true, "KEY"),
            ("nolanguages", Reply(result: .success("")), false, nil),
        ]
        for (name, reply, translate, key) in states {
            var settings = AppSettings.defaults()
            if name == "nolanguages" { settings.translator.languages = [] }
            let secrets = InMemorySecretsStore()
            if let key { try secrets.setAPIKey(key, for: .openai) }
            let model = TranslationViewModel(
                llm: reply, settings: InMemorySettingsStore(settings: settings), secrets: secrets,
                speech: NoSpeech(), clipboard: NoClipboard()
            )
            if name != "empty", name != "nolanguages" { model.source = source }
            if translate {
                model.translate()
                if name != "translating" {
                    await model.translateTask?.value
                    await model.detectTask?.value
                }
            }
            if name == "result" { model.copy() }
            for dark in [false, true] {
                try render(model, dark: dark, to: "\(dir)/\(name)-\(dark ? "dark" : "light").png")
            }
        }
    }

    private func render(_ model: TranslationViewModel, dark: Bool, to path: String) throws {
        let size = NSSize(width: 640, height: 560)
        let hosting = NSHostingView(rootView: TranslationView(model: model))
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        // An ordered-out window (never shown) gives AppKit views a home so they lay out and draw.
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = hosting.appearance
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        hosting.layoutSubtreeIfNeeded()
        let rep = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: path))
    }
}

@MainActor
private final class NoSpeech: SpeechSpeaking {
    var speakingTag: SpeechTag?
    func speak(_ text: String, tag: SpeechTag) {}
    func stop() {}
    func observe(_ handler: @escaping @MainActor (SpeechTag?) -> Void) -> ObservationToken { ObservationToken {} }
}

@MainActor
private final class NoClipboard: ClipboardManaging {
    var changeCount: Int { 0 }
    func snapshot() -> ClipboardSnapshot { ClipboardSnapshot(items: [], changeCount: 0) }
    func restore(_ snapshot: ClipboardSnapshot) {}
    func clear() -> Int { 0 }
    func readText() -> String? { nil }
    func writeText(_ text: String, transient: Bool) -> Int { 0 }
    func waitForChange(from baseline: Int, timeout: Duration) async -> Bool { false }
}

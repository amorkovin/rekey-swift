import AppKit
import SwiftUI
import Testing

/// Renders the README screenshots off screen (no window is shown): 2x PNGs, light and dark, with a drawn
/// window frame (rounded corners, traffic lights, shadow) like a real macOS window.
/// Opt-in: runs only when `REKEY_RENDER_DIR` is set, e.g.
/// `TEST_RUNNER_REKEY_RENDER_DIR=docs/screenshots scripts/test.sh -only-testing:RekeyTests/ReadmeScreenshotTests`.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["REKEY_RENDER_DIR"] != nil))
struct ReadmeScreenshotTests {
    private let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["REKEY_RENDER_DIR"] ?? "/tmp")

    // MARK: Sample data (fake keys on purpose)

    private static let customPrompt = """
        Проверь текст, который я тебе передал. Посмотри, есть ли ошибки и напиши, какие ошибки ты обнаружил или напиши, если ошибок нет. А также напиши, если принято данную фразу на английском писать как-то по другому, предложи более правильный вариант.

        Текст для проверки:
        %text%
        """

    private static let customResult = """
        Нашёл две ошибки:

        1. «I am agree» → «I agree». Agree — глагол, am перед ним не нужен.
        2. «lets» → «let's» (сокращение от let us), нужен апостроф.

        Исправленный вариант:
        I agree with you, let's discuss it tomorrow.

        Так звучит естественнее:
        Agreed — let's talk it over tomorrow.
        """

    private static let explainResult = """
        Debouncing delays a function until the user has stopped triggering it for a set time. If events keep arriving, the timer restarts, so the function runs once after the last event instead of on every one.

        A common use is a search box: wait until the person stops typing, then send a single request.
        """

    private func harness(provider: ProviderID, extraActions: [Action] = []) -> SettingsHarness {
        var settings = AppSettings.defaults()
        settings.general.provider = provider
        settings.actions += extraActions
        let h = SettingsHarness(settings: settings, keys: [
            .openai: "sk-proj-EXAMPLE-FAKE-KEY-0000", .anthropic: "sk-ant-EXAMPLE-FAKE-KEY-0000",
        ])
        h.permissions.isAccessibilityTrusted = true
        h.llm.modelLists[.openai] = .success(["gpt-4.1", "gpt-4o", "gpt-4o-mini"])
        h.llm.modelLists[.anthropic] = .success(["claude-haiku-5-5", "claude-sonnet-5-5", "claude-opus-5-5"])
        return h
    }

    private func settingsRoot(_ h: SettingsHarness, tab: SettingsTab, select: UUID? = nil) async -> SettingsRootView {
        let controller = SettingsWindowController(services: h.services)
        controller.general.reload()
        controller.actions.reload()
        controller.translator.reload()
        if let select { controller.actions.select(select) }
        await controller.general.waitForKeyCheck()
        let state = SettingsWindowState()
        state.tab = tab
        return SettingsRootView(
            state: state, general: controller.general, actions: controller.actions,
            translator: controller.translator, hotkeyStatus: controller.hotkeyStatus,
            makeTryModel: { _ in fatalError() })
    }

    // MARK: Settings

    @Test func settingsPictures() async throws {
        let custom = Action(name: "Проверка правописания EN", shortcut: "Control+Alt+Shift+Command+E",
                            prompt: Self.customPrompt, mode: .window)
        let settingsSize = NSSize(width: 760, height: SettingsWindowController.defaultHeight)
        for dark in [false, true] {
            let anthropic = harness(provider: .anthropic)
            try render(await settingsRoot(anthropic, tab: .general), size: settingsSize, dark: dark, name: "providers")
            try render(await settingsRoot(anthropic, tab: .actions), size: settingsSize, dark: dark, name: "actions")

            let openai = harness(provider: .openai)
            try render(await settingsRoot(openai, tab: .general), size: settingsSize, dark: dark, name: "general")
            try render(await settingsRoot(openai, tab: .translator), size: settingsSize, dark: dark, name: "translator-settings")

            let withCustom = harness(provider: .anthropic, extraActions: [custom])
            try render(await settingsRoot(withCustom, tab: .actions, select: custom.id),
                       size: NSSize(width: 760, height: 560), dark: dark, name: "custom-action")
        }
    }

    // MARK: Result window

    @Test func resultPictures() throws {
        for dark in [false, true] {
            for (title, text, name) in [
                ("Проверка правописания EN", Self.customResult, "custom-result"),
                ("Explain", Self.explainResult, "result"),
            ] {
                let model = ResultViewModel()
                model.title = title
                model.text = text
                try render(ResultView(model: model), size: NSSize(width: 560, height: name == "result" ? 320 : 400),
                           dark: dark, name: name)
            }
        }
    }

    // MARK: Translation window

    private struct Reply: LLMClient {
        func complete(prompt: String, provider: ProviderID, model: String, apiKey: String) async throws(LLMError) -> String {
            prompt.hasPrefix("Name the language") ? "Russian" : "Hi! How are you? I hope you slept well."
        }
        func listModels(provider: ProviderID, apiKey: String) async throws(LLMError) -> [String] { [] }
    }

    @Test func translatePictures() async throws {
        let secrets = InMemorySecretsStore()
        try secrets.setAPIKey("sk-proj-EXAMPLE-FAKE-KEY-0000", for: .openai)
        let model = TranslationViewModel(
            llm: Reply(), settings: InMemorySettingsStore(settings: .defaults()), secrets: secrets,
            speech: ReadmeNoSpeech(), clipboard: ReadmeNoClipboard())
        model.source = "Привет! Как дела? Надеюсь, ты хорошо выспался."
        model.translate()
        await model.translateTask?.value
        await model.detectTask?.value
        for dark in [false, true] {
            try render(TranslationView(model: model), size: NSSize(width: 640, height: 480), dark: dark, name: "translate")
        }
    }

    // MARK: First run

    @Test func onboardingPictures() async throws {
        let icon = NSImage(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Rekey/Resources/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png"))
        let model = OnboardingViewModel(
            settings: InMemorySettingsStore(settings: .defaults()), secrets: InMemorySecretsStore(),
            llm: SettingsFakeLLM(), permissions: SettingsFakePermissions(),
            openURL: { _ in }, sleep: { _ in }, onFinish: {})
        for dark in [false, true] {
            try render(OnboardingView(model: model, icon: icon), size: OnboardingView.size, dark: dark, name: "onboarding-1")
        }
        await model.advance()
        for dark in [false, true] {
            try render(OnboardingView(model: model, icon: icon), size: OnboardingView.size, dark: dark, name: "onboarding-2")
        }
    }

    // MARK: Indicator pill and hero

    @Test func indicatorPictures() throws {
        let states: [(String, IndicatorState)] = [
            ("working", .working("Fix grammar")),
            ("replaced", .replaced),
            ("error", .error("Add your OpenAI API key", button: .settings)),
        ]
        for (name, state) in states {
            let host = NSHostingView(rootView: IndicatorView(state: state))
            try write(draw(host, size: host.fittingSize, dark: false), name: "indicator-\(name).png")
        }
    }

    @Test func heroPictures() throws {
        for dark in [false, true] {
            try render(HeroView(), size: NSSize(width: 860, height: 230), dark: dark, name: "hero", frame: false)
        }
    }

    // MARK: Rendering

    private func render<V: View>(_ view: V, size: NSSize, dark: Bool, name: String, frame: Bool = true) throws {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light))
        let content = try draw(host, size: size, dark: dark)
        let image = frame ? try windowFrame(around: content, dark: dark) : content
        try write(image, name: "\(name)-\(dark ? "dark" : "light").png")
    }

    /// Draws a view into a 2x bitmap. An ordered-out window (never shown) gives AppKit views a home.
    private func draw(_ host: NSView, size: NSSize, dark: Bool) throws -> NSBitmapImageRep {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.appearance = appearance
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        host.layoutSubtreeIfNeeded()
        let rep = try makeRep(size)
        appearance?.performAsCurrentDrawingAppearance { host.cacheDisplay(in: host.bounds, to: rep) }
        return rep
    }

    private func makeRep(_ size: NSSize) throws -> NSBitmapImageRep {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = size
        return rep
    }

    /// Rounded corners, hairline border, traffic lights and a soft shadow around a window's content.
    private func windowFrame(around content: NSBitmapImageRep, dark: Bool) throws -> NSBitmapImageRep {
        let margin: CGFloat = 36
        let size = content.size
        let rep = try makeRep(NSSize(width: size.width + 2 * margin, height: size.height + 2 * margin + 8))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let rect = NSRect(x: margin, y: margin + 8, width: size.width, height: size.height)
        let path = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(dark ? 0.6 : 0.28)
        shadow.shadowBlurRadius = 22
        shadow.shadowOffset = NSSize(width: 0, height: -10)
        shadow.set()
        NSColor.black.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        content.draw(in: rect)
        NSGraphicsContext.restoreGraphicsState()
        (dark ? NSColor.white.withAlphaComponent(0.18) : NSColor.black.withAlphaComponent(0.22)).setStroke()
        let border = NSBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0.25), xRadius: 10, yRadius: 10)
        border.lineWidth = 0.5
        border.stroke()
        for (index, color) in [(1.0, 0.37, 0.34), (1.0, 0.74, 0.18), (0.16, 0.79, 0.25)].enumerated() {
            NSColor(srgbRed: color.0, green: color.1, blue: color.2, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.minX + 14 + CGFloat(index) * 20, y: rect.maxY - 25, width: 12, height: 12)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private func write(_ rep: NSBitmapImageRep, name: String) throws {
        let data = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent(name))
    }
}

/// The README hero: a sentence with a typo, the real progress pill, then the corrected sentence.
private struct HeroView: View {
    var body: some View {
        HStack(spacing: 18) {
            card(selected: "i think we shuld meet tomorow and discus the plan", pill: .working("Fix grammar"))
            Image(systemName: "arrow.right").font(.system(size: 20, weight: .medium)).foregroundStyle(Tokens.Palette.text3)
            card(selected: nil, text: "I think we should meet tomorrow and discuss the plan.", pill: .replaced)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func card(selected: String?, text: String? = nil, pill: IndicatorState) -> some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Hi Anna,").foregroundStyle(Tokens.Palette.text3)
                if let selected {
                    Text(selected)
                        .padding(.horizontal, 3)
                        .background(Color.accentColor.opacity(0.35))
                        .foregroundStyle(Tokens.Palette.text)
                } else if let text {
                    Text(text).foregroundStyle(Tokens.Palette.text)
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 14))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(18)
            IndicatorView(state: pill).offset(x: 6, y: 6)
        }
        .frame(width: 380, height: 150)
        .background(RoundedRectangle(cornerRadius: 12).fill(Tokens.Palette.surface))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Tokens.Palette.borderStrong, lineWidth: 1))
    }
}

@MainActor
private final class ReadmeNoSpeech: SpeechSpeaking {
    var speakingTag: SpeechTag?
    func speak(_ text: String, tag: SpeechTag) {}
    func stop() {}
    func observe(_ handler: @escaping @MainActor (SpeechTag?) -> Void) -> ObservationToken { ObservationToken {} }
}

@MainActor
private final class ReadmeNoClipboard: ClipboardManaging {
    var changeCount: Int { 0 }
    func snapshot() -> ClipboardSnapshot { ClipboardSnapshot(items: [], changeCount: 0) }
    func restore(_ snapshot: ClipboardSnapshot) {}
    func clear() -> Int { 0 }
    func readText() -> String? { nil }
    func writeText(_ text: String, transient: Bool) -> Int { 0 }
    func waitForChange(from baseline: Int, timeout: Duration) async -> Bool { false }
}

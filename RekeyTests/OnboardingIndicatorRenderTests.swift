import AppKit
import SwiftUI
import Testing

/// Renders the onboarding window and the indicator pill off screen into 2x PNGs (no window is shown).
/// Opt-in: runs only when `REKEY_RENDER_DIR` is set, e.g.
/// `TEST_RUNNER_REKEY_RENDER_DIR=/tmp/out scripts/test.sh -only-testing:RekeyTests/OnboardingIndicatorRenderTests`.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["REKEY_RENDER_DIR"] != nil))
struct OnboardingIndicatorRenderTests {
    private let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["REKEY_RENDER_DIR"] ?? "/tmp")

    private var appIcon: NSImage? {
        let path = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Rekey/Resources/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png")
        return NSImage(contentsOf: path)
    }

    private func makeModel() -> OnboardingViewModel {
        OnboardingViewModel(
            settings: InMemorySettingsStore(settings: .defaults()), secrets: InMemorySecretsStore(),
            llm: SettingsFakeLLM(), permissions: SettingsFakePermissions(),
            openURL: { _ in }, sleep: { _ in }, onFinish: {}
        )
    }

    @Test func renderOnboarding() async throws {
        let model = makeModel()
        for dark in [false, true] {
            try render(OnboardingView(model: model, icon: appIcon), size: OnboardingView.size,
                       dark: dark, name: "onboarding-1")
        }
        await model.advance()
        try render(OnboardingView(model: model, icon: appIcon), size: OnboardingView.size,
                   dark: false, name: "onboarding-2")
    }

    @Test func renderIndicator() throws {
        let states: [(String, IndicatorState)] = [
            ("working", .working("Fix grammar")),
            ("replaced", .replaced),
            ("copied", .copied),
            ("empty", .empty),
            ("error", .error("Add your OpenAI API key", button: .settings)),
        ]
        for (name, state) in states {
            let host = NSHostingView(rootView: IndicatorView(state: state))
            try render(host, size: host.fittingSize, dark: false, name: "indicator-\(name)", opaque: false)
        }
    }

    private func render<V: View>(_ view: V, size: NSSize, dark: Bool, name: String) throws {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light))
        try render(host, size: size, dark: dark, name: name, opaque: true)
    }

    private func render(_ host: NSView, size: NSSize, dark: Bool, name: String, opaque: Bool) throws {
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        host.layoutSubtreeIfNeeded()
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = size
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            host.cacheDisplay(in: host.bounds, to: rep)
        }
        let data = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = opaque ? "\(name)-\(dark ? "dark" : "light").png" : "\(name).png"
        try data.write(to: directory.appendingPathComponent(file))
    }
}

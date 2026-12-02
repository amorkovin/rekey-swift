import AppKit
import SwiftUI
import Testing

/// Renders the Settings window's views off screen into PNGs for a visual check (no window is shown).
/// Opt-in: runs only when `REKEY_RENDER_DIR` is set, e.g.
/// `TEST_RUNNER_REKEY_RENDER_DIR=/tmp/out scripts/test.sh -only-testing:RekeyTests/SettingsRenderTests`.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["REKEY_RENDER_DIR"] != nil))
struct SettingsRenderTests {
    private let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["REKEY_RENDER_DIR"] ?? "/tmp")

    private func makeController() async -> (SettingsWindowController, SettingsHarness) {
        let h = SettingsHarness(keys: [.openai: "sk-proj-abcd3LoA"])
        h.permissions.isAccessibilityTrusted = true
        h.llm.modelLists[.openai] = .success(["gpt-4.1", "gpt-4o", "gpt-4o-mini"])
        h.hotkeys.takenAccelerators = ["Control+Alt+Shift+S"]
        _ = h.hotkeys.register(AppDelegate.hotkeyBindings(for: h.store.settings))
        let controller = SettingsWindowController(services: h.services)
        controller.general.reload()
        controller.actions.reload()
        controller.translator.reload()
        await controller.general.waitForKeyCheck()
        return (controller, h)
    }

    @Test func renderTabs() async throws {
        for dark in [false, true] {
            let (controller, _) = await makeController()
            for tab in SettingsTab.allCases {
                let state = SettingsWindowState()
                state.tab = tab
                let root = SettingsRootView(
                    state: state, general: controller.general, actions: controller.actions,
                    translator: controller.translator, hotkeyStatus: controller.hotkeyStatus,
                    makeTryModel: { _ in fatalError() }
                )
                try render(root, size: NSSize(width: 760, height: 560), dark: dark, name: "settings-\(tab.rawValue)")
                if !dark {
                    // The window's default size (used for the README screenshots).
                    try render(root, size: NSSize(width: 760, height: SettingsWindowController.defaultHeight),
                               dark: dark, name: "settings-\(tab.rawValue)-default")
                    try render(root, size: NSSize(width: 680, height: 500), dark: dark, name: "settings-\(tab.rawValue)-min")
                }
            }
            // Actions tab with a conflict warning on the second action (which also failed to register).
            controller.actions.select(controller.actions.actions[1].id)
            _ = controller.actions.setShortcut("Control+Shift+T")
            let state = SettingsWindowState()
            state.tab = .actions
            try render(
                SettingsRootView(state: state, general: controller.general, actions: controller.actions,
                                 translator: controller.translator, hotkeyStatus: controller.hotkeyStatus,
                                 makeTryModel: { _ in fatalError() }),
                size: NSSize(width: 760, height: 560), dark: dark, name: "settings-actions-warning")
        }
    }

    @Test func renderTrySheetAndRecorder() async throws {
        let (_, h) = await makeController()
        for dark in [false, true] {
            let idle = TryActionModel(actionName: "Fix grammar", prompt: "%text%", services: h.services)
            try render(TrySheet(model: idle, onClose: {}), size: NSSize(width: 480, height: 330), dark: dark, name: "try-idle")
            h.llm.completion = .success("The deliverables aren’t final yet, so we should rethink the timeline.")
            let done = TryActionModel(actionName: "Simplify", prompt: "%text%", services: h.services)
            done.run()
            await done.waitForRun()
            try render(TrySheet(model: done, onClose: {}), size: NSSize(width: 480, height: 330), dark: dark, name: "try-result")
            h.llm.completion = .failure(.network(provider: .openai, message: "The Internet connection appears to be offline."))
            let failed = TryActionModel(actionName: "Simplify", prompt: "%text%", services: h.services)
            failed.run()
            await failed.waitForRun()
            try render(TrySheet(model: failed, onClose: {}), size: NSSize(width: 480, height: 330), dark: dark, name: "try-error")

            let recorders = VStack(alignment: .leading, spacing: 40) {
                ShortcutRecorderField(accelerator: "Control+Alt+Shift+G", recording: false, heldModifiers: [], error: nil,
                                      hasProblem: false, width: 260, onToggle: {}, onClear: {})
                ShortcutRecorderField(accelerator: "", recording: false, heldModifiers: [], error: nil,
                                      hasProblem: false, width: 260, onToggle: {}, onClear: {})
                ShortcutRecorderField(accelerator: "Control+Alt+Shift+G", recording: true, heldModifiers: [], error: nil,
                                      hasProblem: false, width: 260, onToggle: {}, onClear: {})
                ShortcutRecorderField(accelerator: "", recording: true, heldModifiers: [.control, .option], error: nil,
                                      hasProblem: false, width: 260, onToggle: {}, onClear: {})
                ShortcutRecorderField(accelerator: "", recording: true, heldModifiers: [.shift],
                                      error: RecorderKeyMapping.needsModifierMessage,
                                      hasProblem: false, width: 260, onToggle: {}, onClear: {})
                ShortcutRecorderField(accelerator: "Control+Alt+Shift+S", recording: false, heldModifiers: [], error: nil,
                                      hasProblem: true, width: 260, onToggle: {}, onClear: {})
                ShortcutRecorderField(accelerator: "Command+Left", recording: false, heldModifiers: [], error: nil,
                                      hasProblem: false, width: nil, onToggle: {}, onClear: {})
            }
            .padding(30)
            .frame(width: 420, alignment: .leading)
            .background(Tokens.Palette.surface)
            try render(recorders, size: NSSize(width: 420, height: 460), dark: dark, name: "recorder-states")
        }
    }

    @Test func renderAPIKeyField() async throws {
        for dark in [false, true] {
            let fields = VStack(alignment: .leading, spacing: 16) {
                APIKeyField(hint: KeyHint(hasKey: true, last4: "3LoA"), placeholder: "sk-proj-…", newKey: .constant(""))
                    .frame(width: 220)
                APIKeyField(hint: .none, placeholder: "sk-ant-…", newKey: .constant(""))
                    .frame(width: 220)
                APIKeyField(hint: .none, placeholder: "AIza…", newKey: .constant(""))
                    .frame(width: 380, height: 32)
            }
            .padding(20)
            .background(Tokens.Palette.surface)
            try render(fields, size: NSSize(width: 440, height: 160), dark: dark, name: "api-key-field")
        }
    }

    private func render<V: View>(_ view: V, size: NSSize, dark: Bool, name: String) throws {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light))
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        // A second pass lets AppKit-backed controls settle after SwiftUI sized them.
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            host.cacheDisplay(in: host.bounds, to: rep)
        }
        let data = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png"))
    }
}

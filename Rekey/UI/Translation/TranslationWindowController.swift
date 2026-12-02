import AppKit
import SwiftUI

/// `TranslationWindowOpening`: the single translation window. Spec 02 §6.3, spec 03 §4.
///
/// A normal window (it must be able to become key, unlike the indicator). While it is key, a local key
/// monitor handles `⌘↩`, `⌘⌥C`, `Esc` and the user's language-switch accelerators, because they have
/// to win over the text view's own bindings (`⌘←/→` move the caret).
@MainActor
final class TranslationWindowController: NSObject, TranslationWindowOpening, NSWindowDelegate {
    private let model: TranslationViewModel
    private let openSettings: @MainActor (SettingsTab) -> Void
    private var window: NSWindow?
    private var keyMonitor: Any?

    init(
        llm: any LLMClient,
        settings: any SettingsStoring,
        secrets: any SecretsStoring,
        speech: any SpeechSpeaking,
        clipboard: any ClipboardManaging,
        openSettings: @escaping @MainActor (SettingsTab) -> Void
    ) {
        model = TranslationViewModel(llm: llm, settings: settings, secrets: secrets, speech: speech, clipboard: clipboard)
        self.openSettings = openSettings
        super.init()
    }

    var isKeyWindow: Bool { window?.isKeyWindow ?? false }

    func open(text: String?) {
        let window = window ?? makeWindow()
        self.window = window
        model.reloadPreferences()
        if let text {
            model.fill(text: text, translate: true)
        } else {
            model.requestFocus()
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    // MARK: NSWindowDelegate

    /// Languages may have changed in Settings: reload on every focus. Also (re)installs the key monitor.
    func windowDidBecomeKey(_ notification: Notification) {
        model.reloadPreferences()
        installKeyMonitor()
    }

    func windowDidResignKey(_ notification: Notification) {
        removeKeyMonitor()
    }

    func windowWillClose(_ notification: Notification) {
        removeKeyMonitor()
        model.stopOwnSpeech()
    }

    // MARK: Keys

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            // The monitor callback runs on the main thread; NSEvent just isn't Sendable.
            nonisolated(unsafe) let unsafeEvent = event
            let consumed = MainActor.assumeIsolated { self.handle(unsafeEvent) }
            return consumed ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// Returns true when the event was consumed.
    private func handle(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, window.isKeyWindow else { return false }
        // Don't steal Esc / Return from an input method's composition.
        if let textView = window.firstResponder as? NSTextView, textView.hasMarkedText() { return false }
        guard let combo = KeyCombo(event: event), let action = model.keyAction(for: combo) else { return false }
        switch action {
        case .translate: model.translate()
        case .copy: model.copy()
        case .close: window.close()
        case .previousLanguage: model.stepLanguage(by: -1)
        case .nextLanguage: model.stepLanguage(by: 1)
        }
        return true
    }

    // MARK: Window

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Translate"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.collectionBehavior.insert(.fullScreenNone)
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 460, height: 420)
        window.backgroundColor = NSColor(Tokens.Palette.bg)
        window.delegate = self
        let view = TranslationView(
            model: model,
            onClose: { [weak window] in window?.close() },
            onOpenSettings: openSettings
        )
        window.contentView = NSHostingView(rootView: view)
        window.center()
        return window
    }
}

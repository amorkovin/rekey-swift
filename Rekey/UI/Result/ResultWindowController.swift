import AppKit
import SwiftUI

/// `ResultPresenting`: a single reusable window. Spec 02 §6.4, spec 03 §5.
@MainActor
final class ResultWindowController: NSObject, ResultPresenting, NSWindowDelegate {
    private let speech: any SpeechSpeaking
    private let model = ResultViewModel()
    private var window: NSWindow?
    private var speechToken: ObservationToken?

    init(speech: any SpeechSpeaking) {
        self.speech = speech
        super.init()
        model.onCopy = { [weak self] in self?.copy() }
        model.onToggleSpeak = { [weak self] in self?.toggleSpeak() }
        model.onClose = { [weak self] in self?.close() }
        speechToken = speech.observe { [weak self] tag in
            self?.model.speaking = (tag == .result)
        }
        model.speaking = speech.speakingTag == .result
    }

    func show(title: String, text: String) {
        model.title = ResultViewModel.displayTitle(title)
        model.text = text
        model.copied = false
        // A new result replaces the old one: whatever was being read is stale.
        if speech.speakingTag == .result { speech.stop() }

        let window = window ?? makeWindow()
        self.window = window
        window.title = model.title
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        if speech.speakingTag == .result { speech.stop() }
    }

    private func copy() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(model.text, forType: .string)
        model.copied = true
    }

    private func toggleSpeak() {
        if speech.speakingTag == .result {
            speech.stop()
        } else {
            speech.speak(model.text, tag: .result)
        }
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 400),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.collectionBehavior.insert(.fullScreenNone)
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 380, height: 240)
        window.backgroundColor = NSColor(Tokens.Palette.bg)
        window.delegate = self
        window.contentView = NSHostingView(rootView: ResultView(model: model))
        window.center()
        return window
    }
}

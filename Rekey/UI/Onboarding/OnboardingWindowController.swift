import AppKit
import SwiftUI

/// `OnboardingPresenting`: the single first-run window. Spec 03 §6, spec 02 §6.5.
@MainActor
final class OnboardingWindowController: NSObject, OnboardingPresenting, NSWindowDelegate {
    private let settings: any SettingsStoring
    private let secrets: any SecretsStoring
    private let llm: any LLMClient
    private let permissions: any PermissionsChecking
    private var window: NSWindow?
    private var model: OnboardingViewModel?
    private var finished = false

    init(
        settings: any SettingsStoring,
        secrets: any SecretsStoring,
        llm: any LLMClient,
        permissions: any PermissionsChecking
    ) {
        self.settings = settings
        self.secrets = secrets
        self.llm = llm
        self.permissions = permissions
        super.init()
    }

    func show() {
        if window == nil { window = makeWindow() }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    private func makeWindow() -> NSWindow {
        finished = false
        let model = OnboardingViewModel(
            settings: settings,
            secrets: secrets,
            llm: llm,
            permissions: permissions,
            openURL: { NSWorkspace.shared.open($0) },
            onFinish: { [weak self] in
                self?.finished = true
                self?.window?.close()
            }
        )
        self.model = model
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: OnboardingView.size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.collectionBehavior.insert(.fullScreenNone)
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor(Tokens.Palette.bgOnboarding)
        window.delegate = self
        window.contentView = NSHostingView(rootView: OnboardingView(model: model, icon: NSApp.applicationIconImage))
        window.center()
        return window
    }

    /// Closing early: the wizard counts as done when the active provider has a key, also when a key check
    /// still running saves one (`OnboardingViewModel.windowClosedEarly`); otherwise it comes back on the next
    /// launch. The window is rebuilt on the next `show()`.
    func windowWillClose(_ notification: Notification) {
        if !finished { model?.windowClosedEarly() }
        window?.delegate = nil
        window = nil
        model = nil
    }
}

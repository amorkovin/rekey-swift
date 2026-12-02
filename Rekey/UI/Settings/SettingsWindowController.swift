import AppKit
import Combine
import SwiftUI

/// `SettingsWindowPresenting`: one reusable `NSWindow` (760×660, min 680×500, transparent title bar over
/// the custom toolbar). Spec 03 §3, §3.4, §3.5; spec 02 §6.6.
///
/// Not a SwiftUI `Settings` scene (unreliable in an `LSUIElement` app). The models live as long as the
/// controller, so the model-list cache of key checks survives closing the window.
@MainActor
final class SettingsWindowController: NSObject, SettingsWindowPresenting, NSWindowDelegate {
    private let services: SettingsServices
    private let state = SettingsWindowState()
    let general: GeneralSettingsModel
    let actions: ActionsSettingsModel
    let translator: TranslatorSettingsModel
    let hotkeyStatus: HotkeyStatusModel
    private var window: NSWindow?
    private var settingsObservation: ObservationToken?
    private var tabObservation: AnyCancellable?

    init(services: SettingsServices) {
        self.services = services
        hotkeyStatus = HotkeyStatusModel(hotkeys: services.hotkeys)
        general = GeneralSettingsModel(services: services)
        actions = ActionsSettingsModel(services: services, hotkeyStatus: hotkeyStatus)
        translator = TranslatorSettingsModel(services: services, hotkeyStatus: hotkeyStatus)
        super.init()
    }

    // MARK: SettingsWindowPresenting

    func show(tab: SettingsTab) {
        if let window, window.isVisible {
            state.tab = tab
        } else {
            reload()
            state.tab = tab
        }
        let window = window ?? makeWindow()
        self.window = window
        window.title = tab.title
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        if tab == .general { general.refreshSystemState() }
    }

    /// Fresh data every time the window opens; while open, changes from elsewhere (menu Pause, onboarding,
    /// the translation window) arrive through the settings observer.
    private func reload() {
        general.reload()
        actions.reload()
        translator.reload()
        hotkeyStatus.refresh()
        settingsObservation = services.settings.observe { [weak self] settings in
            guard let self else { return }
            self.general.syncFromSettings(settings)
            self.actions.syncFromSettings(settings)
            // Re-registration happens in another observer of the same change; read the failures after it.
            Task { @MainActor [weak self] in self?.hotkeyStatus.refresh() }
        }
    }

    // MARK: NSWindowDelegate

    func windowDidBecomeKey(_ notification: Notification) {
        if state.tab == .general { general.refreshSystemState() }
    }

    /// `beforeunload`: save pending edits; stop recorders so global shortcuts are back.
    func windowWillClose(_ notification: Notification) {
        // Closing doesn't end editing by itself: end it so the fields hand over their text, then commit the key
        // and model explicitly (their end-of-editing callbacks are not guaranteed while the window goes away).
        (notification.object as? NSWindow ?? window)?.makeFirstResponder(nil)
        general.commitKey()
        general.commitPendingModel()
        actions.flush()
        translator.flush()
        hotkeyStatus.cancelAllRecordings()
        settingsObservation = nil
    }

    // MARK: Window

    /// Tall enough for the General tab without a scroll bar (spec 03 says 560; the owner asked for no scrolling).
    static let defaultHeight: CGFloat = 660

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: Self.defaultHeight),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.collectionBehavior.insert(.fullScreenNone)
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 680, height: 500)
        window.backgroundColor = NSColor(Tokens.Palette.toolbar)
        window.delegate = self
        window.contentView = NSHostingView(rootView: makeRootView())
        window.setFrameAutosaveName("RekeySettings")
        if !window.setFrameUsingName("RekeySettings") { window.center() }
        // General must fit without scrolling when the window opens, also for a smaller frame saved earlier.
        let content = window.contentRect(forFrameRect: window.frame)
        if content.height < Self.defaultHeight {
            let grow = Self.defaultHeight - content.height
            var frame = window.frame
            frame.size.height += grow
            frame.origin.y -= grow
            window.setFrame(window.constrainFrameRect(frame, to: window.screen), display: false)
        }
        tabObservation = state.$tab.dropFirst().sink { [weak self, weak window] tab in
            window?.title = tab.title
            // Switching tabs is a blur for the editors: save pending text now.
            self?.actions.flush()
            self?.translator.flush()
            if tab == .general, let general = self?.general {
                // Opening General re-checks the saved key (spec 03 §3.1) and re-reads Accessibility.
                general.refreshSystemState()
                if general.keyState != .checking { general.checkKey() }
            }
        }
        return window
    }

    func makeRootView() -> SettingsRootView {
        SettingsRootView(
            state: state,
            general: general,
            actions: actions,
            translator: translator,
            hotkeyStatus: hotkeyStatus,
            makeTryModel: { [services] action in
                TryActionModel(actionName: action.name, prompt: action.prompt, services: services)
            }
        )
    }
}

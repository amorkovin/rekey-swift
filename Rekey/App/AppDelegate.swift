import AppKit
import os

/// The app shell: lifecycle, main menu, status item and the glue between services.
/// Startup order follows spec 02 §1.2.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let log = Logger.rekey("app")
    private var services: AppServices!
    private var statusItem: StatusItemController?
    private var settingsObservation: ObservationToken?
    private var handOffObserver: NSObjectProtocol?

    // MARK: Lifecycle

    func applicationWillFinishLaunching(_ notification: Notification) {
        if SingleInstance.handOffToRunningInstance() {
            log.info("Another Rekey instance is running; handing off and quitting")
            exit(0)
        }
        NSApp.mainMenu = MainMenu.make(target: self)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        services = AppServices.live()
        handOffObserver = SingleInstance.observeHandOffs { [weak self] in
            self?.showSettings(.general)
        }

        // 1–2. Settings (first launch imports the Electron config), onboarding check.
        services.settings.load()
        let needsOnboarding = !services.settings.settings.onboardingDone

        // 3. Outside onboarding, ask for Accessibility right away (onboarding asks on its own page).
        if !needsOnboarding && !services.permissions.isAccessibilityTrusted {
            services.permissions.requestAccessibility()
        }

        // 4. Menu-bar item.
        statusItem = StatusItemController(stateProvider: { [unowned self] in self.statusMenuState() }, handlers: .init(
            openSettings: { [unowned self] tab in self.showSettings(tab) },
            runAction: { [unowned self] id in self.runAction(id) },
            openTranslation: { [unowned self] in self.openTranslation(grabSelection: false) },
            togglePause: { [unowned self] in self.togglePause() },
            quit: { NSApp.terminate(nil) }
        ))

        // 5. Global hotkeys; report failures once at startup.
        services.hotkeys.onHotkey = { [unowned self] id in self.hotkeyPressed(id) }
        let failures = registerHotkeys()
        if !failures.isEmpty {
            showRegistrationFailures(failures)
        }

        // 6. Onboarding.
        if needsOnboarding {
            showOnboarding()
        }

        settingsObservation = services.settings.observe { [unowned self] _ in
            self.statusItem?.refresh()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// `open` on the running app (or a click in Finder) opens Settings, like a second launch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings(.general)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        services?.hotkeys.unregisterAll()
    }

    // MARK: Main menu actions

    @objc func showAbout(_ sender: Any?) {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(sender)
    }

    @objc func openSettings(_ sender: Any?) {
        showSettings(.general)
    }

    // MARK: Hotkeys

    /// Registers the enabled actions' shortcuts and the translator shortcut (none while paused).
    @discardableResult
    private func registerHotkeys() -> [HotkeyFailure] {
        services.hotkeys.register(Self.hotkeyBindings(for: services.settings.settings))
    }

    /// `registerShortcuts()` semantics: nothing while paused; enabled actions with a shortcut, then the
    /// translator. Spec 02 §2.2.
    static func hotkeyBindings(for settings: AppSettings) -> [HotkeyBinding] {
        guard !settings.paused else { return [] }
        var bindings = settings.actions
            .filter { $0.enabled && !$0.shortcut.isEmpty }
            .map { HotkeyBinding(id: $0.id.uuidString, name: $0.name, accelerator: $0.shortcut) }
        if !settings.translator.shortcut.isEmpty {
            bindings.append(HotkeyBinding(
                id: HotkeyBinding.translatorID,
                name: HotkeyBinding.translatorName,
                accelerator: settings.translator.shortcut))
        }
        return bindings
    }

    private func hotkeyPressed(_ id: String) {
        if id == HotkeyBinding.translatorID {
            openTranslation(grabSelection: true)
        } else if let uuid = UUID(uuidString: id) {
            runAction(uuid)
        }
    }

    /// Startup alert for shortcuts that couldn't be registered. Spec 02 §1.2 step 5.
    private func showRegistrationFailures(_ failures: [HotkeyFailure]) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Some shortcuts couldn’t be registered"
        alert.informativeText = failures.map { "\($0.name): \($0.shortcut)" }.joined(separator: "\n")
            + "\n\nAnother app may be using them. Pick different ones in Rekey Settings."
        NSApp.activate()
        alert.runModal()
    }

    // MARK: Menu-bar item

    private func statusMenuState() -> StatusItemController.State {
        let settings = services.settings.settings
        return StatusItemController.State(
            paused: settings.paused,
            hasAPIKey: services.secrets.hint(for: settings.general.provider).hasKey,
            activeModel: settings.general.activeModel,
            // Shortcut display needs the accelerator parser (System/Hotkeys); wired in stage 3.
            actions: settings.actions.filter(\.enabled).map { .init(id: $0.id, name: $0.name, shortcut: nil) },
            translatorShortcut: nil
        )
    }

    private func togglePause() {
        do {
            try services.settings.update { $0.paused.toggle() }
        } catch {
            log.error("Could not save the paused state: \(error.localizedDescription, privacy: .public)")
        }
        registerHotkeys()
        statusItem?.refresh()
    }

    // MARK: Features of later stages (no-ops for now)

    /// Stage 3: `ActionRunner` (spec 02 §3).
    private func runAction(_ id: UUID) {
        log.debug("runAction(\(id.uuidString, privacy: .public)) is not implemented yet")
    }

    /// Stage 4: translation window (spec 02 §6.3).
    private func openTranslation(grabSelection: Bool) {
        log.debug("Translation window is not implemented yet")
    }

    /// Stage 4: Settings window (spec 03 §3).
    private func showSettings(_ tab: SettingsTab) {
        log.debug("Settings window (\(tab.rawValue, privacy: .public)) is not implemented yet")
    }

    /// Stage 4: onboarding window (spec 02 §6.5).
    private func showOnboarding() {
        log.debug("Onboarding is not implemented yet")
    }
}

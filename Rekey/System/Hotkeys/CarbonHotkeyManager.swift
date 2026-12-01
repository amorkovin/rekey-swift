import Carbon.HIToolbox
import os

/// Global hotkeys for actions and the translation window, plus the dynamic Esc while an action runs.
/// Spec 02 §2.2–§2.4 (Electron `shortcuts.js` semantics).
///
/// A binding fails (and is listed in `failures`) when its accelerator doesn't parse, uses only ⌥ or ⌥⇧
/// (macOS 15+ accepts such Carbon hotkeys but never delivers them), repeats a combo registered earlier in the
/// same list, or `RegisterEventHotKey` returns an error (`eventHotKeyExistsErr` = taken by another app or by
/// another running Rekey). Esc is independent of the bindings: `register`, `suspend` and `resume` leave it alone.
@MainActor
final class CarbonHotkeyManager: HotkeyRegistering {
    var onHotkey: (@MainActor (String) -> Void)?
    private(set) var failures: [HotkeyFailure] = []
    private(set) var isSuspended = false

    /// The bindings of the last `register` call, re-registered by `resume()`.
    private(set) var bindings: [HotkeyBinding] = []

    private let system: any HotkeySystem
    private let log = Logger.rekey("hotkeys")
    /// Carbon hotkey id → binding id, for the bindings currently registered.
    private var registered: [UInt32: String] = [:]
    private var escapeID: UInt32?
    private var escapeHandler: (@MainActor () -> Void)?
    private var nextID: UInt32 = 1

    init(system: any HotkeySystem = CarbonHotkeySystem()) {
        self.system = system
        system.onPressed = { [weak self] id in self?.pressed(id) }
    }

    @discardableResult
    func register(_ bindings: [HotkeyBinding]) -> [HotkeyFailure] {
        self.bindings = bindings
        guard !isSuspended else { return failures }
        return registerBindings()
    }

    func suspend() {
        isSuspended = true
        unregisterBindings()
    }

    @discardableResult
    func resume() -> [HotkeyFailure] {
        isSuspended = false
        return registerBindings()
    }

    @discardableResult
    func enableEscape(_ handler: @escaping @MainActor () -> Void) -> Bool {
        if escapeID != nil {
            escapeHandler = handler
            return true
        }
        let id = allocateID()
        // Not exclusive: Esc must work even if another app also registered it.
        let status = system.register(keyCode: UInt32(kVK_Escape), modifiers: 0, id: id, exclusive: false)
        guard status == noErr else {
            log.error("Couldn't register Esc: \(Self.describe(status), privacy: .public)")
            return false
        }
        escapeID = id
        escapeHandler = handler
        return true
    }

    func disableEscape() {
        guard let id = escapeID else { return }
        system.unregister(id: id)
        escapeID = nil
        escapeHandler = nil
    }

    func unregisterAll() {
        unregisterBindings()
        disableEscape()
    }

    // MARK: - Private

    private func registerBindings() -> [HotkeyFailure] {
        unregisterBindings()
        var failures: [HotkeyFailure] = []
        var combos: Set<KeyCombo> = []

        for binding in bindings {
            let accelerator = binding.accelerator.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !accelerator.isEmpty else { continue }
            let failure = HotkeyFailure(id: binding.id, name: binding.name, shortcut: binding.accelerator)

            guard let combo = KeyCombo(accelerator: accelerator) else {
                log.error("Invalid shortcut \(binding.accelerator, privacy: .public)")
                failures.append(failure)
                continue
            }
            guard !combo.isOptionOnly else {
                log.error("Shortcut \(binding.accelerator, privacy: .public) uses only ⌥/⌥⇧; macOS doesn't deliver it")
                failures.append(failure)
                continue
            }
            guard combos.insert(combo).inserted else {
                log.error("Shortcut \(binding.accelerator, privacy: .public) is used twice")
                failures.append(failure)
                continue
            }
            let id = allocateID()
            // Exclusive, so a process that registers the same combo AFTER us gets an error instead of both
            // apps reacting. It does NOT detect a combo another process already holds non-exclusively
            // (Electron's globalShortcut): verified 2026-12-01, RegisterEventHotKey returns noErr then.
            // Spec 02 §1.1, §2.2.
            let status = system.register(keyCode: UInt32(combo.keyCode), modifiers: combo.carbonModifiers, id: id, exclusive: true)
            guard status == noErr else {
                log.error("Couldn't register \(binding.accelerator, privacy: .public): \(Self.describe(status), privacy: .public)")
                failures.append(failure)
                continue
            }
            registered[id] = binding.id
        }

        self.failures = failures
        return failures
    }

    private func unregisterBindings() {
        for id in registered.keys {
            system.unregister(id: id)
        }
        registered = [:]
    }

    private func pressed(_ id: UInt32) {
        if id == escapeID {
            escapeHandler?()
        } else if let bindingID = registered[id] {
            onHotkey?(bindingID)
        }
        // Otherwise a press that was dispatched just before its hotkey was unregistered: ignore it.
    }

    private func allocateID() -> UInt32 {
        defer { nextID &+= 1 }
        return nextID
    }

    static func describe(_ status: OSStatus) -> String {
        switch Int(status) {
        case eventHotKeyExistsErr: "already registered (eventHotKeyExistsErr \(status))"
        case eventHotKeyInvalidErr: "invalid (eventHotKeyInvalidErr \(status))"
        default: "OSStatus \(status)"
        }
    }
}

import Carbon.HIToolbox
import Testing

/// `CarbonHotkeyManager` against a fake OS layer: no global hotkeys are registered. Spec 02 §2.2–§2.4.
@MainActor
struct HotkeyManagerTests {
    /// Records registrations like Carbon would (a combo can be registered once) and simulates presses.
    final class FakeHotkeySystem: HotkeySystem {
        struct Hotkey: Equatable {
            var keyCode: UInt32
            var modifiers: UInt32
        }

        var onPressed: (@MainActor (UInt32) -> Void)?
        private(set) var active: [UInt32: Hotkey] = [:]
        /// Combos that another app "owns".
        var takenElsewhere: [Hotkey] = []
        private(set) var registerCount = 0

        private(set) var exclusiveIDs: Set<UInt32> = []

        func register(keyCode: UInt32, modifiers: UInt32, id: UInt32, exclusive: Bool) -> OSStatus {
            registerCount += 1
            if exclusive { exclusiveIDs.insert(id) }
            let hotkey = Hotkey(keyCode: keyCode, modifiers: modifiers)
            if takenElsewhere.contains(hotkey) || active.values.contains(hotkey) {
                return OSStatus(eventHotKeyExistsErr)
            }
            active[id] = hotkey
            return noErr
        }

        func unregister(id: UInt32) {
            active[id] = nil
        }

        func isActive(_ accelerator: String) -> Bool {
            guard let combo = KeyCombo(accelerator: accelerator) else { return false }
            return active.values.contains(Hotkey(keyCode: UInt32(combo.keyCode), modifiers: combo.carbonModifiers))
        }

        var escapeActive: Bool { active.values.contains(Hotkey(keyCode: UInt32(kVK_Escape), modifiers: 0)) }

        /// Simulates a press as Carbon would deliver it, by combo.
        func press(_ keyCode: UInt32, _ modifiers: UInt32 = 0) {
            for (id, hotkey) in active where hotkey == Hotkey(keyCode: keyCode, modifiers: modifiers) {
                onPressed?(id)
            }
        }

        func press(_ accelerator: String) {
            guard let combo = KeyCombo(accelerator: accelerator) else { return }
            press(UInt32(combo.keyCode), combo.carbonModifiers)
        }
    }

    private let system = FakeHotkeySystem()
    private let manager: CarbonHotkeyManager

    init() {
        manager = CarbonHotkeyManager(system: system)
    }

    private static let defaults = [
        HotkeyBinding(id: "a", name: "Fix grammar", accelerator: "Control+Alt+Shift+G"),
        HotkeyBinding(id: "b", name: "Simplify", accelerator: "Control+Alt+Shift+S"),
        HotkeyBinding(id: HotkeyBinding.translatorID, name: HotkeyBinding.translatorName, accelerator: "Control+Shift+T"),
    ]

    @Test func registersParsedBindingsAndDispatchesPresses() {
        var fired: [String] = []
        manager.onHotkey = { fired.append($0) }

        let failures = manager.register(Self.defaults)
        #expect(failures.isEmpty)
        #expect(manager.failures.isEmpty)
        #expect(system.active.count == 3)
        // Exclusive, so a combo held by another process is reported instead of firing in both.
        #expect(system.exclusiveIDs == Set(system.active.keys))
        #expect(manager.enableEscape {})
        #expect(system.active.count == 4)
        #expect(system.exclusiveIDs.count == 3)
        manager.disableEscape()
        #expect(system.isActive("Control+Alt+Shift+G"))
        #expect(system.isActive("Control+Shift+T"))

        system.press("Control+Shift+T")
        system.press("Control+Alt+Shift+G")
        system.press("Control+Alt+Shift+U") // not registered
        #expect(fired == [HotkeyBinding.translatorID, "a"])
    }

    @Test func skipsEmptyAccelerators() {
        let failures = manager.register([
            HotkeyBinding(id: "a", name: "A", accelerator: ""),
            HotkeyBinding(id: "b", name: "B", accelerator: "   "),
            HotkeyBinding(id: "c", name: "C", accelerator: "Control+Alt+Shift+C"),
        ])
        #expect(failures.isEmpty)
        #expect(system.active.count == 1)
    }

    @Test func reportsInvalidOptionOnlyDuplicateAndTakenShortcuts() {
        system.takenElsewhere = [.init(keyCode: UInt32(kVK_ANSI_U), modifiers: UInt32(controlKey | optionKey | shiftKey))]
        let failures = manager.register([
            HotkeyBinding(id: "ok", name: "OK", accelerator: "Control+Alt+Shift+G"),
            HotkeyBinding(id: "bad", name: "Bad", accelerator: "Control+Hyper"),
            HotkeyBinding(id: "f24", name: "F24", accelerator: "Control+F24"),
            HotkeyBinding(id: "opt", name: "Option only", accelerator: "Alt+X"),
            HotkeyBinding(id: "optshift", name: "Option Shift", accelerator: "Alt+Shift+X"),
            HotkeyBinding(id: "dup", name: "Duplicate", accelerator: "Shift+Alt+Control+G"),
            HotkeyBinding(id: "taken", name: "Taken", accelerator: "Control+Alt+Shift+U"),
        ])
        #expect(failures == [
            HotkeyFailure(id: "bad", name: "Bad", shortcut: "Control+Hyper"),
            HotkeyFailure(id: "f24", name: "F24", shortcut: "Control+F24"),
            HotkeyFailure(id: "opt", name: "Option only", shortcut: "Alt+X"),
            HotkeyFailure(id: "optshift", name: "Option Shift", shortcut: "Alt+Shift+X"),
            HotkeyFailure(id: "dup", name: "Duplicate", shortcut: "Shift+Alt+Control+G"),
            HotkeyFailure(id: "taken", name: "Taken", shortcut: "Control+Alt+Shift+U"),
        ])
        #expect(manager.failures == failures)
        #expect(system.active.count == 1)

        // The duplicate's combo fires the first binding only.
        var fired: [String] = []
        manager.onHotkey = { fired.append($0) }
        system.press("Control+Alt+Shift+G")
        #expect(fired == ["ok"])
    }

    @Test func registerReplacesPreviousBindingsAndFailures() {
        system.takenElsewhere = [.init(keyCode: UInt32(kVK_ANSI_T), modifiers: UInt32(controlKey | shiftKey))]
        #expect(manager.register(Self.defaults).count == 1)

        system.takenElsewhere = []
        #expect(manager.register([HotkeyBinding(id: "z", name: "Z", accelerator: "Control+Alt+Z")]).isEmpty)
        #expect(manager.failures.isEmpty)
        #expect(system.active.count == 1)
        #expect(system.isActive("Control+Alt+Z"))

        // Pausing = registering an empty list.
        manager.register([])
        #expect(system.active.isEmpty)
    }

    @Test func suspendAndResume() {
        system.takenElsewhere = [.init(keyCode: UInt32(kVK_ANSI_T), modifiers: UInt32(controlKey | shiftKey))]
        manager.register(Self.defaults)
        let staleFailures = manager.failures
        #expect(staleFailures.map(\.id) == [HotkeyBinding.translatorID])
        #expect(manager.enableEscape {})

        manager.suspend()
        #expect(manager.isSuspended)
        #expect(system.active.count == 1, "only Esc stays registered")
        #expect(system.escapeActive)

        // While suspended: remember, don't register, return the stale failures.
        system.takenElsewhere = []
        let newBindings = [HotkeyBinding(id: "n", name: "New", accelerator: "Control+Alt+N")]
        let registersBefore = system.registerCount
        #expect(manager.register(newBindings) == staleFailures)
        #expect(system.registerCount == registersBefore)
        #expect(manager.bindings == newBindings)

        var fired: [String] = []
        manager.onHotkey = { fired.append($0) }
        system.press("Control+Alt+Shift+G")
        #expect(fired.isEmpty)

        #expect(manager.resume().isEmpty)
        #expect(!manager.isSuspended)
        #expect(manager.failures.isEmpty)
        #expect(system.isActive("Control+Alt+N"))
        #expect(!system.isActive("Control+Alt+Shift+G"))
        #expect(system.escapeActive)
        system.press("Control+Alt+N")
        #expect(fired == ["n"])
    }

    @Test func resumeReportsFailures() {
        manager.register(Self.defaults)
        manager.suspend()
        system.takenElsewhere = [.init(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(controlKey | optionKey | shiftKey))]
        #expect(manager.resume() == [HotkeyFailure(id: "b", name: "Simplify", shortcut: "Control+Alt+Shift+S")])
    }

    @Test func escapeLifecycle() {
        var cancels = 0
        #expect(!system.escapeActive)
        #expect(manager.enableEscape { cancels += 1 })
        #expect(system.escapeActive)
        system.press(UInt32(kVK_Escape))
        #expect(cancels == 1)

        // Enabling again keeps one registration and replaces the handler.
        var secondHandler = 0
        let registersBefore = system.registerCount
        #expect(manager.enableEscape { secondHandler += 1 })
        #expect(system.registerCount == registersBefore)
        system.press(UInt32(kVK_Escape))
        #expect(cancels == 1)
        #expect(secondHandler == 1)

        // Re-registering the bindings leaves Esc alone.
        manager.register(Self.defaults)
        #expect(system.escapeActive)

        manager.disableEscape()
        #expect(!system.escapeActive)
        manager.disableEscape() // safe when not registered
        system.press(UInt32(kVK_Escape))
        #expect(secondHandler == 1)
    }

    @Test func escapeRegistrationFailureReturnsFalse() {
        system.takenElsewhere = [.init(keyCode: UInt32(kVK_Escape), modifiers: 0)]
        #expect(!manager.enableEscape {})
        manager.disableEscape()
    }

    @Test func unregisterAllIncludesEscape() {
        manager.register(Self.defaults)
        manager.enableEscape {}
        manager.unregisterAll()
        #expect(system.active.isEmpty)

        var fired: [String] = []
        manager.onHotkey = { fired.append($0) }
        system.press("Control+Alt+Shift+G")
        #expect(fired.isEmpty)
    }

    @Test func staleIdsAreIgnored() {
        var fired: [String] = []
        manager.onHotkey = { fired.append($0) }
        manager.register(Self.defaults)
        let staleIDs = Array(system.active.keys)
        manager.register([])
        for id in staleIDs {
            system.onPressed?(id)
        }
        #expect(fired.isEmpty)
    }

    @Test func describesHotkeyErrors() {
        #expect(CarbonHotkeyManager.describe(OSStatus(eventHotKeyExistsErr)).contains("-9878"))
        #expect(CarbonHotkeyManager.describe(OSStatus(eventHotKeyInvalidErr)).contains("eventHotKeyInvalidErr"))
        #expect(CarbonHotkeyManager.describe(-50) == "OSStatus -50")
    }
}

/// The real Carbon layer, limited to a register/unregister of a combo nobody uses (⌃⌥⇧⌘F19), released at once.
@MainActor
struct CarbonHotkeySystemTests {
    @Test func reportsExistingHotkeyAsOSStatus() {
        let system = CarbonHotkeySystem()
        let keyCode = UInt32(kVK_F19)
        let modifiers = UInt32(controlKey | optionKey | shiftKey | cmdKey)
        defer {
            system.unregister(id: 1)
            system.unregister(id: 2)
        }
        let first = system.register(keyCode: keyCode, modifiers: modifiers, id: 1, exclusive: true)
        let second = system.register(keyCode: keyCode, modifiers: modifiers, id: 2, exclusive: false)
        #expect(first == noErr)
        #expect(second == OSStatus(eventHotKeyExistsErr))
    }
}

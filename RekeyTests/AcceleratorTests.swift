import AppKit
import Carbon.HIToolbox
import Testing

/// Electron accelerator parsing and formatting (`KeyCombo+Accelerator`, `KeyCombo+AppKit`). Spec 02 §2.1, §2.4.
struct AcceleratorTests {
    private static let ctrlAltShift: KeyModifiers = [.control, .option, .shift]

    // MARK: Defaults

    @Test(arguments: [
        ("Control+Alt+Shift+G", kVK_ANSI_G, "⌃⌥⇧G", "Control Option Shift G"),
        ("Control+Alt+Shift+S", kVK_ANSI_S, "⌃⌥⇧S", "Control Option Shift S"),
        ("Control+Alt+Shift+E", kVK_ANSI_E, "⌃⌥⇧E", "Control Option Shift E"),
        ("Control+Alt+Shift+U", kVK_ANSI_U, "⌃⌥⇧U", "Control Option Shift U"),
    ])
    func defaultActionShortcuts(accelerator: String, keyCode: Int, display: String, spoken: String) throws {
        let combo = try #require(KeyCombo(accelerator: accelerator))
        #expect(combo.keyCode == UInt16(keyCode))
        #expect(combo.modifiers == Self.ctrlAltShift)
        #expect(combo.accelerator == accelerator)
        #expect(combo.displayString == display)
        #expect(combo.spokenLabel == spoken)
        #expect(combo.carbonModifiers == UInt32(controlKey | optionKey | shiftKey))
        #expect(!combo.isOptionOnly)
    }

    @Test func allDefaultSettingsShortcutsParse() {
        let settings = AppSettings.defaults()
        let accelerators = settings.actions.map(\.shortcut)
            + [settings.translator.shortcut, settings.translator.switchPrev, settings.translator.switchNext]
        for accelerator in accelerators {
            #expect(KeyCombo(accelerator: accelerator)?.accelerator == accelerator, "\(accelerator)")
        }
    }

    @Test func translatorShortcut() throws {
        let combo = try #require(KeyCombo(accelerator: "Control+Shift+T"))
        #expect(combo == KeyCombo(keyCode: UInt16(kVK_ANSI_T), modifiers: [.control, .shift]))
        #expect(combo.displaySymbols == ["⌃", "⇧", "T"])
        #expect(combo.carbonModifiers == UInt32(controlKey | shiftKey))
    }

    @Test func languageSwitchShortcuts() throws {
        let previous = try #require(KeyCombo(accelerator: "Command+Left"))
        let next = try #require(KeyCombo(accelerator: "Command+Right"))
        #expect(previous == KeyCombo(keyCode: UInt16(kVK_LeftArrow), modifiers: .command))
        #expect(next == KeyCombo(keyCode: UInt16(kVK_RightArrow), modifiers: .command))
        #expect(previous.displayString == "⌘←")
        #expect(next.displayString == "⌘→")
        #expect(previous.spokenLabel == "Command Left")
        #expect(previous.carbonModifiers == UInt32(cmdKey))
    }

    // MARK: Order, case and aliases

    @Test(arguments: [
        "Control+Alt+Shift+G", "Shift+Alt+Control+G", "Alt+Control+Shift+G", "G+Shift+Alt+Control",
        "control+alt+shift+g", "CTRL+OPTION+SHIFT+g", "Ctrl+AltGr+Shift+G", " Control + Alt + Shift + G ",
        "Control+Control+Alt+Shift+G",
    ])
    func orderCaseAndAliasInsensitive(accelerator: String) {
        #expect(KeyCombo(accelerator: accelerator) == KeyCombo(keyCode: UInt16(kVK_ANSI_G), modifiers: Self.ctrlAltShift))
        #expect(KeyCombo.normalize(accelerator) == "Control+Alt+Shift+G")
    }

    @Test(arguments: ["Command", "Cmd", "Super", "Meta", "CommandOrControl", "CmdOrCtrl", "commandorcontrol"])
    func commandAliases(alias: String) {
        #expect(KeyCombo(accelerator: "\(alias)+Shift+K") == KeyCombo(keyCode: UInt16(kVK_ANSI_K), modifiers: [.shift, .command]))
        #expect(KeyCombo.normalize("\(alias)+Shift+K") == "Shift+Command+K")
    }

    @Test func canonicalOrderIncludesCommandLast() throws {
        let combo = try #require(KeyCombo(accelerator: "Cmd+Shift+Option+Ctrl+Z"))
        #expect(combo.accelerator == "Control+Alt+Shift+Command+Z")
        #expect(combo.displayString == "⌃⌥⇧⌘Z")
        #expect(combo.spokenLabel == "Control Option Shift Command Z")
        #expect(combo.carbonModifiers == UInt32(controlKey | optionKey | shiftKey | cmdKey))
    }

    // MARK: Keys

    @Test func functionKeys() throws {
        for number in 1...20 {
            let combo = try #require(KeyCombo(accelerator: "F\(number)"), "F\(number)")
            #expect(combo.isFunctionKey)
            #expect(combo.modifiers.isEmpty)
            #expect(combo.accelerator == "F\(number)")
            #expect(combo.displayString == "F\(number)")
        }
        #expect(KeyCombo(accelerator: "F1")?.keyCode == UInt16(kVK_F1))
        #expect(KeyCombo(accelerator: "Control+f12") == KeyCombo(keyCode: UInt16(kVK_F12), modifiers: .control))
        #expect(KeyCombo(accelerator: "F20")?.keyCode == UInt16(kVK_F20))
        for number in 21...24 {
            #expect(KeyCombo(accelerator: "Control+F\(number)") == nil, "F\(number) has no Carbon key code")
        }
        #expect(KeyCombo(accelerator: "Control+G")?.isFunctionKey == false)
    }

    @Test func digitsAndKeypad() {
        #expect(KeyCombo(accelerator: "Control+Alt+1") == KeyCombo(keyCode: UInt16(kVK_ANSI_1), modifiers: [.control, .option]))
        #expect(KeyCombo(accelerator: "Control+0")?.keyCode == UInt16(kVK_ANSI_0))
        #expect(KeyCombo(accelerator: "Control+num5")?.keyCode == UInt16(kVK_ANSI_Keypad5))
        #expect(KeyCombo(accelerator: "Control+Num0")?.accelerator == "Control+num0")
        #expect(KeyCombo(accelerator: "Control+numadd")?.keyCode == UInt16(kVK_ANSI_KeypadPlus))
        #expect(KeyCombo(accelerator: "Control+numsub")?.keyCode == UInt16(kVK_ANSI_KeypadMinus))
        #expect(KeyCombo(accelerator: "Control+nummult")?.keyCode == UInt16(kVK_ANSI_KeypadMultiply))
        #expect(KeyCombo(accelerator: "Control+numdiv")?.keyCode == UInt16(kVK_ANSI_KeypadDivide))
        #expect(KeyCombo(accelerator: "Control+numdec")?.keyCode == UInt16(kVK_ANSI_KeypadDecimal))
        #expect(KeyCombo(accelerator: "Control+num5")?.displayString == "⌃num5")
    }

    @Test(arguments: [
        ("Space", kVK_Space, "Space", "Space"),
        ("Return", kVK_Return, "Return", "↩"),
        ("Enter", kVK_Return, "Return", "↩"),
        ("Tab", kVK_Tab, "Tab", "⇥"),
        ("Backspace", kVK_Delete, "Backspace", "⌫"),
        ("Delete", kVK_ForwardDelete, "Delete", "⌦"),
        ("Escape", kVK_Escape, "Escape", "esc"),
        ("Esc", kVK_Escape, "Escape", "esc"),
        ("Up", kVK_UpArrow, "Up", "↑"),
        ("Down", kVK_DownArrow, "Down", "↓"),
        ("Left", kVK_LeftArrow, "Left", "←"),
        ("Right", kVK_RightArrow, "Right", "→"),
        ("Home", kVK_Home, "Home", "↖"),
        ("End", kVK_End, "End", "↘"),
        ("PageUp", kVK_PageUp, "PageUp", "⇞"),
        ("pagedown", kVK_PageDown, "PageDown", "⇟"),
    ])
    func namedKeys(name: String, keyCode: Int, canonical: String, symbol: String) throws {
        let combo = try #require(KeyCombo(accelerator: "Control+\(name)"))
        #expect(combo.keyCode == UInt16(keyCode))
        #expect(combo.accelerator == "Control+\(canonical)")
        #expect(combo.displaySymbols == ["⌃", symbol])
    }

    @Test(arguments: [
        ("-", kVK_ANSI_Minus), ("=", kVK_ANSI_Equal), ("[", kVK_ANSI_LeftBracket), ("]", kVK_ANSI_RightBracket),
        ("\\", kVK_ANSI_Backslash), (";", kVK_ANSI_Semicolon), ("'", kVK_ANSI_Quote), (",", kVK_ANSI_Comma),
        (".", kVK_ANSI_Period), ("/", kVK_ANSI_Slash), ("`", kVK_ANSI_Grave),
    ])
    func punctuation(key: String, keyCode: Int) throws {
        let combo = try #require(KeyCombo(accelerator: "Control+Alt+\(key)"))
        #expect(combo.keyCode == UInt16(keyCode))
        #expect(combo.accelerator == "Control+Alt+\(key)")
        #expect(combo.displayString == "⌃⌥\(key)")
    }

    @Test func plusIsShiftEquals() {
        let expected = KeyCombo(keyCode: UInt16(kVK_ANSI_Equal), modifiers: [.control, .shift])
        #expect(KeyCombo(accelerator: "Control+Shift++") == expected)
        #expect(KeyCombo(accelerator: "Control+Plus") == expected)
        #expect(KeyCombo(accelerator: "Control+plus") == expected)
        #expect(KeyCombo(accelerator: "Control++") == expected)
        #expect(KeyCombo.normalize("Control+Shift++") == "Control+Shift+=")
        #expect(KeyCombo(accelerator: "+") == KeyCombo(keyCode: UInt16(kVK_ANSI_Equal), modifiers: .shift))
    }

    @Test func everyNamedKeyRoundTrips() {
        for code in UInt16(0)...UInt16(127) where code != UInt16(kVK_ANSI_KeypadEnter) {
            guard let name = KeyCombo.keyName(for: code) else { continue }
            let combo = KeyCombo(keyCode: code, modifiers: [.control, .command])
            #expect(KeyCombo(accelerator: combo.accelerator) == combo, "\(name)")
            #expect(KeyCombo(accelerator: name)?.keyCode == code, "\(name)")
        }
    }

    @Test func keypadEnterIsWrittenAsReturn() {
        #expect(KeyCombo.keyName(for: UInt16(kVK_ANSI_KeypadEnter)) == "Return")
        #expect(KeyCombo(keyCode: UInt16(kVK_ANSI_KeypadEnter), modifiers: .control).accelerator == "Control+Return")
    }

    @Test func keysWithoutAName() {
        let combo = KeyCombo(keyCode: UInt16(kVK_ISO_Section), modifiers: .control)
        #expect(KeyCombo.keyName(for: UInt16(kVK_ISO_Section)) == nil)
        #expect(combo.accelerator == "")
        #expect(combo.displaySymbols.isEmpty)
        #expect(combo.displayString == "")
        #expect(combo.spokenLabel == "None")
        #expect(combo.menuKeyEquivalent == nil)
    }

    // MARK: Invalid

    @Test(arguments: [
        "", "   ", "Control", "Control+Shift", "Control+Alt+Shift+Command", "Control+G+H", "Control++G", "Control+",
        "+G", "Control+Foo", "Hyper+G", "Control+F24", "Control+F0", "Control+VolumeUp", "Control+num10", "Control+GG",
        "Control+Shift+!", "Control+Ä", "Control+Alt+Shift+Ф",
    ])
    func invalidAccelerators(accelerator: String) {
        #expect(KeyCombo(accelerator: accelerator) == nil)
        #expect(KeyCombo.normalize(accelerator) == "")
    }

    // MARK: Policy helpers

    @Test func optionOnlyCombos() {
        #expect(KeyCombo(accelerator: "Alt+X")?.isOptionOnly == true)
        #expect(KeyCombo(accelerator: "Alt+Shift+X")?.isOptionOnly == true)
        #expect(KeyCombo(accelerator: "Control+Alt+X")?.isOptionOnly == false)
        #expect(KeyCombo(accelerator: "Command+Alt+X")?.isOptionOnly == false)
        #expect(KeyCombo(accelerator: "Shift+X")?.isOptionOnly == false)
        #expect(KeyCombo(accelerator: "F5")?.isOptionOnly == false)
    }

    // MARK: AppKit

    @Test func modifierFlagsConversion() {
        #expect(KeyModifiers([.command, .capsLock, .function, .numericPad]) == .command)
        #expect(KeyModifiers([.control, .option, .shift, .command]) == [.control, .option, .shift, .command])
        #expect(KeyModifiers([]) == [])
        let all: KeyModifiers = [.control, .option, .shift, .command]
        #expect(KeyModifiers(all.eventFlags) == all)
        #expect(Self.ctrlAltShift.eventFlags == [.control, .option, .shift])
    }

    @Test func matchesKeyEvents() throws {
        let left = try #require(KeyCombo(accelerator: "Command+Left"))
        // Arrow key events carry the function and numeric-pad flags; they must not prevent a match.
        let event = try #require(Self.keyEvent(keyCode: kVK_LeftArrow, flags: [.command, .function, .numericPad]))
        #expect(left.matches(event))
        #expect(KeyCombo(event: event) == left)

        let withShift = try #require(Self.keyEvent(keyCode: kVK_LeftArrow, flags: [.command, .shift]))
        #expect(!left.matches(withShift))
        let right = try #require(Self.keyEvent(keyCode: kVK_RightArrow, flags: .command))
        #expect(!left.matches(right))
    }

    @Test func menuKeyEquivalents() {
        func equivalent(_ accelerator: String) -> String? { KeyCombo(accelerator: accelerator)?.menuKeyEquivalent }
        #expect(equivalent("Control+Alt+Shift+G") == "g")
        #expect(equivalent("Control+Alt+7") == "7")
        #expect(equivalent("Control+Alt+;") == ";")
        #expect(equivalent("Command+Left") == String(Character(Unicode.Scalar(UInt32(NSLeftArrowFunctionKey))!)))
        #expect(equivalent("F5") == String(Character(Unicode.Scalar(UInt32(NSF5FunctionKey))!)))
        #expect(equivalent("Control+num5") == "5")
        #expect(equivalent("Control+Return") == "\r")
        #expect(equivalent("Control+Space") == " ")
        #expect(equivalent("Control+numadd") == nil)
    }

    private static func keyEvent(keyCode: Int, flags: NSEvent.ModifierFlags) -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(keyCode))
    }
}

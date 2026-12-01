import Carbon.HIToolbox

// Electron accelerator strings ⇄ `KeyCombo`. Spec 02 §2.1 (format, aliases, display) and §2.4 (key codes).
//
// Stored shortcuts keep Electron's format (`Control+Alt+Shift+G`). Parsing is order- and case-insensitive and
// accepts the modifier aliases of `ui/shared.js` `MODIFIER_ALIASES`; the key name maps to a physical
// (layout-independent) Carbon virtual key code, like `KeyboardEvent.code` in the Electron recorder.

extension KeyCombo {
    /// Parses an Electron accelerator. Returns nil for an empty string, a string without a key, an empty part
    /// (`Control++G`), two keys, or a key without a Carbon key code (e.g. `F21`–`F24`, `VolumeUp`).
    ///
    /// `Plus` (and a trailing `++`, as in `Control+Shift++`) is the `=` key with Shift (Electron semantics), so it
    /// formats back as `Shift+=`.
    init?(accelerator: String) {
        let trimmed = accelerator.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let tokens: [Substring]
        if trimmed == "+" || trimmed == "++" {
            tokens = ["Plus"]
        } else if trimmed.hasSuffix("++") {
            tokens = trimmed.dropLast(2).split(separator: "+", omittingEmptySubsequences: false) + ["Plus"]
        } else {
            tokens = trimmed.split(separator: "+", omittingEmptySubsequences: false)
        }

        var modifiers: KeyModifiers = []
        var keyCode: UInt16?
        for rawToken in tokens {
            let token = rawToken.trimmingCharacters(in: .whitespaces).lowercased()
            guard !token.isEmpty else { return nil }
            if let modifier = Self.modifierAliases[token] {
                modifiers.insert(modifier)
                continue
            }
            guard keyCode == nil else { return nil }
            if token == "plus" {
                keyCode = UInt16(kVK_ANSI_Equal)
                modifiers.insert(.shift)
            } else if let code = Self.keyCodesByName[token] {
                keyCode = code
            } else {
                return nil
            }
        }
        guard let keyCode else { return nil }
        self.init(keyCode: keyCode, modifiers: modifiers)
    }

    /// The canonical accelerator (`Control+Alt+Shift+Command+Key`), the format the recorder writes and duplicate
    /// checks compare. Empty when the key has no accelerator name (`KeyCombo.keyName(for:)` is nil).
    var accelerator: String {
        guard let key = Self.keyName(for: keyCode) else { return "" }
        return (modifiers.acceleratorNames + [key]).joined(separator: "+")
    }

    /// Canonical form of an accelerator string, or "" if it doesn't parse. `ui/shared.js` `normalizeAccelerator`.
    static func normalize(_ accelerator: String) -> String {
        KeyCombo(accelerator: accelerator)?.accelerator ?? ""
    }

    /// Key caps for display: modifier symbols in `⌃ ⌥ ⇧ ⌘` order, then the key (`["⌃", "⌥", "⇧", "G"]`).
    /// Empty when the key has no name. `ui/shared.js` `acceleratorSymbols`.
    var displaySymbols: [String] {
        guard let key = Self.keyName(for: keyCode) else { return [] }
        return modifiers.symbols + [Self.keySymbols[key] ?? (key.count == 1 ? key.uppercased() : key)]
    }

    /// The display symbols joined: `⌃⌥⇧G`, `⌘←`, `⌃Space`.
    var displayString: String { displaySymbols.joined() }

    /// Readable/spoken form for VoiceOver: `Control Option Shift S`; `None` when the key has no name.
    /// `ui/shared.js` `acceleratorLabel`.
    var spokenLabel: String {
        guard let key = Self.keyName(for: keyCode) else { return "None" }
        return (modifiers.spokenNames + [key]).joined(separator: " ")
    }

    /// `F1`…`F20`. The recorder accepts a function key without ⌃/⌥/⌘ (spec 02 §2.1).
    var isFunctionKey: Bool { Self.functionKeyCodes.contains(keyCode) }

    /// Only ⌥ or ⌥⇧. Since macOS 15 such Carbon hotkeys are accepted by `RegisterEventHotKey` but never fire
    /// (anti-keylogging change), so they are reported as registration failures and the recorder should reject
    /// them. Spec 02 §2.4.
    var isOptionOnly: Bool { modifiers == [.option] || modifiers == [.option, .shift] }

    /// Carbon modifier mask for `RegisterEventHotKey` (`controlKey | optionKey | shiftKey | cmdKey`).
    var carbonModifiers: UInt32 {
        var mask = 0
        if modifiers.contains(.control) { mask |= controlKey }
        if modifiers.contains(.option) { mask |= optionKey }
        if modifiers.contains(.shift) { mask |= shiftKey }
        if modifiers.contains(.command) { mask |= cmdKey }
        return UInt32(mask)
    }

    /// The accelerator key name for a virtual key code (`G`, `5`, `num5`, `F12`, `Left`, `PageUp`, `-`), or nil
    /// for keys the accelerator format can't express (the recorder then keeps waiting, like `keyFromCode` → '').
    /// The keypad Enter key is written as `Return`, as the Electron recorder does.
    static func keyName(for keyCode: UInt16) -> String? {
        keyNamesByCode[keyCode]
    }
}

extension KeyModifiers {
    /// Accelerator names in canonical order: `Control`, `Alt`, `Shift`, `Command`.
    var acceleratorNames: [String] {
        Self.ordered.filter { contains($0.modifier) }.map(\.name)
    }

    /// `⌃ ⌥ ⇧ ⌘` in that order.
    var symbols: [String] {
        Self.ordered.filter { contains($0.modifier) }.map(\.symbol)
    }

    /// `Control Option Shift Command` in that order.
    var spokenNames: [String] {
        Self.ordered.filter { contains($0.modifier) }.map(\.spoken)
    }

    private static let ordered: [(modifier: KeyModifiers, name: String, symbol: String, spoken: String)] = [
        (.control, "Control", "⌃", "Control"),
        (.option, "Alt", "⌥", "Option"),
        (.shift, "Shift", "⇧", "Shift"),
        (.command, "Command", "⌘", "Command"),
    ]
}

// MARK: - Tables

extension KeyCombo {
    /// `ui/shared.js` `MODIFIER_ALIASES` (lowercased). `CommandOrControl` is Command on macOS.
    fileprivate static let modifierAliases: [String: KeyModifiers] = [
        "control": .control, "ctrl": .control,
        "alt": .option, "option": .option, "altgr": .option,
        "shift": .shift,
        "command": .command, "cmd": .command, "super": .command, "meta": .command,
        "commandorcontrol": .command, "cmdorctrl": .command,
    ]

    /// Display symbols for named keys (`ui/shared.js` `KEY_SYMBOLS`); other keys show their name, uppercased
    /// when it is one character.
    fileprivate static let keySymbols: [String: String] = [
        "Up": "↑", "Down": "↓", "Left": "←", "Right": "→",
        "Return": "↩", "Escape": "esc", "Backspace": "⌫", "Delete": "⌦", "Tab": "⇥",
        "Space": "Space", "PageUp": "⇞", "PageDown": "⇟", "Home": "↖", "End": "↘",
    ]

    fileprivate static let functionKeyCodes: Set<UInt16> = Set(functionKeys.map { UInt16($0) })

    private static let functionKeys: [Int] = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    /// (canonical name, key code, extra parse aliases). The canonical name is what `accelerator` writes.
    private static let keyTable: [(name: String, code: Int, aliases: [String])] = {
        let letters: [(String, Int)] = [
            ("A", kVK_ANSI_A), ("B", kVK_ANSI_B), ("C", kVK_ANSI_C), ("D", kVK_ANSI_D), ("E", kVK_ANSI_E),
            ("F", kVK_ANSI_F), ("G", kVK_ANSI_G), ("H", kVK_ANSI_H), ("I", kVK_ANSI_I), ("J", kVK_ANSI_J),
            ("K", kVK_ANSI_K), ("L", kVK_ANSI_L), ("M", kVK_ANSI_M), ("N", kVK_ANSI_N), ("O", kVK_ANSI_O),
            ("P", kVK_ANSI_P), ("Q", kVK_ANSI_Q), ("R", kVK_ANSI_R), ("S", kVK_ANSI_S), ("T", kVK_ANSI_T),
            ("U", kVK_ANSI_U), ("V", kVK_ANSI_V), ("W", kVK_ANSI_W), ("X", kVK_ANSI_X), ("Y", kVK_ANSI_Y),
            ("Z", kVK_ANSI_Z),
        ]
        let digits: [Int] = [
            kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4,
            kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
        ]
        let keypadDigits: [Int] = [
            kVK_ANSI_Keypad0, kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3, kVK_ANSI_Keypad4,
            kVK_ANSI_Keypad5, kVK_ANSI_Keypad6, kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9,
        ]
        var table: [(name: String, code: Int, aliases: [String])] = letters.map { ($0.0, $0.1, []) }
        table += digits.enumerated().map { ("\($0.offset)", $0.element, []) }
        table += keypadDigits.enumerated().map { ("num\($0.offset)", $0.element, []) }
        table += functionKeys.enumerated().map { ("F\($0.offset + 1)", $0.element, []) }
        table += [
            ("numdec", kVK_ANSI_KeypadDecimal, []),
            ("numadd", kVK_ANSI_KeypadPlus, []),
            ("numsub", kVK_ANSI_KeypadMinus, []),
            ("nummult", kVK_ANSI_KeypadMultiply, []),
            ("numdiv", kVK_ANSI_KeypadDivide, []),
            ("Space", kVK_Space, []),
            ("Return", kVK_Return, ["Enter"]),
            ("Tab", kVK_Tab, []),
            ("Backspace", kVK_Delete, []),
            ("Delete", kVK_ForwardDelete, []),
            ("Escape", kVK_Escape, ["Esc"]),
            ("Up", kVK_UpArrow, []),
            ("Down", kVK_DownArrow, []),
            ("Left", kVK_LeftArrow, []),
            ("Right", kVK_RightArrow, []),
            ("Home", kVK_Home, []),
            ("End", kVK_End, []),
            ("PageUp", kVK_PageUp, []),
            ("PageDown", kVK_PageDown, []),
            ("-", kVK_ANSI_Minus, []),
            ("=", kVK_ANSI_Equal, []),
            ("[", kVK_ANSI_LeftBracket, []),
            ("]", kVK_ANSI_RightBracket, []),
            ("\\", kVK_ANSI_Backslash, []),
            (";", kVK_ANSI_Semicolon, []),
            ("'", kVK_ANSI_Quote, []),
            (",", kVK_ANSI_Comma, []),
            (".", kVK_ANSI_Period, []),
            ("/", kVK_ANSI_Slash, []),
            ("`", kVK_ANSI_Grave, []),
        ]
        return table
    }()

    /// Lowercased name or alias → key code.
    fileprivate static let keyCodesByName: [String: UInt16] = {
        var map: [String: UInt16] = [:]
        for entry in keyTable {
            for name in [entry.name] + entry.aliases {
                map[name.lowercased()] = UInt16(entry.code)
            }
        }
        return map
    }()

    /// Key code → canonical name. The keypad Enter key is written as `Return` (Electron recorder: `NumpadEnter`).
    fileprivate static let keyNamesByCode: [UInt16: String] = {
        var map: [UInt16: String] = [:]
        for entry in keyTable {
            map[UInt16(entry.code)] = entry.name
        }
        map[UInt16(kVK_ANSI_KeypadEnter)] = "Return"
        return map
    }()
}

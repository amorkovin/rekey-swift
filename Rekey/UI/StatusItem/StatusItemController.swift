import AppKit

/// The menu-bar icon and its menu. Spec 02 §5.
///
/// The menu is rebuilt from `stateProvider` every time it opens (`menuNeedsUpdate`), so it never
/// needs a "settings changed" refresh; call `refresh()` only to update the tooltip/icon.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    /// Everything the menu shows, read fresh on every open.
    struct State {
        var paused: Bool
        var hasAPIKey: Bool
        /// Model of the active provider (shown as `Ready · <model>`).
        var activeModel: String
        /// Enabled actions only, in order.
        var actions: [MenuAction]
        var translatorShortcut: MenuShortcut?
        /// TODO(Stage 4): the Settings and translation windows don't exist yet; while false, "Edit Actions…" and
        /// "Translation Window" are shown disabled, and "Settings…" too unless the temporary key dialog is shown.
        var windowsAvailable: Bool = false
    }

    struct MenuAction {
        var id: UUID
        var name: String
        var shortcut: MenuShortcut?
    }

    /// A shortcut shown next to a menu item (display only; the Carbon hotkey is the real trigger).
    struct MenuShortcut {
        /// `NSMenuItem.keyEquivalent`: a lowercase letter, or a function-key character.
        var keyEquivalent: String
        var modifiers: NSEvent.ModifierFlags
    }

    /// What the menu items do. All run on the main actor.
    struct Handlers {
        var openSettings: @MainActor (SettingsTab) -> Void
        var runAction: @MainActor (UUID) -> Void
        var openTranslation: @MainActor () -> Void
        var togglePause: @MainActor () -> Void
        var quit: @MainActor () -> Void
        /// TODO(Stage 4): remove when Settings exists. Shows the temporary "Set API Key…" item when set.
        var setAPIKey: (@MainActor () -> Void)? = nil
    }

    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private let stateProvider: @MainActor () -> State
    private let handlers: Handlers
    private var busy = false

    private static let idleImage = templateImage(named: "StatusIcon")
    private static let busyImage = templateImage(named: "StatusIconBusy")

    init(stateProvider: @escaping @MainActor () -> State, handlers: Handlers) {
        self.stateProvider = stateProvider
        self.handlers = handlers
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        statusItem.button?.setAccessibilityLabel("Rekey")
        refresh()
    }

    /// Switches between the idle and the busy (clock) icon while an action runs.
    func setBusy(_ busy: Bool) {
        self.busy = busy
        refresh()
    }

    /// Updates icon and tooltip: `Rekey — working…` / `Rekey (paused)` / `Rekey`.
    func refresh() {
        guard let button = statusItem.button else { return }
        button.image = busy ? Self.busyImage : Self.idleImage
        let paused = stateProvider().paused
        button.toolTip = busy ? "Rekey — working…" : paused ? "Rekey (paused)" : "Rekey"
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let state = stateProvider()
        for item in Self.items(for: state, target: self, showsSetAPIKey: handlers.setAPIKey != nil) {
            menu.addItem(item)
        }
    }

    // MARK: Menu content

    /// Item tags route clicks; action items carry their id in `representedObject`.
    private enum Tag: Int {
        case header = 1, action, editActions, translation, settings, pause, quit
        case setAPIKey // TODO(Stage 4): remove when Settings exists
    }

    /// The menu items for `state`, top to bottom (titles verbatim from spec 02 §5.1).
    static func items(for state: State, target: AnyObject, showsSetAPIKey: Bool = false) -> [NSMenuItem] {
        var items: [NSMenuItem] = []

        let status = state.paused ? "Paused"
            : !state.hasAPIKey ? "No API key — click to add"
            : "Ready · \(state.activeModel)"
        let header = item("Rekey", tag: .header, target: target)
        if #available(macOS 14.4, *) {
            header.subtitle = status
        } else {
            header.attributedTitle = twoLineTitle("Rekey", status)
        }
        header.image = headerIcon()
        items.append(header)
        items.append(.separator())

        items.append(.sectionHeader(title: "Actions"))
        if state.actions.isEmpty {
            let none = NSMenuItem(title: "No actions enabled", action: nil, keyEquivalent: "")
            none.isEnabled = false
            items.append(none)
        }
        for action in state.actions {
            let entry = item(action.name, tag: .action, target: target, shortcut: action.shortcut)
            entry.representedObject = action.id
            items.append(entry)
        }
        let editActions = item("Edit Actions…", tag: .editActions, target: target)
        editActions.isEnabled = state.windowsAvailable
        items.append(editActions)
        items.append(.separator())

        let translation = item("Translation Window", tag: .translation, target: target, shortcut: state.translatorShortcut)
        translation.isEnabled = state.windowsAvailable
        items.append(translation)
        let settings = item("Settings…", tag: .settings, target: target,
                            shortcut: MenuShortcut(keyEquivalent: ",", modifiers: .command))
        // TODO(Stage 4): `|| showsSetAPIKey` — until the window exists, Settings… opens the temporary key dialog.
        settings.isEnabled = state.windowsAvailable || showsSetAPIKey
        items.append(settings)
        if showsSetAPIKey {
            // TODO(Stage 4): remove when Settings exists
            items.append(item("Set API Key…", tag: .setAPIKey, target: target))
        }
        items.append(.separator())

        let pause = item(state.paused ? "Resume Rekey" : "Pause Rekey", tag: .pause, target: target)
        pause.toolTip = state.paused ? "Turn the shortcuts back on" : "Turn all Rekey shortcuts off until you resume"
        items.append(pause)
        items.append(item("Quit Rekey", tag: .quit, target: target,
                          shortcut: MenuShortcut(keyEquivalent: "q", modifiers: .command)))
        return items
    }

    @objc private func itemClicked(_ sender: NSMenuItem) {
        switch Tag(rawValue: sender.tag) {
        case .header, .settings: handlers.openSettings(.general)
        case .editActions: handlers.openSettings(.actions)
        case .action:
            if let id = sender.representedObject as? UUID { handlers.runAction(id) }
        case .translation: handlers.openTranslation()
        case .pause: handlers.togglePause()
        case .quit: handlers.quit()
        case .setAPIKey: handlers.setAPIKey?()
        case nil: break
        }
    }

    private static func item(_ title: String, tag: Tag, target: AnyObject, shortcut: MenuShortcut? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(StatusItemController.itemClicked(_:)), keyEquivalent: shortcut?.keyEquivalent ?? "")
        item.keyEquivalentModifierMask = shortcut?.modifiers ?? []
        item.target = target
        item.tag = tag.rawValue
        return item
    }

    private static func twoLineTitle(_ title: String, _ subtitle: String) -> NSAttributedString {
        let text = NSMutableAttributedString(string: title, attributes: [.font: NSFont.menuFont(ofSize: 0)])
        text.append(NSAttributedString(string: "\n" + subtitle, attributes: [
            .font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]))
        return text
    }

    /// The app icon at 26 pt.
    private static func headerIcon() -> NSImage? {
        guard let icon = NSApp?.applicationIconImage?.copy() as? NSImage else { return nil }
        icon.size = NSSize(width: 26, height: 26)
        return icon
    }

    private static func templateImage(named name: String) -> NSImage? {
        let image = NSImage(named: name)
        image?.isTemplate = true
        return image
    }
}

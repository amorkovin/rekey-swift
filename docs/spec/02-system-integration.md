# Rekey — Spec 02: OS integration and the action flow

Baseline: hotkey-translator-electron@0355a8c (v1.1.0)

Source: `/Users/andreymorkovin/experiments/hotkey-translator-electron` (Electron 45, read 2026-12-01).
Files covered: `main.mjs`, `shortcuts.js`, `shortcut-prompt.js`, `tray.js`, `indicator.js`, `result-window.js`,
`translate-textarea.js`, `onboarding.js`, `speech.js`, `settings.js` (IPC + window only), `utils.js`
(keystrokes/clipboard), `ui/*.html` + `ui/shared.js` + `ui/speak.js` (renderer side of IPC, key handling),
`build/entitlements.mac.plist`, `package.json` (`build`), `scripts/draw-icon.swift`, `scripts/draw-tray-icons.swift`.

Companion spec: `01-core-and-data.md` (settings schema, providers, API-key storage, `utils.js` details).
This document does not repeat provider/storage internals; it references them.

> **Baseline note.** Checked against commit 0355a8c (`chore: release 1.1.0`, multi-provider support from 4c8f43e):
> every in-scope main-process file is byte-identical to what this spec was written from, and the IPC channel set and
> payloads (main handlers and `ui/*` renderer calls) match §6.7. Providers: `openai | anthropic | google | deepseek`.

Conventions below: **Current** = what Electron does today (exact); **Native** = recommended Swift/AppKit replacement.

---

## 1. App lifecycle

### 1.1 Current

- `package.json` → `build.mac.extendInfo`: `LSUIElement: true` (no Dock icon, no app menu bar) and
  `NSAppleEventsUsageDescription: "Rekey sends keystrokes via System Events to cut the selected text and paste the result."`
- `main.mjs` additionally calls `app.dock.hide()` on `ready` (redundant with `LSUIElement`).
- **No single-instance lock** (`app.requestSingleInstanceLock` is never called). README: "Quit the installed Rekey before
  running from source, and vice versa: both register the same global shortcuts." A second instance shows the
  "couldn't be registered" dialog because the first one owns the hotkeys.
- Module import side effects: importing `settings.js`, `onboarding.js`, `speech.js` (explicit `import './speech.js'`),
  `indicator.js`, `result-window.js`, `translate-textarea.js` registers all `ipcMain` handlers once at load.
- Startup order (`app.on('ready')`):
  1. `const onboarding = needsOnboarding()` (store; true when `onboardingDone !== true`, with a legacy shortcut: if
     `onboardingDone` is undefined and any key exists, it's set to `true`).
  2. `app.dock.hide()`.
  3. If **not** onboarding and `!systemPreferences.isTrustedAccessibilityClient(false)` →
     `isTrustedAccessibilityClient(true)` (shows macOS's own Accessibility prompt and adds the app to the list).
     During onboarding the welcome window asks instead.
  4. `createTray()` (builds menu).
  5. `const failures = registerShortcuts()`; if any →
     `dialog.showErrorBox('Some shortcuts couldn’t be registered', failures.map(f => `${f.name}: ${f.shortcut}`).join('\n') + '\n\nAnother app may be using them. Pick different ones in Rekey Settings.')`
     (note the typographic apostrophe in "couldn’t"). `f.shortcut` is the raw accelerator string, e.g. `Control+Alt+Shift+G`.
  6. If onboarding → `showOnboarding()`.
- Bus wiring (`bus.js` is a Node `EventEmitter`):
  - `settings-changed` → `refreshTrayMenu()`
  - `busy` (bool) → `setTrayBusy(busy)`
  - `open-settings` (tab) → `showSettings(tab)`
- `ipcMain.on('open-external', url)` → `shell.openExternal(url)` only if `url.startsWith('https://')`.
- `will-quit` → `globalShortcut.unregisterAll()`.
- `window-all-closed` → does nothing on macOS (menu-bar app keeps running).
- Quit only via menu **Quit Rekey** (`app.quit()`).

### 1.2 Native

- `Info.plist`: `LSUIElement = YES`. Keep `CFBundleIdentifier = com.andreymorkovin.rekey` only if you want
  the login item / user expectations to carry over (see §9, §8.5); TCC permissions do **not** carry over anyway
  (different code signature).
- Entry: `@main struct RekeyApp: App` with `@NSApplicationDelegateAdaptor(AppDelegate.self)`, or a plain
  `NSApplicationMain` + `AppDelegate`. For a menu-bar utility with several AppKit-specific windows (non-activating
  panel, custom titlebars), an **AppKit `AppDelegate` that owns `NSStatusItem` and window controllers, hosting SwiftUI
  views via `NSHostingView`** is the most controllable. (SwiftUI `MenuBarExtra` can't do the busy-icon swap and
  dynamic menu as easily, and `Settings` scenes are awkward to open programmatically from an LSUIElement app.)
- `applicationShouldTerminateAfterLastWindowClosed` → `false`.
- **Main menu still matters**: an LSUIElement app shows no menu bar, but `NSApp.mainMenu` is still used to dispatch key
  equivalents while one of its windows is key. Without an **Edit** menu (Cut/Copy/Paste/Select All/Undo/Redo with
  `⌘X/⌘C/⌘V/⌘A/⌘Z/⇧⌘Z`) `⌘C/⌘V` won't work in text fields of the Settings/Translate windows. Electron installs a
  default menu with these; the Swift app must build one explicitly (plus `⌘W` Close, `⌘Q` Quit, `⌘,` Settings).
- Single instance (improvement over Electron): in `applicationWillFinishLaunching`, check
  `NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier!)` excluding
  `NSRunningApplication.current`; if another exists, post a `DistributedNotificationCenter` notification
  (e.g. `com.andreymorkovin.rekey.showSettings`) and `NSApp.terminate(nil)`. The running instance observes it and
  opens Settings. Also consider detecting the **Electron** Rekey (same bundle id if kept!) — during migration both
  could run and fight over hotkeys.
- Startup order (keep the same semantics):
  1. Load settings (spec 01), run migrations.
  2. `needsOnboarding`.
  3. If not onboarding and `!AXIsProcessTrusted()` → `AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)`.
  4. Create status item + menu.
  5. Register hotkeys; on failures show an `NSAlert` (`alertStyle = .critical`, `messageText = "Some shortcuts couldn’t be registered"`,
     `informativeText` = lines + `"\n\nAnother app may be using them. Pick different ones in Rekey Settings."`).
     Call `NSApp.activate()` first or the alert can appear behind other apps. Consider displaying shortcuts as symbols
     (`⌃⌥⇧G`) instead of raw strings — small UX improvement.
  6. Show onboarding if needed.
- Replace the bus with an `@MainActor` `AppModel`/coordinator (or `NotificationCenter`/Combine publishers) exposing:
  `settingsChanged`, `busy: Bool`, `openSettings(tab:)`.
- `applicationWillTerminate` → unregister all hotkeys (Carbon cleans up on exit anyway).
- `open-external` → `NSWorkspace.shared.open(url)` with the same `https` scheme check.

---

## 2. Global hotkeys

### 2.1 Current: accelerator format

Stored strings are **Electron accelerators**, produced by the Settings recorder (`ui/shared.js` `acceleratorFromEvent`):

- Modifier order as recorded: `Control`, `Alt`, `Shift`, `Command` (in that order), joined with `+`, then the key.
  Examples (defaults): `Control+Alt+Shift+G`, `Control+Alt+Shift+S`, `Control+Alt+Shift+E`, `Control+Alt+Shift+U`,
  translator `Control+Shift+T`, window-local language switch `Command+Left` / `Command+Right`.
- Parsing aliases accepted (`MODIFIER_ALIASES`, case-insensitive): `control|ctrl` → Control; `alt|option|altgr` → Alt;
  `shift`; `command|cmd|super|meta|commandorcontrol|cmdorctrl` → Command. Older/migrated configs
  (`promptsSettings`) may contain any of these, in any order — the parser must be order-insensitive.
  `normalizeAccelerator` canonicalises to the `Control, Alt, Shift, Command, key` order for duplicate checks.
- Key part comes from `KeyboardEvent.code` (**physical key, layout-independent**), `keyFromCode`:
  - `KeyA..KeyZ` → `A..Z`; `Digit0..9` → `0..9`; `Numpad0..9` → `num0..num9`; `F1..F24` → `F1..F24`
  - `Space`, `Enter`/`NumpadEnter` → `Return`, `Tab`, `Backspace`, `Delete`, `ArrowUp/Down/Left/Right` → `Up/Down/Left/Right`,
    `Home`, `End`, `PageUp`, `PageDown`
  - punctuation: `Minus` → `-`, `Equal` → `=`, `BracketLeft` → `[`, `BracketRight` → `]`, `Backslash` → `\`,
    `Semicolon` → `;`, `Quote` → `'`, `Comma` → `,`, `Period` → `.`, `Slash` → `/`, `Backquote` → `` ` ``
  - Parser also handles `Plus` (`Control+Shift++`).
- Recorder validation: requires Control, Alt or Command, **or** a function key alone; otherwise shows
  `"Add ⌃, ⌥ or ⌘ — a shortcut without them would block typing"`. Shift alone is not enough.
- Recorder keys: plain `Escape` → cancel; plain `Backspace`/`Delete` → clear (stores `''`); `Tab` without ⌃⌥⌘ → cancel;
  blur → cancel; modifiers only → shows partial caps + `" …"`. Prompt text `"Click to record shortcut"`;
  a11y description `"Recording. Press a key combination, or Escape to cancel"`.
- Duplicate check in the renderer (`shortcutOwner`): across actions, translator `shortcut`, `switchPrev`, `switchNext`;
  warning `"<symbols> is already used by <owner>."`.
- Display: symbols `⌃ ⌥ ⇧ ⌘` (in that order) + key; key symbols `Up ↑, Down ↓, Left ←, Right →, Return/Enter ↩,
  Escape/Esc esc, Backspace ⌫, Delete ⌦, Tab ⇥, Space "Space", Plus +, PageUp ⇞, PageDown ⇟, Home ↖, End ↘`;
  single chars uppercased. Spoken label: `"Control Option Shift S"`, empty → `"None"`.

### 2.2 Current: registration

- `shortcuts.js` `registerShortcuts()`: `globalShortcut.unregisterAll()`; clears `failures`; if `isPaused()` returns `[]`
  (nothing registered). For each action with `enabled && shortcut` → `tryRegister(shortcut, () => runAction(id))`; then
  the translator `shortcut` → `openTranslateWindow({grabSelection: true})`. Failure entries:
  `{id, name, shortcut}` (translator: `{id: 'translator', name: 'Translation window', shortcut}`).
  `tryRegister` returns `false` on `register()` false **or** a thrown exception (invalid accelerator).
- `getShortcutFailures()` returns the last list (used by Settings and `settings:get`).
- `suspendShortcuts()` = `unregisterAll()` (used while the Settings recorder listens).
- Who re-registers: `settings:save-actions`, `settings:save-translator` (via `applyChanges()`, which skips re-registering
  while suspended and returns the stale failure list), `settings:resume-shortcuts`, Settings window `closed`
  (resume if suspended), tray **Pause/Resume**.
- Startup failures → error box (§1). Failures after Pause/Resume are **not** reported (only visible in Settings).
- `switchPrev`/`switchNext` are **not global** — they're matched inside the translation window only.
- Electron's `globalShortcut` on macOS is Carbon `RegisterEventHotKey` under the hood; the key is a virtual key code,
  so hotkeys are physical-key based (with a Russian layout active, `⌃⌥⇧G` still fires on the G/П key).

### 2.3 Current: Esc during an action

`shortcut-prompt.js`: after the "working" indicator is shown, `globalShortcut.register('Escape', onEscape)` (errors
swallowed → `escapeRegistered = false`). `onEscape` = `controller.abort()`. `releaseEscape()` unregisters `'Escape'`
and is called: when nothing was selected, right after the AI request returns, at the start of `catch`, and in `finally`.
While registered, **Esc is swallowed system-wide** (the frontmost app never sees it). The indicator hint
`"esc to cancel"` is shown even if registration failed.

### 2.4 Native recommendation

**Use Carbon `RegisterEventHotKey` directly, via a small in-house `HotKeyCenter` (~150 lines), and keep the Electron
accelerator string as the persisted format.**

Why not the alternatives:

| Option | Verdict |
|---|---|
| Carbon `RegisterEventHotKey` + `InstallEventHandler(GetApplicationEventTarget(), …, kEventHotKeyPressed)` | **Recommended.** No permission needed, works in background, physical key codes (same as Electron), returns `OSStatus` so failures (`eventHotKeyExistsErr = -9878`, `eventHotKeyInvalidErr = -9879`) can be reported exactly like today. Still the API every hotkey library uses; not deprecated in practice. |
| `sindresorhus/KeyboardShortcuts` | Good recorder UI and storage, but stores shortcuts in `UserDefaults` per static `Name`, **doesn't surface registration failures** (the app's "couldn't be registered" UX would be lost), and its recorder/name model fits a fixed set of shortcuts rather than a user-editable list of actions. Usable just for its `RecorderCocoa` view if desired; verify how its recorder pauses other shortcuts. |
| `soffes/HotKey` | Thin Carbon wrapper, fine, but also hides `OSStatus`. Could be forked. |
| `CGEventTap` (`CGEvent.tapCreate`) | Requires Accessibility (to modify/consume) or Input Monitoring (listen-only), can be disabled by the system on timeouts (`kCGEventTapDisabledByTimeout`), runs on every keystroke. Overkill for hotkeys. Only consider if Carbon is ever removed. |

Implementation notes:

- `HotKeyCenter.register(_ hotkey: HotKey, id: UInt32, handler:) -> OSStatus`; keep a `[UInt32: Handler]` table;
  `unregisterAll()` calls `UnregisterEventHotKey` on all refs. Signature `OSType` e.g. `'RKEY'`.
- Install one event handler for `kEventClassKeyboard / kEventHotKeyPressed`; dispatch to main actor.
- **Accelerator → Carbon conversion** (`struct Accelerator { var keyCode: UInt32; var modifiers: UInt32 }`):
  - Modifiers: Control → `controlKey`, Alt → `optionKey`, Shift → `shiftKey`, Command → `cmdKey`.
  - Keys → `Carbon.HIToolbox` virtual key codes (ANSI positions = what `KeyboardEvent.code` represents):
    `A..Z` → `kVK_ANSI_A..Z` (note: non-alphabetical values, e.g. `kVK_ANSI_A = 0x00`, `kVK_ANSI_S = 0x01`,
    `kVK_ANSI_G = 0x05`, `kVK_ANSI_X = 0x07`, `kVK_ANSI_C = 0x08`, `kVK_ANSI_V = 0x09`, `kVK_ANSI_E = 0x0E`,
    `kVK_ANSI_T = 0x11`, `kVK_ANSI_U = 0x20` — use the constants, don't hand-type);
    `0..9` → `kVK_ANSI_0..9`; `num0..num9` → `kVK_ANSI_Keypad0..9`; `F1..F20` → `kVK_F1..kVK_F20`
    (F21–F24 have no Carbon code → treat as invalid → failure); `Space` → `kVK_Space`; `Return`/`Enter` → `kVK_Return`;
    `Tab` → `kVK_Tab`; `Backspace` → `kVK_Delete`; `Delete` → `kVK_ForwardDelete`; `Up/Down/Left/Right` →
    `kVK_UpArrow/DownArrow/LeftArrow/RightArrow`; `Home/End/PageUp/PageDown` → `kVK_Home/End/PageUp/PageDown`;
    `Escape`/`Esc` → `kVK_Escape`; `-` `kVK_ANSI_Minus`, `=` `kVK_ANSI_Equal`, `[` `kVK_ANSI_LeftBracket`,
    `]` `kVK_ANSI_RightBracket`, `\` `kVK_ANSI_Backslash`, `;` `kVK_ANSI_Semicolon`, `'` `kVK_ANSI_Quote`,
    `,` `kVK_ANSI_Comma`, `.` `kVK_ANSI_Period`, `/` `kVK_ANSI_Slash`, `` ` `` `kVK_ANSI_Grave`, `Plus` → `kVK_ANSI_Equal`
    with Shift (Electron semantics; rare — acceptable to treat as invalid).
  - Unknown key / unparsable string → registration failure (mirrors `tryRegister` catching the throw).
  - Write the inverse (`Accelerator → String`) so the native recorder writes the same canonical format
    (`Control+Alt+Shift+Command+Key`). This keeps `config.json`-compatible data, trivial migration, and lets the
    Electron and Swift builds share settings during the transition.
- **Native recorder**: an `NSView`/SwiftUI-wrapped control that, while recording, installs
  `NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged])`, reads `event.keyCode` (physical, = Carbon
  code) and `event.modifierFlags.intersection(.deviceIndependentFlagsMask)`, applies the same rules
  (Esc cancel, Backspace/Delete clear, Tab cancel, require ⌃/⌥/⌘ or F-key, partial display on `.flagsChanged`),
  and returns `nil` from the monitor to swallow keys.
- **Suspend while recording is still required natively**: a Carbon hotkey registered by Rekey fires
  `kEventHotKeyPressed` and the key-down never reaches Rekey's own window. Keep `suspend()` (unregister all) on
  record start and `resume()` (re-register, return failures) on stop / window close.
- **Esc during an action**: `RegisterEventHotKey(kVK_Escape, 0, …)` at action start, `UnregisterEventHotKey` on
  release — identical to today. Unmodified-key Carbon hotkeys are allowed. Same swallow-Esc-system-wide behavior.
  Alternative: a `CGEventTap` that only consumes Esc while running (we already need Accessibility) — not needed.
- **macOS 15+ restriction (flag)**: since macOS Sequoia, `RegisterEventHotKey` refuses/ignores shortcuts whose only
  modifiers are Option or Option+Shift (anti-keylogging change). The current recorder *accepts* `Alt+X` and
  `Alt+Shift+X`; such shortcuts presumably already fail under Electron on macOS 15+ (Electron uses Carbon too).
  Natively: tighten the recorder to require ⌃ or ⌘ (or an F-key), with a clear message, and treat existing Alt-only
  shortcuts as failures. **Verify on the target macOS (27).**
- Conflict detection with other apps is partial: Carbon reports conflicts with other Carbon hotkeys (README's
  "the other instance of Rekey" case), but **not** with system symbolic hotkeys (Spotlight, input-source switching,
  Mission Control) or app menu shortcuts. Optional: warn in the recorder by reading system shortcuts via
  `CopySymbolicHotKeys` (what KeyboardShortcuts does).

---

## 3. The action flow (`shortcut-prompt.js` + `utils.js`)

### 3.1 Constants and user-visible strings

| Constant | Value | Where | Purpose |
|---|---|---|---|
| pre-keystroke delay | **800 ms** | `utils.getHighlightedText` | let the user release the hotkey's modifiers before `⌘X/⌘C` (CLAUDE.md: 300 ms and `keystroke` variants failed) |
| post-copy delay | **200 ms** | `utils.getHighlightedText` | wait for the target app to write the clipboard before reading |
| `RESTORE_CLIPBOARD_DELAY_MS` | **600 ms** | `shortcut-prompt.js` | wait after `⌘V` before restoring the old clipboard (target reads the pasteboard asynchronously) |
| indicator `FADE_MS` | 180 ms | `indicator.js` | fade-out before `hide()` |
| indicator `AUTO_HIDE_MS` | 1500 ms | `indicator.js` | done / copied / empty states |
| indicator `ERROR_HIDE_MS` | 12000 ms | `indicator.js` | error state (waits for a click) |
| onboarding AX poll | 1000 ms | `ui/onboarding.html` | `setInterval(checkAccessibility, 1000)` |
| `LIST_TIMEOUT_MS` | 15000 ms | `providers.js` | model-list/key check only |
| AI request timeout | **none** | `providers.js` `ask` | an action can hang until `Esc` (see §10) |
| implicit | ~50–200 ms per `osascript` spawn | `utils.pressMacShortcut` | each keystroke costs a process launch + AppleScript compile; effectively added to every delay above |

Key codes used (`pressMacShortcut`, physical, layout-independent): `x: 7, c: 8, v: 9, a: 0, z: 6, y: 16`
(only x/c/v are used). Script: `tell application "System Events" to key code <N> using {command down}`
run via `execFile('osascript', ['-e', script])`. On failure the thrown `Error.message` is osascript's trimmed stderr,
e.g. `osascript is not allowed to send keystrokes. (1002)` or `… Not authorized to send Apple events to System Events. (-1743)`.

Indicator states set by the flow:

| When | `kind` | label | hint | button |
|---|---|---|---|---|
| start | `working` | action name | `esc to cancel` | — |
| nothing selected | `empty` | `Select some text first` | — | — |
| replace done | `done` | `Replaced` | `⌘Z to undo` | — |
| copy done | `copied` | `Copied to clipboard` | — | — |
| window mode | (indicator hidden, result window opens) | | | |
| canceled | (indicator hidden) | | | |
| error | `error` | `shortErrorText(error)` | — | `Settings` / `Fix` / `Details` |

`shortErrorText` strings (from `providers.js`, `<name>` = provider short name: OpenAI / Anthropic / Google / DeepSeek):
`Add your <name> API key`, `API key rejected`, `<name>: out of credit`, `Too many requests — try again`,
`Model not available`, `<name> is overloaded — try again`, `Needs Accessibility access`, `Needs Automation access`,
`No connection to <name>`, `Request failed`.

### 3.2 Step by step (`runAction(actionId)`)

1. If an action is already `running` → **return silently** (one at a time; second hotkey press ignored).
2. Look up the action by id (fresh from store); missing → return.
3. `general = getGeneral()`; `replace = action.mode === 'replace'`; new `AbortController`; `running = {controller}`;
   `bus.emit('busy', true)` (tray icon → busy).
4. `await showIndicator({kind: 'working', label: action.name, hint: 'esc to cancel'})` (records cursor position as anchor).
5. Register global `Escape` → `controller.abort()`.
6. **Grab** — `getHighlightedText({copy: !replace})`:
   1. `previous = await snapshotClipboard()` (all items × all types, plus plain text; see spec 01 §4.3).
   2. `clipboard.clear()` — so "nothing selected" is detectable.
   3. `await delay(800)`.
   4. `pressMacShortcut(copy ? 'c' : 'x', ['command down'])` → `⌘X` in replace mode, `⌘C` in copy/window modes.
   5. `await delay(200)`.
   6. On keystroke error: `restoreClipboard(previous)` and rethrow (→ step 12, `cut` is still `false`).
   7. `text = await clipboard.readText()`; if empty → `restoreClipboard(previous)`, return `{text: '', previous}`.
7. If `!grabbed.text`: release Esc; if not aborted → indicator `empty` "Select some text first"; else hide indicator; return.
8. `cut = replace` (the selection is now removed from the document in replace mode).
   If **not** replace → `restoreClipboard(previous)` immediately (copied selection not needed on the clipboard).
9. If `controller.signal.aborted` → throw `Error('Canceled')` with `code = 'CANCELED'`.
10. `prompt = replacePlaceholder(action.prompt, text)` (`%text%`, literal); `result = await ask(prompt, {signal})`;
    release Esc.
11. Result by mode:
    - **replace**: `await clipboard.writeText(result)` ("must finish before Cmd+V") → `pasteFromClipboard()` (`⌘V`)
      → `cut = false` → indicator `done` "Replaced" / "⌘Z to undo" → if `general.restoreClipboard`:
      `delay(600)` → `restoreClipboard(previous)`. If `restoreClipboard` is off, the **result** stays on the clipboard
      and the user's previous clipboard is lost.
    - **copy**: `clipboard.writeText(result)` → indicator `copied` "Copied to clipboard". (The original clipboard is
      intentionally replaced.)
    - **window**: `hideIndicator()` → `showResultWindow({title: action.name, text: result})`.
    - Then if `general.playSound` → `playDoneSound()` (`afplay /System/Library/Sounds/Glass.aiff`).
12. `catch (error)`:
    - release Esc.
    - If `cut` (replace mode, selection was cut, no paste yet): **paste back** — `pasteFromClipboard()` (the cut text is
      still on the clipboard, since nothing else wrote to it), then if `restoreClipboard`: `delay(600)` +
      `restoreClipboard(previous)`. Paste-back errors are only logged (`'Could not paste the original text back:'`).
      The error text is **never** pasted into the document.
    - `CANCELED` → `hideIndicator()`, return.
    - Else log `'Hotkey request failed:', error.message` (never the raw axios error — contains the API key) and
      `reportError(error)`.
13. `finally`: release Esc; `running = null`; `bus.emit('busy', false)`.

`reportError(error)`:
- `isPermission` = `/1002|not allowed to send keystrokes|-1743|not authori[sz]ed to send apple events/i` on message.
- key error (`NO_API_KEY` or HTTP 401) or model error (404 / `model_not_found|not_found_error|model not exist|model .*not (found|supported)`)
  → button **Settings** → `bus.emit('open-settings', 'general')`.
- permission → button **Fix** → `showHotkeyError(error)` (dialog with "Open System Settings").
- else → button **Details** → `showHotkeyError(error)`.
- `showIndicator(...)` returns `false` when the indicator is disabled in Settings → fall back to `showHotkeyError(error)`.

`showHotkeyError(error)` — `dialog.showMessageBox({type: 'error', message: title, detail, buttons, defaultId: 0})`:

| Match | Title | Detail | Buttons → action |
|---|---|---|---|
| `/1002\|not allowed to send keystrokes/i` | `Rekey needs Accessibility access` | `To read the selected text and paste the result, Rekey must be allowed in System Settings → Privacy & Security → Accessibility.\n\nIf it is already listed, turn it off and on again (or remove it with "−" and add it back) — macOS ties the permission to a specific build.\n\n<message>` | `Open System Settings` → `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`, `OK` |
| `/-1743\|not authori[sz]ed to send apple events/i` | `Rekey needs permission to control System Events` | `Allow Rekey → System Events in System Settings → Privacy & Security → Automation.\n\n<message>` | `Open System Settings` → `…?Privacy_Automation`, `OK` |
| key error | `Add your <name> API key` (`NO_API_KEY`) / `<name> rejected the API key` | `<message>` | `Open Settings` → Settings › General, `OK` |
| other | `Rekey request failed` | `<message>` | `OK` |

Entry points into `runAction`: the action's global hotkey, and clicking the action in the tray menu (status-item menus
don't activate an LSUIElement app, so the previously frontmost app still receives `⌘X`; the 800 ms delay also covers
the menu closing).

Translation-window grab (`openTranslateWindow({grabSelection: true})`) reuses `getHighlightedText({copy: true})`
(same 800 + 200 ms) and then `restoreClipboard(previous)` if text was found; errors are logged and the window opens
empty. **It does not share the `running` guard** — a translator grab and an action can overlap on the clipboard.

### 3.3 Native recommendation

#### Keystrokes: post `CGEvent`s instead of `osascript`

- Recommended: `CGEvent(keyboardEventSource:virtualKey:keyDown:)` + `.post(tap: .cghidEventTap)` (or `.cgSessionEventTap`).
  Needs **only Accessibility** — no Automation/System Events consent, no `-1743` path, no
  `NSAppleEventsUsageDescription`, no `com.apple.security.automation.apple-events` entitlement. Removes the
  ~50–200 ms process-spawn per keystroke.
- Mirror what System Events does for `key code 9 using {command down}`: post the full sequence
  `⌘ down (kVK_Command, flags .maskCommand)` → `V down (flags .maskCommand)` → `V up (flags .maskCommand)` →
  `⌘ up (flags [])`, with a few ms between events if needed. Some apps (Chromium/Electron apps, terminals, games, remote
  desktops) only honour shortcuts if the modifier key events are present, not just the flag.
- Event source: `CGEventSource(stateID: .combinedSessionState)` (or `.hidSystemState`). Set `event.flags` explicitly to
  exactly `.maskCommand` so any still-held ⌃⌥⇧ from the hotkey don't leak into the synthetic event. Optionally
  `source.setLocalEventsFilterDuringSuppressionState([.permitLocalMouseEvents, .permitSystemDefinedEvents], state: .eventSuppressionStateSuppressionInterval)`
  (pattern used by clipboard managers such as Maccy) so the user's own keys don't interleave.
- **Silent failure**: unlike osascript, `CGEvent.post` without Accessibility **drops the event silently** — no error.
  The native flow must check `AXIsProcessTrusted()` (and/or `CGPreflightPostEventAccess()`, macOS 10.15+) **before**
  posting and raise a typed `RekeyError.accessibilityDenied` (the native equivalent of `1002`). Without this check the
  user sees "Select some text first" instead of a permission error.
- Key codes: keep physical `kVK_ANSI_X/C/V` (parity with current behavior and with System Events `key code`).
  Known limitation (same today): on layouts that move letters *and* don't use a "⌘-QWERTY" variant (pure Dvorak,
  AZERTY for some keys) `⌘` + physical V is not "paste". Optional improvement: resolve the virtual key whose
  character is `v`/`x`/`c` in the current ASCII-capable layout (`TISCopyCurrentASCIICapableKeyboardLayoutInputSource`
  + `UCKeyTranslate`), falling back to ANSI codes.
- Keep an AppleScript fallback **only** behind a debug flag if desired; don't ship it by default (it reintroduces the
  Automation permission and the entitlement).

#### Reading the selection

- Default: keep the clipboard round-trip (`⌘X` for replace, `⌘C` for copy/window/translator). It works in every app
  and keeps `⌘Z` undo semantics in replace mode (cut + paste = two undoable edits handled by the target app).
- Optional fast path (phase 2, copy/window/translator only): `AXUIElementCreateSystemWide()` →
  `kAXFocusedUIElementAttribute` → `kAXSelectedTextAttribute`. Avoids touching the clipboard and the 800 ms wait,
  but is unreliable in Electron/Chromium apps (often needs `AXEnhancedUserInterface`/`AXManualAccessibility`), Java,
  some editors and terminals; returns empty for secure fields. Must fall back to `⌘C` when it returns nil/empty.
  Do **not** use `AXUIElementSetAttributeValue(kAXSelectedTextAttribute)` for replace — it bypasses the app's undo
  stack in many apps and fails silently in others.

#### Clipboard

- `NSPasteboard.general`. Snapshot: for each `pasteboardItems` item, for each `types` → `data(forType:)`; store
  `[[NSPasteboard.PasteboardType: Data]]` plus `changeCount`. Restore: `clearContents()` then `writeObjects` with new
  `NSPasteboardItem`s; if no items, `clearContents()` (mirrors Electron's "text else clear"). Caveats: promised/lazy
  data (file promises, some app-private types) can't be snapshotted faithfully; very large images cost memory.
- NSPasteboard calls are synchronous — the "await before ⌘V" concern from Electron disappears, but the *target*
  app's asynchronous read does not.
- Improvement to "nothing selected" detection: record `changeCount` after `clearContents()`, post `⌘X/⌘C`, then
  **poll** `changeCount` every ~10–20 ms up to a deadline (e.g. 300–500 ms) instead of a fixed 200 ms. Unchanged →
  nothing selected (or the app refused). This is faster in the common case and more tolerant of slow apps.
- Mark transient writes so clipboard managers ignore them: write the result with an extra
  `org.nspasteboard.TransientType` (and/or `org.nspasteboard.AutoGeneratedType`) marker; consider also for the
  restore. Optional, but nice for users of Maccy/Paste/Raycast clipboard history.
- Paste-back after error: today it blindly sends `⌘V` assuming the cut text is still on the clipboard. Natively, store
  the cut text, and before paste-back verify `changeCount` hasn't changed since the cut; if it has (user copied
  something meanwhile), re-write the cut text first.

#### Which timing constants are still needed natively

| Constant | Still needed? | Reasoning |
|---|---|---|
| 800 ms before `⌘X/⌘C` | **Yes in some form.** | The problem is physical: the user's fingers still hold ⌃⌥⇧ from the hotkey; the target app sees the real modifier state (`NSEvent.modifierFlags` / `CGEventSourceFlagsState(.combinedSessionState)`) and may treat `⌘X` as `⌃⌥⇧⌘X`. Setting explicit flags on the CGEvent helps for apps that read event flags, but not for apps that query the global state. Recommended: **wait until all modifiers are released** — poll `CGEventSource.flagsState(.combinedSessionState)` every ~10 ms until none of `.maskControl/.maskAlternate/.maskShift/.maskCommand` is set, then add a short settle delay (~50 ms), with a max wait (~800–1000 ms) after which proceed anyway. Start by keeping the 800 ms constant for parity and switch only after manual tests in several apps (TextEdit, Notes, Mail, Safari, Chrome, Slack, VS Code, Terminal, Word). Note the old 800 ms effectively was 800 ms + osascript startup. For tray-menu-triggered runs, no modifiers are held but the menu must finish closing (keep ≥150–200 ms). |
| 200 ms after `⌘X/⌘C` | Replace with `changeCount` polling (above). | The target app writes the pasteboard asynchronously; a fixed wait is a guess. |
| 600 ms before restoring the clipboard | **Yes.** | Apps read the pasteboard when they process the `⌘V` event, asynchronously; native posting is *faster* than osascript (which returned only after its events were delivered), so if anything restore risk grows. Keep 600 ms (make it a named constant); consider waiting for the modifier-up event to be posted + 600 ms. There is no reliable signal that the target app has finished reading. |
| between `writeString(result)` and `⌘V` | ~0 ms | `NSPasteboard.setString` is synchronous. A few ms of slack is harmless. |
| indicator timings (180/1500/12000) | Yes, UI only | Port as-is. |

#### Concurrency model (native)

- One `@MainActor final class ActionRunner` with `var current: Task<Void, Never>?`; second trigger while running →
  ignore (parity). Route the **translator grab through the same serial executor/lock** so two clipboard round-trips
  never overlap (fixes the current overlap).
- Cancellation: `Task.cancel()` from the Esc hotkey; network via `URLSession` async APIs (cancellation propagates).
  Check `Task.isCancelled` at the same points as today (after grab, before paste).
- Add a request timeout for actions (today: none). Suggest 60 s (`URLRequest.timeoutInterval`) → error
  "No connection to <name>"/"Request failed".
- Error model: `enum RekeyError { case accessibilityDenied, noApiKey(provider), canceled, http(status, apiCode, message, provider), network(...) }`
  — replace the current regex-on-message permission detection (`1002`, `-1743`) with typed cases. `-1743`
  (Automation) disappears entirely with CGEvent posting.
- Error UI natively: indicator button handlers (`Settings` → open Settings/General, `Fix` → open Accessibility pane
  directly is better than a dialog, `Details` → `NSAlert`). `NSAlert` mapping: `type: 'error'` → `.critical`;
  `message` → `messageText`; `detail` → `informativeText`; buttons in the same order (first = default/Return).
  Call `NSApp.activate()` before `runModal()` (LSUIElement app).
- Sound: `NSSound(named: "Glass")?.play()`.

---

## 4. Indicator pill (`indicator.js` + `ui/indicator.html`)

### 4.1 Current

- One reusable `BrowserWindow`: initial `240×54`, `show: false, frame: false, transparent: true, hasShadow: false,
  resizable/movable/minimizable/maximizable/fullscreenable: false, focusable: false, skipTaskbar: true,
  alwaysOnTop: true, acceptFirstMouse: true, type: 'panel'`; `setAlwaysOnTop(true, 'pop-up-menu')`;
  `setVisibleOnAllWorkspaces(true, {visibleOnFullScreen: true})`. **Must never take focus** — otherwise `⌘V` lands in it.
- `showIndicator(state)`: returns `false` immediately if `general.showIndicator` is off. Clears hide timer; stores
  `onClick`. Anchor = `screen.getCursorScreenPoint()` if the pill is not visible **or** `kind === 'working'` (later
  states reuse the original anchor so the pill doesn't jump). Sends `indicator-state {kind, label, hint, button}`; the
  page re-renders, measures `#wrap`, sends `indicator-size {width, height}`; main then places it and
  `showInactive()`s it if not visible. Auto-hide: `error` → 12000 ms; any non-`working` → 1500 ms.
- `hideIndicator()`: clears timer and click handler; sends `indicator-hide` (page sets `.fade`, opacity transition
  `.18s ease`), then after `FADE_MS = 180` → `win.hide()`.
- Placement (top-left-origin screen coords, `MARGIN = 10`, `CURSOR_OFFSET = 14`): `display = getDisplayNearestPoint(anchor)`,
  `area = display.workArea`; `x = anchor.x - 10`, `y = anchor.y + 14 - 10`; clamp `x` to `[area.x, area.x + area.width - width]`;
  if `y + height > area.bottom` → `y = anchor.y - 14 - height + 10` (above the cursor); `y = max(y, area.y)`.
- Click: the whole pill sends `indicator-click` only when a button is visible; main hides the pill and calls the
  stored handler.
- Visual (from `indicator.html`): wrap padding 10 px (shadow room); pill `inline-flex`, gap 10 px, height 34 px,
  padding `0 12px 0 10px` (`0 6px 0 10px` with a button), radius 17 px, background `rgba(28,28,30,.92)`, text `#FFFFFF`,
  shadow `0 4px 12px rgba(0,0,0,.30)`, font system 13 px, label weight 600, hint `#C7C7CC` 12 px, button height 24 px,
  padding `0 10px`, 12 px weight 500; icon 16×16. Same dark pill in light and dark mode.
  Icons: working = spinning ring (white arc on 25% white circle); done = green check `#4CD964`; copied = white
  copy glyph; error = orange triangle `#FF9F0A`; empty = grey lines `#C7C7CC`.

### 4.2 Native

- `final class IndicatorPanel: NSPanel` with
  `styleMask: [.borderless, .nonactivatingPanel]`, `backing: .buffered`, `defer: true`;
  `override var canBecomeKey: Bool { false }`, `override var canBecomeMain: Bool { false }`;
  `isOpaque = false`, `backgroundColor = .clear`, `hasShadow = false` (draw the shadow in the view, or `true` and drop
  the 10 px margin — then remove `MARGIN` from the placement math), `level = .popUpMenu`,
  `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`,
  `hidesOnDeactivate = false`, `isReleasedWhenClosed = false`, `becomesKeyOnlyIfNeeded = true`,
  `isMovable = false`, `ignoresMouseEvents = false` only while a button is shown (else `true`, so it never intercepts
  clicks meant for the document).
- Show with `orderFrontRegardless()` (never `makeKeyAndOrderFront`, never `NSApp.activate`). Hide with
  `NSAnimationContext` `animator().alphaValue = 0` over 0.18 s, then `orderOut(nil)`.
- Content: SwiftUI `NSHostingView` (pill = `HStack(spacing: 10)` in a `Capsule` with `.ultraThin`-like fixed dark
  fill `Color(red: 28/255, green: 28/255, blue: 30/255).opacity(0.92)`); spinner = `ProgressView().controlSize(.small)`
  tinted white or a rotating arc. Size from `hostingView.fittingSize` — no async "report size" round-trip needed.
- The clickable error button inside a never-key panel: make the hosting view (or a wrapper `NSView`) return `true` from
  `acceptsFirstMouse(for:)` and handle the click on mouse-down/up for the whole pill (parity: whole pill is clickable).
  Verify SwiftUI `Button` fires in a non-key `.nonactivatingPanel` panel; if not, use a plain `NSView` with
  `mouseDown`.
- Placement: anchor `NSEvent.mouseLocation` (bottom-left origin, global). Screen = `NSScreen.screens.first { NSMouseInRect(anchor, $0.frame, false) }`,
  area = `screen.visibleFrame`. Convert the formula: below-cursor means `origin.y = anchor.y - 14 - height + 10`
  (bottom-left coordinates); if `origin.y < area.minY` → above: `origin.y = anchor.y + 14 - 10`; clamp x to
  `[area.minX, area.maxX - width]` and y to `≤ area.maxY - height`.
- Expose `func show(_ state: IndicatorState) -> Bool` (false when disabled) and `hide()`, with the same timers
  (`Task.sleep` or `DispatchWorkItem`, cancel on each new state).

---

## 5. Menu bar (`tray.js`)

### 5.1 Current

- Icon: `trayTemplate.png` (+`@2x`), 18×18 pt template images (black + alpha; macOS recolors). Busy:
  `trayBusyTemplate.png` (+`@2x`). Generated by `scripts/draw-tray-icons.swift`:
  idle = front speech bubble with knocked-out "A" over back bubble with knocked-out "Я", clear 1.1 pt gap;
  busy = open clock-arc (radius 6.8, line 1.6, round caps) with arrow head and two hands.
- Tooltip: `Rekey — working…` while busy, else `Rekey (paused)` when paused, else `Rekey`.
- Menu (rebuilt by `refreshTrayMenu()` on `settings-changed`, Pause/Resume):
  1. Header item: label `Rekey`, sublabel = status: `Paused` | `No API key — click to add` | `Ready · <model>`
     (model of the active provider); icon = `icon.png` scaled to 26 pt (1x + 2x reps); click → Settings › General.
  2. separator
  3. Section header `Actions`
  4. One item per **enabled** action: label = name, accelerator shown (display only, `registerAccelerator: false`);
     click → `runAction(id)`. If none: disabled `No actions enabled`.
  5. `Edit Actions…` → Settings › Actions
  6. separator
  7. `Translation Window` (translator shortcut shown) → `openTranslateWindow()` (**no** selection grab)
  8. `Settings…` (`⌘,` display) → Settings › General
  9. separator
  10. `Pause Rekey` / `Resume Rekey` (tooltip `Turn all Rekey shortcuts off until you resume` /
      `Turn the shortcuts back on`) → `setPaused(!paused)`, `registerShortcuts()`, `refreshTrayMenu()`
  11. `Quit Rekey` (`⌘Q` display) → quit.
  Actions with no shortcut still appear (no accelerator shown).

### 5.2 Native

- `NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)`; `button.image = NSImage(named: "trayTemplate")`
  with `isTemplate = true` (asset catalog "Render As: Template Image" does it); `button.toolTip`.
  Busy: swap `button.image`. Optional nicety: `button.appearsDisabled` when paused.
- Icons: either ship the PNGs from `draw-tray-icons.swift` in an asset catalog (1x/2x), or port the drawing
  functions into the app and build `NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in drawIdle(...) ; return true }`
  with `isTemplate = true` — resolution independent; the script is already Swift/AppKit, so the code moves almost
  verbatim (replace the bitmap-rep context with the drawing handler's current context). Same for the app icon
  (`draw-icon.swift`, 1024 px source → asset catalog `AppIcon`).
- Menu: assign `statusItem.menu` and rebuild lazily in `NSMenuDelegate.menuNeedsUpdate(_:)` (always fresh; no need
  to listen for `settings-changed` except for the tooltip/icon).
  - Header with status: macOS 14.4+ `NSMenuItem.subtitle`; for macOS 13 fallback use `attributedTitle` with two
    lines (title + secondary-colored small status). Icon: `NSApp.applicationIconImage` resized to 26×26 pt.
  - `Actions` header: `NSMenuItem.sectionHeader(title:)` (macOS 14+); fallback: disabled item with small caps font.
  - Shortcut display: `item.keyEquivalent` + `item.keyEquivalentModifierMask` from the parsed accelerator (letters
    lowercase; arrows → `String(UnicodeScalar(NSLeftArrowFunctionKey)!)` etc.; `F1` → `NSF1FunctionKey`). Key
    equivalents in a status menu only fire while the menu is open — harmless; the Carbon hotkey stays the real trigger.
  - `Settings…` `⌘,`, `Quit Rekey` `⌘Q` (`NSApp.terminate`).
- The README's minimum is macOS 13 — decide the Swift deployment target (14 simplifies `sectionHeader`,
  `SMAppService` is 13+, `NSApp.activate()` without args is 14+).

---

## 6. Windows and IPC

All four content windows share: `titleBarStyle: 'hidden'` (native traffic lights over web content), title bar drawn in
HTML (`.titlebar` = 30 px; `.titlebar.tall` = 38 px with a bottom separator; `-webkit-app-region: drag`),
`fullscreenable: false`, background colour chosen at creation from `nativeTheme.shouldUseDarkColors`, `show: false`
until `ready-to-show`, then `show()` + `app.focus({steal: true})`. All are **single instances**: a second open focuses
the existing one (and pushes new data). Light/dark follows the system.

### 6.1 Window table (current)

| Window | Size / min | Resizable | Traffic lights | Titlebar | Background dark / light | Single-instance behavior |
|---|---|---|---|---|---|---|
| Result (`result.html`) | 560×400 / 380×240 | yes | `{x: 12, y: 13}` | tall 38 px, text = action name (fallback `Result`); `document.title` = name or `Rekey` | `#1F1F21` / `#F2F2F4` | sends `result-data`, `show()`, `focus()`, steal focus |
| Translate (`translate.html`) | 640×560 / 460×420 | yes | `{x: 12, y: 13}` | tall 38 px, `Translate` | `#1F1F21` / `#F2F2F4` | see §6.3 |
| Onboarding (`onboarding.html`) | 720×520 | no (also not minimizable/maximizable) | `{x: 12, y: 9}` | 30 px, empty | `#232325` / `#F7F7F9` | focus existing |
| Settings (`settings.html?tab=…`) | 760×560 / 680×500 | yes | `{x: 12, y: 9}` | 30 px toolbar with window title = tab name + tabs | `#2A2A2C` / `#EBEBED` | sends `settings-tab`, show, focus; unknown tab → `general` |

### 6.2 Native window chrome

- `NSWindow(contentRect:styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], …)`
  (onboarding: drop `.resizable`/`.miniaturizable`, hide zoom button via `standardWindowButton(.zoomButton)?.isHidden`),
  `titlebarAppearsTransparent = true`, `titleVisibility = .hidden`, `isMovableByWindowBackground` where the HTML
  used drag regions (or rely on the titlebar area), `collectionBehavior` add `.fullScreenNone` (≙ `fullscreenable: false`),
  `isReleasedWhenClosed = false`, `contentMinSize` per table, `setFrameAutosaveName` (improvement: remember position).
- Title bar heights: 38 pt ≈ an empty `NSToolbar` with `toolbarStyle = .unifiedCompact` (gives a taller titlebar and
  re-centers the traffic lights); 30 pt ≈ default titlebar (28 pt). Exact `trafficLightPosition` (12, 13)/(12, 9)
  requires moving `standardWindowButton(...)` frames and re-applying on every resize/`windowDidLayout` — fragile;
  **recommend accepting native default positions** unless the design canvas demands pixel parity. SwiftUI equivalent:
  `.windowStyle(.hiddenTitleBar)` + `.windowToolbarStyle(.unifiedCompact)`.
- Background colours: use asset-catalog colours with light/dark variants (values above); with SwiftUI, apply to the
  root view (`.background(Color("WindowBackground"))`), including under the titlebar.
- Activation ("steal focus"): `NSApp.activate()` (macOS 14+, cooperative) / `NSApp.activate(ignoringOtherApps: true)`
  (≤13) then `window.makeKeyAndOrderFront(nil)`. Under macOS 14+ cooperative activation the request can be
  refused; activation triggered from a Carbon hotkey event or a status-menu click usually succeeds — **test**. Fallback:
  `window.orderFrontRegardless()`.
- Single-instance: each window has a controller held by the app coordinator (`ResultWindowController.shared`,
  etc.); `show(...)` updates the view model and brings the existing window forward. Close = `orderOut` / `close`
  with `isReleasedWhenClosed = false`.
- Esc to close (result, translate): `cancelOperation(_:)` override in the window/content or `.keyboardShortcut(.cancelAction)`
  on a hidden button; SwiftUI `.onExitCommand`.

### 6.3 Translation window behavior (`translate-textarea.js` + `ui/translate.html`)

Opening (`openTranslateWindow({grabSelection})`):
1. If `opening` → return (re-entrancy guard).
2. If the window exists **and is focused** → return ("the hotkey just keeps it there"; no new grab).
3. If `grabSelection` (only from the global hotkey; the tray item passes nothing): `getHighlightedText({copy: true})`;
   if text → `restoreClipboard(previous)`; on error log `'Could not copy the selection for the translation window:'` and continue with empty text.
4. Existing window → if text, send `translator-fill {text, translate: true}`; `show()`, `focus()`, steal focus.
5. Else create (640×560…), on `ready-to-show` send `translator-fill` (if text), show, steal focus. `closed` → null.

Renderer behavior:
- Loads prefs via `translator:get` → `{languages, selectedLanguage, switchPrev, switchNext}`; selected =
  saved one if still in the list, else first. Re-fetches on every window `focus` event (Settings may change them).
- Language buttons form a radio group (`role=radio`, roving tabindex). With no languages: link
  `Add languages in Settings` → `translator:open-settings` (→ Settings › Translator).
- `selectLanguage(lang)`: no-op if same; persists via `translator:select-language`; re-renders; **re-translates if a
  translation exists (`translatedFor`) and the source is non-empty**.
- Keys (document `keydown`):
  - `Escape` → close window.
  - `⌘↩` (`metaKey && key === 'Enter'`) → translate.
  - `switchPrev` / `switchNext` accelerators (default `Command+Left` / `Command+Right`) → previous/next language;
    matching is exact (all four modifier states equal, physical key via `event.code`); no wrap-around at list ends.
    These consume `⌘←/⌘→`, so the text field loses line-start/end movement (documented in README).
  - `⌘⌥C` (`metaKey && altKey && code === 'KeyC'`) → copy translation.
  - In the language group: plain `←/→` (no ⌥/⌘) moves selection and focus.
- `translate()`: trims source; empty → focus source; no language → return. `requestId` increments, stale replies are
  dropped. Shows `Translating…` with spinner; disables Translate button. Detection runs in parallel when the source
  text changed: `translator:detect {text}` → `Detected: <Language>`.
  Reply errors: `NO_API_KEY` → `Add your <provider> API key in Settings → General.`; 401 →
  `<provider> rejected the API key. Check it in Settings → General.`; else `Translation failed: <error>`. Placeholder
  `Translation appears here`. Copy → `navigator.clipboard.writeText`, button label `Copied`, pane flash animation;
  label resets to `Copy` on the next result.
- `translator-fill`: waits for prefs; sets source text, focuses it with caret at end, auto-translates when `translate: true`.
- Speak buttons: source (`type 'input'`) and translation (`type 'translated'`); speech stopped on unload.
- No cancel for translation requests (closing the window doesn't abort the request).
- Detect prompt (exact): `'Name the language of the text below in English, one or two words, nothing else.\n\nText: ' + text.slice(0, 400)`;
  answer sanitized: trim, remove `.!"'«»`, first line; returned only if ≤ 30 chars; errors → `''`.
- Translate prompt: `preferencesTextareaTranslator.prompt` with `%text%` and `%lang%` replaced (regex-global, function
  replacer → literal). Default: `Translate the following text to %lang% language and return only the translation. Text to translate: %text%`.

Native: `TranslateViewModel` (`@Observable`) with `languages`, `selected`, `source`, `state: .idle | .working | .result(String) | .error(String)`,
`detected`, `requestTask` (cancel the previous one instead of `requestId` — improvement: also cancel on window close).
Key handling: `NSEvent.addLocalMonitorForEvents(matching: .keyDown)` scoped to this window (check `event.window === window`),
compare `event.keyCode` + `modifierFlags.intersection([.control, .option, .shift, .command])` with the parsed
`switchPrev/switchNext` accelerators (same parser as §2.4); this also intercepts `⌘←/⌘→` before the `NSTextView`.
`⌘↩` and `⌘⌥C` via `.keyboardShortcut` or the same monitor.

### 6.4 Result window (`result-window.js` + `ui/result.html`)

`showResultWindow({title, text})`: stores `current`; existing window → `result-data` + show/focus/steal; else create.
Renderer: `result:get` on load, title = name or `Result`, text in a selectable block, Copy (label → `Copied`),
Speak (`type 'result'`), close button, Esc closes, speech stopped on unload.
Native: `ResultViewModel { title, text }`; `Text(text).textSelection(.enabled)` in a `ScrollView`, or a read-only
`NSTextView` for long texts.

### 6.5 Onboarding (`onboarding.js` + `ui/onboarding.html`)

Three steps, dots `Step N of 3`, Back hidden on step 0; Next label `Get started` → `Continue` → `Finish`.
- Step 0: intro; example shortcut = first enabled action with a shortcut (key caps, large) + text
  `press a shortcut, e.g. “<action name>”`, else `Press a shortcut`.
- Step 1: provider `<select>` (changing it calls `onboarding:set-provider`, which **makes it the active provider**),
  key field (placeholder = provider's `keyPlaceholder`, or `••••••••••••<last4>` if a key exists), link to `keyUrl`.
  Next disabled unless a key is typed or one is already saved. Enter submits. Typed key → `Checking…` →
  `onboarding:set-key`: validated with `listModels`; 401 → `<Provider> rejected this key. Check that it was copied whole.`;
  other errors (offline) → saved anyway. Success: `Key saved`; existing: `A key is already saved`.
- Step 2: Accessibility — polls `onboarding:accessibility` every 1000 ms: `Access allowed` / `Waiting for permission…`;
  button sends `settings:open-accessibility` (prompts + opens the pane). **Finish is allowed without the permission.**
- Finish → `onboarding:finish` → `setOnboardingDone()`, `settings-changed`, close.
- Closing the window early: if the active provider has a key → `setOnboardingDone()`; otherwise it reappears next launch.
Native: `OnboardingViewModel` with `step`, a `Timer.publish(every: 1)` (or `Task` loop) polling `AXIsProcessTrusted()`
while on step 2. (Optional: also observe the undocumented distributed notification `com.apple.accessibility.api`, but
keep polling as the source of truth.)

### 6.6 Settings window (`settings.js`)

Tabs `general | actions | translator`; single window; `closed` → resume shortcuts if suspended. Saves immediately
(no Save button). Contents/validation are covered by spec 01 + the UI spec; the OS-relevant parts:
- Open at login switch → §9.
- Accessibility status `Allowed` / `Not allowed` with an open button (`settings:open-accessibility`) hidden when allowed.
- Shortcut recorders (§2.1, §2.4) with suspend/resume; per-action "couldn't be registered" marker from `failures`.

### 6.7 Complete IPC inventory (= internal API for Swift view models)

R→M = renderer to main; M→R = main pushes to a window. `invoke` = request/response (`ipcMain.handle`);
`send` = fire-and-forget (`ipcMain.on`). `KeyHint = {hasKey: Bool, last4: String}`.
`Failure = {id, name, shortcut}`. `Action = {id, name, shortcut, prompt, mode: 'replace'|'copy'|'window', enabled}`.

| Channel | Kind | Payload → Reply | Owner / effect |
|---|---|---|---|
| `open-external` | send R→M | `url: String` | `main.mjs`: open in browser if `https://` (used by every window's links via `shared.js`) |
| `indicator-state` | M→R | `{kind, label, hint, button}` | indicator page render |
| `indicator-hide` | M→R | — | start fade |
| `indicator-size` | send R→M | `{width, height}` | place + `showInactive()` |
| `indicator-click` | send R→M | — | hide + run stored handler |
| `result:get` | invoke | — → `{title, text}` | result window initial data |
| `result-data` | M→R | `{title, text}` | update existing result window |
| `translator:get` | invoke | — → `{languages: [String], selectedLanguage, switchPrev, switchNext}` | |
| `translator:select-language` | send | `String` | persist `selectedLanguage` |
| `translator:translate` | invoke | `{text, language}` → `{ok: true, text}` \| `{ok: false, error: message, code, status, provider: displayName}` | |
| `translator:detect` | invoke | `{text}` → `String` (`''` on failure) | |
| `translator:open-settings` | send | — | Settings › Translator |
| `translator-fill` | M→R | `{text, translate: true}` | fill + auto-translate |
| `onboarding:get` | invoke | — → `{exampleShortcut, exampleAction, providers: [{id, name, keyPlaceholder, keyUrl}], provider, apiKey: KeyHint, accessibility: Bool}` | |
| `onboarding:set-provider` | invoke | `provider` → `{apiKey: KeyHint}`; throws `Unknown AI provider: <id>` | sets active provider, `settings-changed` |
| `onboarding:set-key` | invoke | `{provider, key}` → `{ok: true}` \| `{ok: false, error}` | validate (401 only rejects), save, set provider, `settings-changed` |
| `onboarding:accessibility` | invoke | — → `Bool` | `isTrustedAccessibilityClient(false)` |
| `onboarding:finish` | send | — | done flag, `settings-changed`, close |
| `speak-text` | send | `{text, type: 'input'\|'translated'\|'result'}` | stop current, M→R `speech-started(type)`, speak, M→R `speech-finished(type)` |
| `stop-speaking` | send | — | stop, M→R `speech-stopped` |
| `speech-started` / `speech-finished` / `speech-stopped` | M→R | `type` / `type` / — | speak button states (sent to the requesting window only) |
| `settings:get` | invoke | — → `{general, openAtLogin, providers: [{id, ...PROVIDERS[id]}], provider, model, models, apiKey: KeyHint, accessibility, actions, translator, defaultTranslatorPrompt, failures}` | |
| `settings:check-key` | invoke | `provider` → `{provider, status: 'ok'\|'invalid'\|'error'\|'none', message?: 'Key rejected by <name>'\|'Couldn’t reach <name>', models, apiKey}` | caches model list |
| `settings:set-api-key` | invoke | `{provider, key}` → same as check-key | `settings-changed` |
| `settings:set-provider` | invoke | `provider` → `{general, provider, model, models, apiKey}` | `settings-changed` |
| `settings:set-model` | invoke | `{provider, model}` (`''` = default) → `{general, provider, model}` | `settings-changed` |
| `settings:set-general` | invoke | patch of `{showIndicator, restoreClipboard, playSound}` (booleans; other keys ignored) → `general` | `settings-changed` |
| `settings:set-open-at-login` | invoke | `Bool` → actual `Bool` | login item |
| `settings:accessibility` | invoke | — → `Bool` | |
| `settings:open-accessibility` | send | — | `isTrustedAccessibilityClient(true)` + open `…?Privacy_Accessibility` (also used by onboarding) |
| `settings:new-action` | invoke | — → `Action` (defaults + new id) | |
| `settings:save-actions` | invoke | `[Action]` → `{actions, failures}` | re-register (unless suspended), `settings-changed` |
| `settings:save-translator` | invoke | patch of `{shortcut, languages, prompt, switchPrev, switchNext}` → `{translator, failures}` | same |
| `settings:suspend-shortcuts` | send | — | unregister all |
| `settings:resume-shortcuts` | invoke | — → `[Failure]` | re-register |
| `settings:try-action` | invoke | `{prompt, text}` → `{ok, text}` \| `{ok: false, error}` (`NO_API_KEY` → `Add your <name> API key in General first.`) | |
| `settings-tab` | M→R | `tab` | switch tab on re-open |

Bus events (main-internal): `settings-changed`, `busy(Bool)`, `open-settings(tab)`.

Native mapping: these become methods on a few `@MainActor` services injected into view models:
`SettingsStore` (get/set general, actions, translator, provider/model, keys), `ProviderService` (`ask`, `listModels`,
`checkKey`, `detectLanguage`), `HotKeyService` (`registerAll() -> [Failure]`, `suspend()`, `resume() -> [Failure]`,
`failures`), `PermissionService` (`isAccessibilityTrusted`, `requestAccessibility()`, `openAccessibilitySettings()`),
`SpeechService` (`speak(text, type)`, `stop()`, published `speakingType`), `LoginItemService`, `WindowRouter`
(`showSettings(tab:)`, `showTranslate(grab:)`, `showResult(title:text:)`, `showOnboarding()`). M→R pushes become
`@Published`/`@Observable` state.

---

## 7. Speech (`speech.js` + `utils.js` + `ui/speak.js`)

### 7.1 Current

- `speak-text {text, type}` → `await stopSpeaking()` (= `killall say`, errors ignored) → send `speech-started(type)` →
  `speakText(text)` = `execFile('say', [])` with the text written to **stdin** (no shell/option parsing; supports
  `-v voice`/`-r rate` but none are passed → system default voice and rate from System Settings › Spoken Content) →
  on exit send `speech-finished(type)`. Errors (incl. being killed) are logged as `'Speech ended:'`.
- `stop-speaking` → `killall say` → `speech-stopped`.
- Renderer: one toggle button per text (`Speak` / `Stop speaking` aria-labels, speaker/stop SVGs, `.active` class);
  disabled when its text is empty; starting one turns others off; stopped on window unload.
- Bug: `killall say` kills **every** `say` process of the user, not just Rekey's.
- No language/voice selection: Russian/Ukrainian text is read with the default (often English) voice.

### 7.2 Native

- `AVSpeechSynthesizer` (AVFoundation, modern, async delegate callbacks `didStart/didFinish/didCancel`) or
  `NSSpeechSynthesizer` (deprecated but `NSSpeechSynthesizer()` with nil voice = exactly the user's system voice,
  closest to `say`). Recommendation: **AVSpeechSynthesizer** with a single shared instance;
  `stopSpeaking(at: .immediate)` before each new utterance; map delegate callbacks to `speakingType` state.
- Voice: `AVSpeechUtterance(string:)` without a voice uses the current-locale voice, which may differ from the
  Spoken Content system voice — check on the device. Improvement: detect language with `NLLanguageRecognizer`
  and set `AVSpeechSynthesisVoice(language:)` (for translation output we already know the target language name).
- Keep the speech instance alive (strong reference) or it stops immediately; stop on window close.

---

## 8. Permissions, entitlements, signing

### 8.1 Current

- **Accessibility**: required for System Events keystrokes. Checked with `systemPreferences.isTrustedAccessibilityClient(false)`;
  prompt with `(true)` at startup (non-onboarding) and from `settings:open-accessibility`. Pane URL:
  `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility` (on macOS 27 the list is titled
  "Device Control and Data Access", per README).
- **Automation (System Events)**: macOS asks on first keystroke ("Rekey wants to control System Events"); requires
  `NSAppleEventsUsageDescription` + entitlement `com.apple.security.automation.apple-events`. Pane URL:
  `…?Privacy_Automation`.
- Detection is regex on osascript stderr: `1002` / `not allowed to send keystrokes` → Accessibility;
  `-1743` / `not authori[sz]ed to send apple events` → Automation. Surfaced as indicator text
  (`Needs Accessibility access` / `Needs Automation access`, button `Fix`) or the dialogs in §3.2.
- The translation window works without Accessibility (opens empty).
- Entitlements (`build/entitlements.mac.plist`, also `entitlementsInherit`): `cs.allow-jit`,
  `cs.allow-unsigned-executable-memory`, `cs.disable-library-validation` (Electron/V8 + ad-hoc), `automation.apple-events`.
- Build: `identity: "-"` (ad-hoc), `hardenedRuntime: true`, `gatekeeperAssess: false`, targets dmg+zip for x64 and arm64,
  category `public.app-category.utilities`, no notarization. Users run `xattr -cr /Applications/Rekey.app`.
- Ad-hoc signature → TCC ties Accessibility to the build's **cdhash** → after each new build the user must remove and
  re-add Rekey in Accessibility (toggling may not suffice); symptom `(1002)`. Same for Keychain ACL prompts.

### 8.2 Native permissions

- Accessibility check: `AXIsProcessTrusted()`; prompt: `AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)`.
  For event posting specifically: `CGPreflightPostEventAccess()` / `CGRequestPostEventAccess()` (macOS 10.15+) — these
  map to the same Accessibility list. Use the preflight **before every action** (posting fails silently otherwise).
- Open the pane: `NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)`.
  Verify the URL still deep-links on macOS 27 (pane renamed); fall back to opening System Settings.
- Trust changes are not notified; poll (onboarding: 1 s; Settings: on window focus / `NSApplication.didBecomeActiveNotification`).
  `AXIsProcessTrusted()` may keep returning a cached value until relaunch in some macOS versions — test; if so,
  offer "Restart Rekey" after granting.
- Automation permission: **not needed** with CGEvent posting → drop `NSAppleEventsUsageDescription`, the
  apple-events entitlement, the `-1743` branch and the "Needs Automation access" string.
- Input Monitoring: not needed (Carbon hotkeys don't require it; no event tap).
- Keep error copy for the Accessibility case, but adapt: "If it is already listed, turn it off and on again (or remove
  it with "−" and add it back)…" remains relevant only for unstable signing (§8.4).

### 8.3 Entitlements, hardened runtime, sandbox

- Hardened runtime: **on** (required for notarization). Native Swift needs **no** `allow-jit`,
  `allow-unsigned-executable-memory` or `disable-library-validation` — drop all three. With CGEvent posting, drop
  `automation.apple-events` too → the entitlements file can be empty (or omitted).
- Network: outgoing HTTPS to providers — no entitlement needed outside the sandbox.
- **App Sandbox: do not enable.** Assessment:
  - Carbon `RegisterEventHotKey` global hotkeys **do work in the sandbox** (sandboxed Mac App Store apps use them,
    e.g. via KeyboardShortcuts) — this part is *not* a blocker, contrary to a common assumption.
  - `AXUIElement` access to other apps is not available to sandboxed apps (Accessibility trust can't be granted to
    the sandboxed process for that purpose).
  - `CGEvent.post` into other apps from a sandboxed app is poorly documented / behavior has varied across releases;
    treat it as unsupported.
  - Apple Events to System Events would need a `temporary-exception.apple-events` entitlement, not acceptable for the
    App Store.
  → Rekey's core (synthetic ⌘X/⌘V into other apps) is incompatible with App Sandbox in practice. Distribute outside the
  Mac App Store, non-sandboxed, hardened runtime.

### 8.4 Signing (fixes the "re-add after every build" problem)

- TCC stores a **designated requirement** (DR) per client. Ad-hoc signatures have a cdhash-only DR → every build is a
  "different app". With a real certificate, the DR is `identifier "com.andreymorkovin.rekey" and certificate leaf = H"…"`
  (self-signed) or `anchor apple generic and certificate leaf[subject.OU] = TEAMID` (Apple-issued) → **stable across
  builds**, Accessibility survives updates and rebuilds.
- Options, best first:
  1. **Developer ID Application** certificate (paid Apple Developer Program) + notarization (`xcrun notarytool submit --wait`,
     `xcrun stapler staple`) → no Gatekeeper `xattr` workaround, stable TCC. Recommended for public GitHub releases.
  2. **Apple Development** certificate from a free personal team in Xcode — stable DR for local builds; not valid for
     distribution to others (Gatekeeper still blocks, and the cert expires yearly → TCC reset once a year).
  3. **Self-signed code-signing certificate** (Keychain Access → Certificate Assistant → Create a Certificate →
     type "Code Signing"), sign with `codesign --force --options runtime --sign "Rekey Self-Signed" Rekey.app` (or set
     it in Xcode as the signing identity, `CODE_SIGN_STYLE = Manual`). Stable DR across builds as long as the same
     certificate is used; users still need the `xattr` / "Open Anyway" step. This is the "proposed, not decided" item
     in the Electron CLAUDE.md.
- Avoid Xcode's "Sign to Run Locally" (ad-hoc) for anything that will be granted Accessibility.
- Dev loop: when running from Xcode the app bundle in DerivedData is the TCC client (not Xcode) — with stable signing
  it keeps the grant across rebuilds; when running a bare executable from Terminal, Terminal becomes the
  "responsible process" and would need the permission instead — always run the `.app`.
- Keep bundle id stable forever (TCC, login item, defaults domain all key off it). Decide now whether the Swift app
  reuses `com.andreymorkovin.rekey` (seamless for users, but Electron and Swift builds can't coexist cleanly and TCC
  entries from the ad-hoc Electron build will mismatch until re-added) or uses a new id (clean slate).
- Keychain: native Keychain items created by the Swift app (`SecItemAdd`, `kSecClassGenericPassword`) are ACL'd to
  the app's DR — with stable signing there are no more "allow Keychain access" prompts after each build. Migration of
  Electron `safeStorage` blobs is in spec 01 §2.

---

## 9. Launch at login

### 9.1 Current

- `app.getLoginItemSettings().openAtLogin` (shown in `settings:get`) and `app.setLoginItemSettings({openAtLogin})`
  (`settings:set-open-at-login`, returns the re-read value). Not stored in `config.json`. On macOS 13+ Electron
  implements this with `SMAppService.mainApp` (Electron's default `type: 'mainAppService'`).
- No "launched at login" special behavior (no hidden-start logic needed: LSUIElement has no window at start anyway).

### 9.2 Native

- `import ServiceManagement`; `SMAppService.mainApp.register()` / `.unregister()` (throws); state from
  `SMAppService.mainApp.status` (`.enabled`, `.notRegistered`, `.requiresApproval`, `.notFound`).
- Show the switch as on only for `.enabled`; for `.requiresApproval` show a hint + button
  `SMAppService.openSystemSettingsLoginItems()`. Re-read status on Settings window focus (the user can toggle it in
  System Settings › General › Login Items).
- If the bundle id is reused, an existing registration made by the Electron build may appear as enabled for the
  Swift build (same mechanism, keyed by bundle id/path) — verify; otherwise have the user re-enable.
- Registration requires the app to be in a stable location (`/Applications`); from DerivedData it works but points to
  the dev build — don't leave it enabled while developing.

---

## 10. Risks and manual test plan

### 10.1 Top risks

1. **Keystroke timing regressions** when switching from osascript to CGEvent: CGEvent is faster, so the effective
   delays shrink (the old 800 ms was really ~800 ms + osascript startup; the old 600 ms restore started after
   osascript had already returned). Start with identical constants, then tune.
2. **Held modifiers** from the hotkey leaking into the synthetic `⌘X/⌘V` (the original reason for 800 ms).
3. **Silent CGEvent failure** without Accessibility → must preflight, or users see "Select some text first" instead of a
   permission error.
4. **Activation under cooperative activation (macOS 14+)**: result/translate/settings windows opened from a hotkey may
   not come to front; NSAlerts may appear behind.
5. **Indicator stealing focus** (e.g. a SwiftUI `Button` making the panel key) → `⌘V` lands in the indicator. Verify
   `NSApp.keyWindow`/frontmost app never changes while the pill is visible.
6. **Missing Edit menu** in an LSUIElement app → `⌘C/⌘V/⌘A` dead in Settings/Translate text fields.
7. **Option-only shortcuts on macOS 15+** silently not working; old configs may contain them.
8. **Signing**: shipping ad-hoc again would keep the "remove and re-add in Accessibility" pain; decide stable signing
   before the first public Swift release. Bundle-id reuse vs. new id.
9. **Clipboard fidelity**: promised/lazy types, very large images; clipboard managers recording intermediate
   values; overlapping translator grab + action (currently unguarded).
10. **No AI request timeout** today — actions can spin forever until Esc. Add one natively.
11. **Esc swallowed system-wide** while an action runs (parity, but surprising if a request hangs).
12. Layouts where physical V/X/C ≠ paste/cut/copy (Dvorak without ⌘-QWERTY).

### 10.2 Manual tests

Hotkeys
- Default shortcuts (`⌃⌥⇧G/S/E/U`, `⌃⇧T`) fire with English **and** Russian/Ukrainian input source active.
- Register a shortcut owned by another app / by the Electron Rekey still running → listed as failure at startup and in
  Settings; startup alert text exact.
- Alt-only and Alt+Shift shortcuts on macOS 15+/27 → recorder rejects or failure is reported.
- Recorder: while recording, pressing an existing Rekey shortcut is captured by the recorder (not executed); Esc cancels,
  Backspace clears, Tab cancels, blur cancels; shortcuts work again after closing Settings mid-recording.
- Pause/Resume from the menu disables/enables all hotkeys; state persists across relaunch.

Action flow (each in TextEdit, Notes, Mail, Safari text field, Chrome/Google Docs, Slack (Electron), VS Code,
Terminal, Microsoft Word, a Java app if available, a password field)
- Replace / copy / window modes produce the right result; `⌘Z` undoes a replace in one or two steps.
- Release the hotkey slowly / quickly; hold modifiers deliberately for 1 s.
- Nothing selected → "Select some text first", clipboard unchanged (including an image/rich text on it).
- Clipboard restore on (rich text, image, file in Finder copied) and off.
- Esc during the 800 ms wait, during the request, and after the result; replace mode → original text pasted back.
- Network off, wrong key, unknown model, 429 → indicator text + correct button; with indicator off → NSAlert.
- Accessibility revoked → typed permission error, "Fix" opens the pane.
- Trigger from the menu item instead of the hotkey.
- Second hotkey while running is ignored; translator hotkey during an action doesn't corrupt the clipboard.
- Clipboard manager running (Maccy/Raycast) — check what it records.

Indicator
- Never becomes key: type into the target app while the pill shows; `⌘V` lands in the document.
- Placement near each screen edge, on a secondary display, above-cursor fallback, in a full-screen app / other Space.
- Error pill clickable (whole pill) without activating Rekey first; auto-hide after 12 s; others after 1.5 s; fade.

Windows
- Each window single-instance; re-open focuses and updates (result data, settings tab, translator fill + auto-translate).
- Hotkey-opened windows come to front over a full-screen/other app (cooperative activation).
- Translate window: `⌘↩`, `⌘←/⌘→` (and custom switch keys), `⌘⌥C`, Esc, language radio arrows, re-translate on switch,
  stale responses dropped, prefs refreshed on focus, "Add languages in Settings".
- `⌘C/⌘V/⌘A/⌘Z` inside text fields of all windows.
- Light/dark switching while windows are open.

Permissions / signing / lifecycle
- Fresh install: onboarding flow, AX polling flips to "Access allowed" without relaunch.
- Install build N, grant AX, install build N+1 → permission still valid (stable signing).
- Launch at login on/off/requiresApproval; survives reboot.
- Launch a second copy → first instance shows Settings, second quits.
- Speech: speak/stop toggles, only one voice at a time, stops on window close, Cyrillic text voice.

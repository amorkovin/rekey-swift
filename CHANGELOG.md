# Changelog

Notable changes to Rekey. Newest first. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [2.0.1] - 2026-12-07

#### Changed

- **The selected language in the translation window stands out.** It is now filled with the accent blue, and the other languages are muted text; before, the selection was barely visible, especially in dark mode.
- **No focus ring around the languages.** The square keyboard-focus ring around the language row is gone; arrow keys still switch the language when the row is focused.
- **A proper installer window.** The dmg opens a fixed-size window with the app on the left, Applications on the right and an arrow between them, instead of a plain Finder folder.

## [2.0.0] - 2026-12-02: the native Swift rewrite

Rekey is rewritten as a native macOS app (Swift 6, AppKit + SwiftUI, macOS 14+, Apple Silicon, no third-party dependencies). It is a port of the Electron app at version 1.1.0 and keeps its features: actions with three result modes, the translation window, four providers, the progress pill and the menu-bar menu.

#### Added

- **Native app.** It needs no bundled Chromium or Node runtime, so the app is about 1 MB instead of a few hundred.
- **A request timeout.** A request to a provider now ends with an error after 60 seconds (15 seconds for model lists) instead of hanging. Your text is put back and the pill shows the error.
- **Single instance.** Starting Rekey a second time opens Settings in the running one instead of fighting it for the shortcuts.
- **The clipboard keeps its rich content.** After a replace the whole previous clipboard comes back: rich text, images and file references, not only plain text.
- **One action at a time.** The translation window's grab of the selection can no longer overlap with a running action and mix up the clipboard.
- **Shortcuts report registration failures.** A shortcut that macOS or another app holds exclusively shows a warning next to the field, and action shortcuts are registered exclusively so apps started later can't take them. A shortcut another app registered non-exclusively (the Electron Rekey does) is not detected.
- **An editable API key field.** A saved key shows as bullets plus its last four characters. Select it and paste or type to replace the key; leaving it untouched (or empty) keeps the saved key.
- **Reading aloud only stops its own speech.** Stopping no longer kills other programs' speech (the Electron app used `killall say`).
- **Release packaging.** `scripts/package.sh` builds a signed Release app and writes a zip and a dmg.
- Unit tests for the settings, providers, accelerator parser, clipboard, action flow and the windows' logic, and opt-in off-screen renders of the windows for the README screenshots.

#### Changed

- **No Automation permission.** Keystrokes are posted natively, so the "control System Events" prompt, the `-1743` and `(1002)` errors and the `osascript` start-up delay (50-200 ms per keystroke) are gone. Accessibility is the only permission.
- **Stable signing.** Builds are signed with one self-signed identity, so Accessibility survives updates. The Keychain still asks for your login password once after each update, the first time Rekey needs a key (click **Always Allow**); it never asks from the menu-bar menu. The "remove Rekey from Accessibility and add it again after every build" step is no longer needed. (The app is still not notarized: run `xattr -cr /Applications/Rekey.app` once after installing.)
- **API keys are stored in the Keychain by Rekey itself**, one item per provider, instead of in an encrypted blob in the settings file.
- **Settings are stored in `~/Library/Application Support/Rekey/settings.json`.** The Electron settings are imported once on first launch (actions with their ids, shortcuts, prompts, languages, provider and models) and the Electron config is never modified.
- The bundle id stays `com.andreymorkovin.rekey`: 2.0.0 replaces the Electron app.

#### Upgrading from the Electron version

- **Enter your API keys again** in the welcome window or in **Settings → General**. The Electron keys cannot be imported.
- Quit the Electron Rekey and delete it from Applications before installing this one. Both register the same global shortcuts, and macOS does not report that conflict.
- Grant Accessibility to the new app (it is a different app from the Electron one). If actions fail although Rekey looks allowed, remove the old Rekey entry from the list and add the app again.

#### Removed

- Dead code from the Electron version (`translater.js`, `replacePlaceholderGood`) is not carried over.

# Rekey

**AI text actions on a hotkey, in any Mac app.** Select text, press a shortcut, and Rekey fixes the grammar, simplifies, translates or rewrites it with OpenAI, Claude, Gemini or DeepSeek. The answer goes right back where you were typing. No copy-pasting into a chat window, no switching apps.

This is the native Swift version of Rekey (Swift 6, AppKit + SwiftUI, no third-party dependencies). It replaces the earlier Electron app and is a smaller, faster build with a simpler permission setup. See [Migrating from the Electron app](#migrating-from-the-electron-app).

<p align="center">
  <img src="docs/screenshots/settings-actions.png" alt="Settings, Actions tab: the list of actions with their shortcuts and the prompt of Fix grammar" width="640">
</p>

- **Works wherever you can select text.** Mail, Slack, Notes, the browser, your editor.
- **Actions are prompts you write.** An action is a name, a shortcut, a prompt and a result mode. Fix grammar, simplify, translate, reply politely, turn notes into bullets, explain an error: anything you can describe.
- **Three ways to get the answer.** Replace the selection (undo with `⌘Z`), copy it to the clipboard, or show it in a small window.
- **Stays out of the way.** It lives in the menu bar with no Dock icon. A small pill next to the cursor shows what is running, and `Esc` cancels.
- **Careful with your stuff.** If something fails, your text is put back as it was. The clipboard is restored after a replace, including rich text, images and files.
- **A translation window.** `⌃⇧T` opens it with the selected text already translated.
- **Your provider, your key, your model.** OpenAI, Anthropic (Claude), Google (Gemini) or DeepSeek. Bring your own API key; type any model id.

## Requirements

- macOS 14 (Sonoma) or later.
- An API key with credits at one of the providers below. Requests are billed by the provider to your key.
- The released build is for Apple Silicon (arm64).

| Provider | Default model | Get an API key |
|---|---|---|
| OpenAI | `gpt-4o-mini` | [platform.openai.com](https://platform.openai.com/api-keys) |
| Anthropic (Claude) | `claude-haiku-5-5` | [console.anthropic.com](https://console.anthropic.com/settings/keys) |
| Google (Gemini) | `gemini-3.5-flash-lite` | [aistudio.google.com](https://aistudio.google.com/apikey) |
| DeepSeek | `deepseek-flash` | [platform.deepseek.com](https://platform.deepseek.com/api_keys) |

Each provider keeps its own key and its own model, so you can switch between them in **Settings → General** without retyping anything. The **Model** field is free text. It suggests the models your key can use, and clearing it brings back the default.

## Install

1. Download `Rekey-<version>.dmg` (or the `.zip`).
2. Open the dmg and drag **Rekey** to **Applications**. With the zip, unzip it and move `Rekey.app` to `/Applications`.
3. Rekey is signed with a self-signed certificate and is not notarized by Apple, so macOS blocks the first launch. Run this once in Terminal, then open Rekey as usual:

   ```bash
   xattr -cr /Applications/Rekey.app
   ```

   Alternatively, try to open it, dismiss the warning, and click **Open Anyway** in **System Settings → Privacy & Security**.

Because the signature is stable between releases, macOS keeps the Accessibility permission when you update Rekey by replacing the app.

## First run

A welcome window opens on the first launch:

<p align="center">
  <img src="docs/screenshots/onboarding-1.png" alt="Welcome window: Rewrite any text with a shortcut" width="420">
  <img src="docs/screenshots/onboarding-2.png" alt="Welcome window, step 2: pick a provider and paste an API key" width="420">
</p>

1. **Welcome.** What Rekey does, and the shortcut of your first enabled action.
2. **Provider and API key.** Pick a provider, paste its key and continue. Rekey checks the key with the provider and stores it in the Keychain.
3. **Accessibility.** Allow Rekey in **System Settings → Privacy & Security → Accessibility** (on newer macOS versions the list may be titled "Device Control and Data Access"). Rekey needs it to copy your selection and paste the answer by posting `⌘X` / `⌘C` / `⌘V`. This is the only permission Rekey asks for. It needs no Automation or Input Monitoring access.

Then select some text in TextEdit and press `⌃⌥⇧G`.

## Using Rekey

### Actions

Select text in any app and press an action's shortcut. The pill next to the cursor shows the action while it runs, and `Esc` cancels it. What happens with the answer depends on the action's **Result** setting:

| Result | What happens |
|---|---|
| Replace selection | The selection is cut and the answer is pasted in its place (`⌘Z` undoes it). |
| Copy to clipboard | The selection stays. The answer goes to the clipboard. |
| Show in window | The selection stays. The answer opens in a window with Copy and Speak buttons. |

Actions on a fresh install:

| Shortcut | Action | Result |
|---|---|---|
| `⌃⌥⇧G` | Fix grammar | Replace |
| `⌃⌥⇧S` | Simplify | Replace |
| `⌃⌥⇧E` | Translate to English | Replace |
| `⌃⌥⇧U` | Translate to Ukrainian | Replace |

You can also run an action by clicking it in the menu-bar menu. Add and edit actions in **Settings → Actions**: name, shortcut (click the field and press the keys), result mode, on/off switch and the prompt, where `%text%` stands for the selected text. **Try on sample text…** runs a prompt without leaving Settings.

If something goes wrong, the pill shows a short reason with a button (**Settings**, **Fix** or **Details**), and the document is left as it was. If you turn the pill off, a dialog explains the error instead.

<p align="center">
  <img src="docs/screenshots/indicator-working.png" alt="The progress pill: Fix grammar, esc to cancel" height="54">
  <img src="docs/screenshots/indicator-replaced.png" alt="The pill after a replace: Replaced, ⌘Z to undo" height="54">
  <img src="docs/screenshots/indicator-error.png" alt="An error pill: Add your OpenAI API key, with a Settings button" height="54">
</p>

### Translation window

`⌃⇧T` opens the translation window. Text selected in the frontmost app is copied into it and translated right away. You can also type or paste text. The source language is detected automatically.

<p align="center">
  <img src="docs/screenshots/translation-window.png" alt="Translation window: German text, detected language, the English translation and the language buttons" width="520">
</p>

| Shortcut | What it does |
|---|---|
| `⌘↩` | Translate |
| `⌘←` / `⌘→` | Previous / next language (translates again) |
| `⌘⌥C` | Copy the translation |
| `Esc` | Close |

Both texts can be read aloud (macOS speech). Because `⌘←` / `⌘→` switch languages, they no longer jump to the start or end of a line in the source field. Pick other keys in **Settings → Translator** if you need that.

### Menu-bar menu

The menu shows the status (ready with the current model, paused, or no API key), the enabled actions with their shortcuts, **Edit Actions…**, **Translation Window**, **Settings…**, **Pause Rekey** (turns every shortcut off until you resume) and **Quit Rekey**.

### Settings

One window, three tabs. Changes are saved as you make them, so there is no Save button.

- **General:** provider, its API key and model; Open Rekey at login; Show progress next to the cursor; Restore clipboard after replacing text; Play a sound when done; Accessibility status.
- **Actions:** the list of actions and their settings.
- **Translator:** the translation window shortcut, the previous/next language keys, the languages (drag to reorder, double-click to rename) and the prompt (`%text%` and `%lang%`).

<p align="center">
  <img src="docs/screenshots/settings-general.png" alt="Settings, General tab: provider, API key, model, behavior switches and Accessibility status" width="400">
  <img src="docs/screenshots/settings-translator.png" alt="Settings, Translator tab: shortcuts, languages and the translation prompt" width="400">
</p>

The API key field shows the saved key as bullets plus its last four characters. Select it (`⌘A`) and paste or type a new key to replace it. Leaving it untouched, or empty, keeps the saved key.

## Privacy

- **Keys** are stored in the macOS Keychain, one item per provider. They are not written to the settings file.
- **Your text** goes only to the provider you chose in Settings, straight from your Mac over HTTPS. Rekey has no server of its own and sends no analytics.
- **Nothing sensitive is logged.** API keys and request headers are never logged, and provider errors are mapped to plain messages before they reach the log.
- **Settings** are a JSON file in `~/Library/Application Support/Rekey/`. Rekey never writes to the Electron app's config.

## Migrating from the Electron app

On the first launch, if there are no Rekey settings yet, Rekey imports your settings once from the Electron app's config (`~/Library/Application Support/hotkey-translator-electron/config.json`): actions, shortcuts, prompts, languages, provider and models. The Electron config is only read, never changed.

**API keys are not imported.** The Electron app encrypted them with its own secret, so enter each key again in **Settings → General** (or in the welcome window).

Rekey 2.0 has the same bundle id as the Electron app (`com.andreymorkovin.rekey`) and replaces it: quit the Electron Rekey and delete it from **Applications** before installing. macOS treats the new app as a different one for Accessibility, so allow it again (remove the old **Rekey** entry from the list first if actions fail).

## Building from source

Requirements: Xcode (with the macOS SDK) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). There are no other dependencies. `Rekey.xcodeproj` is generated from `project.yml` and is not committed.

```bash
scripts/create-signing-cert.sh   # once: creates the "Rekey Local Signing" identity (asks for your login password)
scripts/build.sh                 # Debug build into build/DerivedData; prints the .app path
scripts/build.sh Release         # Release build
scripts/test.sh                  # unit tests
scripts/package.sh               # Release build + build/dist/Rekey-<version>.zip and .dmg
```

The signing identity is optional but recommended. With it, macOS keeps the Accessibility permission across rebuilds. Without it, the scripts sign ad hoc, and you will have to grant Accessibility again after each build.

`scripts/package.sh` takes the version from `MARKETING_VERSION` in `project.yml`, verifies the signature and writes the zip and dmg to `build/dist/` (ignored by git).

The screenshots in `docs/screenshots/` are rendered off screen by opt-in tests:

```bash
TEST_RUNNER_REKEY_RENDER_DIR=/some/dir scripts/test.sh \
  -only-testing:RekeyTests/SettingsRenderTests \
  -only-testing:RekeyTests/TranslationRenderTests \
  -only-testing:RekeyTests/OnboardingIndicatorRenderTests
```

Project notes are in [CLAUDE.md](CLAUDE.md), the specs in `docs/spec/`, the migration plan in `docs/PLAN.md` and the manual test checklist in `docs/MANUAL-TESTS.md`.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| "Needs Accessibility access" | Allow Rekey in **System Settings → Privacy & Security → Accessibility**. **Settings → General** shows the current status. |
| Accessibility looks enabled but actions still fail after installing a new build | The old entry belongs to a different signature. Quit Rekey, select **Rekey** in the Accessibility list, remove it with **−**, add `/Applications/Rekey.app` again with **+**, and start Rekey again. |
| Shortcut does nothing, no pill | Rekey is paused, the action is turned off, or another app owns the shortcut. |
| "couldn't be registered" under a shortcut | Another app has taken it. Pick a different one. |
| Shortcuts work twice or erratically | The Electron Rekey is running too. It registers the same shortcuts, and macOS does not report that conflict. Quit it. |
| macOS asks for your login password so that Rekey can use a key in the Keychain | Expected once after each update or rebuild: the signature has no Apple Team ID, so the Keychain ties the key to that exact build. Enter the password and click **Always Allow**. |
| "Add your … API key" | No key for the provider selected in **Settings → General**. Keys are per provider. |
| API key rejected | The key is wrong or revoked. Enter a new one in **Settings → General**. |
| Out of credit or quota errors | The provider account has no balance. Top it up in the provider's console. |
| "Model not available" | The model id is wrong, retired or not open to your key. Pick one from the suggestions in **Settings → General → Model**, or clear the field for the default. |
| "Select some text first" | Nothing was selected, or the app did not let Rekey copy the selection. |
| The request takes too long | Requests time out after 60 seconds and show an error. Your text is restored. |

To see what Rekey is doing, stream its log (no text or keys are included):

```bash
log stream --predicate 'subsystem == "com.andreymorkovin.rekey"' --level info
```

To reset everything, quit Rekey and delete `~/Library/Application Support/Rekey/`. Stored API keys stay in the Keychain (service `com.andreymorkovin.rekey`).

See also [CHANGELOG.md](CHANGELOG.md).

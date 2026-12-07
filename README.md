# Rekey

**AI text actions on a hotkey, in any Mac app.** Select text, press a shortcut — Rekey fixes the grammar, rewrites, translates or explains it with OpenAI, Claude, Gemini or DeepSeek and puts the answer right back where you were typing. No copy-pasting into a chat window, no switching apps.

> **This is the native Swift version of Rekey** (version 2.0): a smaller and faster app that needs only the Accessibility permission. The original Electron app lives at [github.com/amorkovin/rekey](https://github.com/amorkovin/rekey) (Apple Silicon and Intel, macOS 13 or later).

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/hero-dark.png">
    <img src="docs/screenshots/hero-light.png" alt="Selected text with the Fix grammar indicator next to the cursor, then the corrected text pasted in its place" width="860">
  </picture>
</p>

<p align="center">
  <a href="https://github.com/amorkovin/rekey-swift/releases/latest"><b>⬇ Download Rekey for macOS</b></a>
  &nbsp;·&nbsp; Apple Silicon &nbsp;·&nbsp; macOS 14 or later
</p>

- **Works everywhere you type.** Mail, Slack, Notes, the browser, your IDE — if you can select text there, Rekey can rewrite it.
- **Fully flexible.** An action is just a name, a shortcut and a prompt you write yourself, in any language. Fix grammar, simplify, translate, make it polite, turn notes into a bullet list, check your English and explain the mistakes — whatever you can describe, Rekey can do on a hotkey. See [an example](#example-your-own-english-checker).
- **Three ways to get the answer.** Replace the selection (undo with `⌘Z`), copy it to the clipboard, or show it in a small window.
- **Stays out of the way.** Lives in the menu bar, no Dock icon. A small pill next to the cursor shows what is running; `Esc` cancels.
- **Careful with your stuff.** On an error your text is left as it was, and the clipboard is restored after a replace — images, rich text and files included.
- **A translation window too.** `⌃⇧T` opens it with the selected text already translated.
- **Native and light.** Written in Swift with AppKit and SwiftUI, no third-party dependencies, about 1 MB. Accessibility is the only permission it asks for.
- **Your provider, your key, your model.** Pick OpenAI, Anthropic (Claude), Google (Gemini) or DeepSeek, bring your own API key (stored in the macOS Keychain) and type any model id — each provider starts with a fast, cheap default.

## Supported AI providers

Rekey talks to the provider's API directly with your own key. Supported providers:

| Provider | Default model | Get an API key |
|---|---|---|
| **OpenAI** | `gpt-4o-mini` | [platform.openai.com](https://platform.openai.com/api-keys) |
| **Anthropic (Claude)** | `claude-haiku-5-5` | [console.anthropic.com](https://console.anthropic.com/settings/keys) |
| **Google (Gemini)** | `gemini-3.5-flash-lite` | [aistudio.google.com](https://aistudio.google.com/apikey) |
| **DeepSeek** | `deepseek-flash` | [platform.deepseek.com](https://platform.deepseek.com/api_keys) |

Choose the provider in **Settings → General**, paste its key and, if you like, type another model id. The defaults are fast and cheap models that suit short text edits. Each provider keeps its own key (in the macOS Keychain) and its own model, so you can switch between them at any time. Model ids change often: the **Model** field suggests the models your key can use, and clearing it brings back the default. The selected text is sent only to the provider chosen there, straight from your Mac.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/providers-dark.png">
    <img src="docs/screenshots/providers-light.png" alt="Settings → General with Anthropic (Claude) selected as the provider, its API key connected and the claude-haiku-5-5 model" width="640">
  </picture>
</p>

## Install

1. Download the `.dmg` from the [latest release](https://github.com/amorkovin/rekey-swift/releases/latest): `Rekey-<version>.dmg`, for Apple Silicon (M1 and later). A `.zip` of the same app is there too.
2. Open it and drag **Rekey** to **Applications**. With the zip, unzip it and move `Rekey.app` to `/Applications`.
3. Rekey is signed with a self-signed certificate and is not notarized by Apple, so macOS blocks the first launch. Run this once in Terminal, then open Rekey as usual:

   ```bash
   xattr -cr /Applications/Rekey.app
   ```

   Or try to open it, click **Done**, and then click **Open Anyway** in **System Settings → Privacy & Security**.
4. A welcome window walks through the setup: pick a provider and paste its API key ([OpenAI](https://platform.openai.com/api-keys), [Anthropic](https://console.anthropic.com/settings/keys), [Google AI Studio](https://aistudio.google.com/apikey) or [DeepSeek](https://platform.deepseek.com/api_keys)), then allow Accessibility (see [macOS permissions](#macos-permissions)).
5. Select some text in TextEdit and press `⌃⌥⇧G`.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/onboarding-1-dark.png">
    <img src="docs/screenshots/onboarding-1-light.png" alt="Welcome window: Rewrite any text with a shortcut" width="400">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/onboarding-2-dark.png">
    <img src="docs/screenshots/onboarding-2-light.png" alt="Welcome window, step 2: pick a provider and paste an API key" width="400">
  </picture>
</p>

You need an API account with credits at one of the [supported providers](#supported-ai-providers); requests are billed by that provider to your key.

To build the app yourself, see [Development](#development).

**Coming from the Electron app?** See [Migrating from the Electron app](#migrating-from-the-electron-app).

## Features

### Actions

Select text in any app and press an action's shortcut. A small indicator next to the mouse cursor shows the action while it runs; press `Esc` to cancel. What happens to the answer depends on the action's **Result** setting:

| Result | What happens |
|---|---|
| Replace selection | The selection is cut and the answer is pasted in its place (`⌘Z` undoes it) |
| Copy to clipboard | The selection stays; the answer goes to the clipboard |
| Show in window | The selection stays; the answer opens in a small window with Copy and Speak buttons |

Default actions on a fresh install:

| Shortcut | Action |
|---|---|
| `⌃⌥⇧G` | Fix grammar |
| `⌃⌥⇧S` | Simplify |
| `⌃⌥⇧E` | Translate to English |
| `⌃⌥⇧U` | Translate to Ukrainian |

You can also run an action by clicking it in the menu-bar menu. Actions are edited in **Settings → Actions**: name, shortcut (click the field and press the keys), result mode, on/off switch and prompt. A prompt uses `%text%` for the selected text. **Try on sample text…** runs the prompt without leaving Settings.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/actions-dark.png">
    <img src="docs/screenshots/actions-light.png" alt="Settings → Actions: a list of actions with their shortcuts, and the Fix grammar action's name, shortcut, result mode and prompt" width="640">
  </picture>
</p>

With **Show in window**, the answer opens in a small window you can copy from or listen to — handy for "explain this" or "summarize" actions where you don't want to touch the original text:

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/result-dark.png">
    <img src="docs/screenshots/result-light.png" alt="Result window titled Explain with the answer, a speak button and a Copy button" width="480">
  </picture>
</p>

### Example: your own English checker

Rekey has no built-in list of things it can do — every action is a prompt you write. Here is a real one: select a sentence you wrote in English, press `⌃⌥⇧⌘E`, and get a short review in a window — what is wrong, why, and how a native speaker would say it. The prompt is in Russian, so the explanation comes back in Russian too.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/custom-action-dark.png">
    <img src="docs/screenshots/custom-action-light.png" alt="Settings → Actions: a custom action named Проверка правописания EN with shortcut Control-Option-Shift-Command-E, result Show in window, and a Russian prompt asking to find mistakes and suggest a more natural English phrasing" width="640">
  </picture>
</p>

The prompt (in English: *"Check the text I gave you. Look for mistakes and list the ones you found, or say there are none. If this phrase is usually written differently in English, suggest a better version. Text to check: %text%"*):

```text
Проверь текст, который я тебе передал. Посмотри, есть ли ошибки и напиши, какие ошибки ты обнаружил или напиши, если ошибок нет. А также напиши, если принято данную фразу на английском писать как-то по другому, предложи более правильный вариант.

Текст для проверки:
%text%
```

Select "I am agree with you, lets discuss it tomorrow." and press the shortcut:

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/custom-result-dark.png">
    <img src="docs/screenshots/custom-result-light.png" alt="Result window: two mistakes explained in Russian, the corrected sentence, and a more natural phrasing" width="480">
  </picture>
</p>

The same way you can build "Reply politely", "Summarize in 3 bullets", "Write a commit message from this diff", "Explain this error" — one prompt and one shortcut each. Use **Replace selection** when the answer should go into your text, **Show in window** when you only want to read it.

If something goes wrong, the indicator shows a short reason with a button (**Settings**, **Fix** or **Details**) and the document is left as it was. With the indicator turned off, a dialog explains the error instead.

<p align="center">
  <img src="docs/screenshots/indicator-working.png" alt="The progress pill: Fix grammar, esc to cancel" height="54">
  <img src="docs/screenshots/indicator-replaced.png" alt="The pill after a replace: Replaced, ⌘Z to undo" height="54">
  <img src="docs/screenshots/indicator-error.png" alt="An error pill: Add your OpenAI API key, with a Settings button" height="54">
</p>

### Translation window

`⌃⇧T` opens the translation window. Text selected in the frontmost app is copied into it and translated right away; you can also type or paste text.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/translate-dark.png">
    <img src="docs/screenshots/translate-light.png" alt="Translation window: Russian text detected automatically and its English translation, with language buttons and Copy" width="560">
  </picture>
</p>

| Shortcut | Action |
|---|---|
| `⌘↩` | Translate |
| `⌘←` / `⌘→` | Previous / next language (translates again); configurable in **Settings → Translator** |
| `⌘⌥C` | Copy the translation |
| `Esc` | Close |

The source language is detected automatically. Both the text and the translation can be read aloud (macOS speech). The shortcut, the previous/next language keys, languages (drag to reorder, double-click to rename) and prompt (`%text%`, `%lang%`) are in **Settings → Translator**. Because `⌘←` / `⌘→` switch languages, they no longer move the cursor to the start/end of a line in the text field; pick other keys if you need that.

### Menu

The menu-bar menu shows the status (ready with the current model, paused or no API key), the enabled actions with their shortcuts (click one to run it on the current selection), **Edit Actions…**, **Translation Window**, **Settings…**, **Pause Rekey** (turns every shortcut off until you resume) and **Quit Rekey**.

### Settings

One window with three tabs. Changes are saved as you make them — there is no Save button.

- **General** — AI provider, its API key (checked with the provider, stored in the Keychain) and model (any id, with a default per provider). Each provider keeps its own key and model, so switching back and forth needs no re-typing. Then Open Rekey at login, Show progress next to the cursor, Restore clipboard after replacing text, Play a sound when done, Accessibility status.
- **Actions** — the list of actions and their settings.
- **Translator** — translation window shortcut, previous/next language keys, languages and prompt.

<table>
  <tr>
    <td>
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/general-dark.png">
        <img src="docs/screenshots/general-light.png" alt="Settings → General: provider, API key connected, model, behavior switches and Accessibility status">
      </picture>
    </td>
    <td>
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/translator-settings-dark.png">
        <img src="docs/screenshots/translator-settings-light.png" alt="Settings → Translator: shortcuts, languages and the translation prompt">
      </picture>
    </td>
  </tr>
</table>

The API key field shows the saved key as bullets plus its last four characters. Select it (`⌘A`) and paste or type a new key to replace it; leaving it untouched, or empty, keeps the saved key.

Rekey follows the system appearance — light or dark.

## macOS permissions

Actions work by posting `⌘X` / `⌘C` / `⌘V` into the frontmost app. macOS allows that only for apps listed in **System Settings → Privacy & Security → Accessibility** (on newer macOS versions the list may be titled "Device Control and Data Access"). **Settings → General** shows whether access is granted. This is the only permission Rekey needs: no Automation (System Events) and no Input Monitoring.

The app to allow is `/Applications/Rekey.app`.

### After installing a new version

Rekey is signed with the same self-signed certificate in every release, so macOS keeps the Accessibility permission when you update by replacing the app. If actions still fail although Rekey looks allowed in the list (for example after switching from the Electron app, which is a different app to macOS), quit Rekey, select **Rekey** in the Accessibility list, remove it with **−**, add `/Applications/Rekey.app` again with **+**, and start Rekey again.

### Keychain prompt after an update

The signature has no Apple Team ID, so the Keychain ties each API key to that exact build. The first time Rekey needs a key after an update, macOS asks for your login password: enter it and click **Always Allow**. This happens once per update and never from the menu-bar menu.

## Privacy

- **Keys** are stored in the macOS Keychain, one item per provider. They are not written to the settings file.
- **Your text** goes only to the provider you chose in Settings, straight from your Mac over HTTPS. Rekey has no server of its own and sends no analytics.
- **Nothing sensitive is logged.** API keys and request headers are never logged, and provider errors are mapped to plain messages before they reach the log.

## Migrating from the Electron app

On the first launch, if there are no Rekey settings yet, Rekey imports your settings once from the Electron app's config (`~/Library/Application Support/hotkey-translator-electron/config.json`): actions, shortcuts, prompts, languages, provider and models. The Electron config is only read, never changed.

**API keys are not imported.** The Electron app encrypted them with its own secret, so enter each key again in **Settings → General** (or in the welcome window).

Rekey 2.0 has the same bundle id as the Electron app (`com.andreymorkovin.rekey`) and replaces it: quit the Electron Rekey and delete it from **Applications** before installing. Both register the same global shortcuts, and macOS does not report that conflict. macOS treats the new app as a different one for Accessibility, so allow it again (remove the old **Rekey** entry from the list first if actions fail).

## Development

Requirements: macOS 14 or later, Xcode (with the macOS SDK) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). There are no other dependencies. `Rekey.xcodeproj` is generated from `project.yml` and is not committed.

```bash
scripts/create-signing-cert.sh   # once: creates the "Rekey Local Signing" identity (asks for your login password)
scripts/build.sh                 # Debug build into build/DerivedData; prints the .app path
scripts/build.sh Release         # Release build
scripts/test.sh                  # unit tests
scripts/package.sh               # Release build + build/dist/Rekey-<version>.zip and .dmg
```

The signing identity is optional but recommended. With it, macOS keeps the Accessibility permission across rebuilds. Without it, the scripts sign ad hoc, and you will have to grant Accessibility again after each build.

`scripts/package.sh` takes the version from `MARKETING_VERSION` in `project.yml`, verifies the signature and writes the zip and dmg to `build/dist/` (ignored by git). The dmg opens a laid-out installer window (background with an arrow to Applications); its layout is written by [dmgbuild](https://github.com/dmgbuild/dmgbuild), which the script installs into `build/tools/` on first use (needs network once).

Quit the installed Rekey before running a build from source, and vice versa: both register the same global shortcuts.

### Screenshots

The screenshots in this README are rendered off screen from the real SwiftUI windows with sample data (no window is shown), by an opt-in test. After changing the UI, regenerate them:

```bash
TEST_RUNNER_REKEY_RENDER_DIR=$PWD/docs/screenshots scripts/test.sh \
  -only-testing:RekeyTests/ReadmeScreenshotTests
```

Project notes are in [CLAUDE.md](CLAUDE.md), the specs in `docs/spec/`, the migration plan in `docs/PLAN.md` and the manual test checklist in `docs/MANUAL-TESTS.md`.

## Settings and data

Settings are stored in:

```
~/Library/Application Support/Rekey/settings.json
```

The file is outside the app, so it survives reinstalling. Rekey never writes to the Electron app's config. API keys are not in this file but in the Keychain (service `com.andreymorkovin.rekey`, one item per provider). "Open Rekey at login" is a macOS login item.

To reset everything, quit Rekey and delete `~/Library/Application Support/Rekey/`. Stored API keys stay in the Keychain.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| "Needs Accessibility access" | Allow Rekey in **System Settings → Privacy & Security → Accessibility**. **Settings → General** shows the current status. |
| Accessibility looks enabled but actions still fail | The old entry belongs to a different signature or app — see [After installing a new version](#after-installing-a-new-version). |
| macOS asks for your login password so that Rekey can use a key in the Keychain | Expected once after each update — see [Keychain prompt after an update](#keychain-prompt-after-an-update). |
| "Add your … API key" | No key for the provider selected in **Settings → General**. Keys are per provider. |
| "API key rejected" | The key is wrong or revoked. Enter a new one in **Settings → General** (the key belongs to the provider selected there). |
| Out of credit or quota errors | The provider account has no balance. Top it up in the provider's console. |
| "Model not available" | The model id is wrong, retired or not open to your key. Pick one from the suggestions in **Settings → General → Model**, or clear the field for the default. |
| "Select some text first" | Nothing was selected, or the app did not let Rekey copy the selection. |
| Shortcut does nothing, no indicator | Rekey is paused, the action is turned off, or another app owns the shortcut. |
| "couldn't be registered" under a shortcut | Another app has taken it. Pick a different one. |
| Shortcuts work twice or erratically | The Electron Rekey is running too. It registers the same shortcuts, and macOS does not report that conflict. Quit it. |
| The request takes too long | Requests time out after 60 seconds and show an error. Your text is restored. |

To see what Rekey is doing, stream its log (no text or keys are included):

```bash
log stream --predicate 'subsystem == "com.andreymorkovin.rekey"' --level info
```

See also [CHANGELOG.md](CHANGELOG.md).

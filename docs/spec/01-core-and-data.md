# Rekey — Spec 01: Core logic and data layer

Baseline: hotkey-translator-electron@0355a8c (v1.1.0)

Source: `/Users/andreymorkovin/experiments/hotkey-translator-electron` (Electron 45.5, electron-store 10.1 / conf 14, axios).
Files covered: `providers.js`, `store.js`, `default-values.js`, `utils.js`, `settings.js`, `bus.js`, `translater.js`; plus call sites in `shortcut-prompt.js`, `translate-textarea.js`, `shortcuts.js`, `onboarding.js`, `speech.js`, `tray.js` where needed to define semantics.

**Important (re-checked at 0355a8c):** the docs staleness described next has since been FIXED - README.md and CLAUDE.md at v1.1.0 describe the four providers, `general.models`, `providerKeys.<id>` and `toApiError`. The CLAUDE.md line "native Swift rewrite was considered and rejected" is still present. Original note (when the specced files were read from an uncommitted working tree): CLAUDE.md and README.md were partly STALE. They describe OpenAI only (`general.model`, `openAiApiKey`, "send it to OpenAI"). The code is multi-provider (OpenAI, Anthropic, Google Gemini, DeepSeek). This spec follows the code. The code files in this spec were verified byte-for-byte-equivalent in size (providers 237, store 263, default-values 106, utils 150, settings 236, bus 6 lines) to commit 0355a8c, i.e. the spec already reflects v1.1.0.

---------------------------------------------------------------------

## 1. Settings / config schema

### 1.1 Location and format
- File: `~/Library/Application Support/hotkey-translator-electron/config.json` (folder name = `name` in package.json, NOT productName "Rekey"; kept on purpose so settings don't move). Shared by the installed app and `npm start`.
- Plain pretty-printed JSON (electron-store default: tab-indented, no encryption, no schema, no `projectVersion`/migrations configured). Written synchronously on each `store.set`. Other files in that folder (Cache, Local Storage, Preferences, ...) are Chromium junk; ignore.
- Dot-path access is used (`providerKeys.deepseek`, `apiKeys`).
- Bundle ID of the Electron app: `com.andreymorkovin.rekey`.

### 1.2 Top-level keys (every key the code reads or writes)

| Key | Type | Default (when absent) | Written by |
|---|---|---|---|
| `general` | object, see 1.3 | `{}` merged over GENERAL_DEFAULTS | `setGeneral` |
| `actions` | array of Action | seeded on first `getActions()` (see 1.5) | `setActions`, `getActions` (seeding) |
| `preferencesTextareaTranslator` | object, see 1.6 | seeded with defaults when "empty" | `setTranslatorPrefs`, `getTranslatorPrefs` (seeding) |
| `paused` | bool | `false` (only literal `true` counts as paused) | `setPaused` (tray menu) |
| `onboardingDone` | bool | undefined -> see 1.7 | `setOnboardingDone`, `needsOnboarding` |
| `apiKeys` | `{app?: string, dev?: string}` base64 safeStorage blobs. OpenAI key only | `{}` | `writeOwnSlot` |
| `providerKeys` | `{anthropic?: {app?,dev?}, google?: {...}, deepseek?: {...}}` same blob format | `{}` | `writeOwnSlot` |
| `openAiApiKey` | string, LEGACY plain-text OpenAI key | absent | only written if Keychain unavailable; deleted after migration |
| `promptsSettings` | LEGACY `[{shortcut, prompt}]` | absent | never written now; never deleted |

The user's real config on this machine has: `promptsSettings` (2 items), `preferencesTextareaTranslator`, `onboardingDone: true`, `actions` (4 items, incl. 2 custom with Russian prompts), `apiKeys` with both `app` and `dev` (each 179 raw bytes, `v10` prefix), and `general` = `{model:"gpt-4o-mini", showIndicator:true, restoreClipboard:true, playSound:false}` (old shape: no `provider`, no `models`). So a Swift reader MUST handle the old `general.model` shape.

### 1.3 `general`
Stored shape: `{provider, models, showIndicator, restoreClipboard, playSound, model?}`.

| Field | Type | Default | Notes |
|---|---|---|---|
| `provider` | string, one of `openai`,`anthropic`,`google`,`deepseek` | `"openai"` | invalid/unknown value read from file -> coerced to `"openai"` (in memory; not rewritten until next `setGeneral`) |
| `models` | object provider-id -> model-id string | `{}` | missing or `""` for a provider = that provider's default model |
| `showIndicator` | bool | `true` | show progress pill near cursor |
| `restoreClipboard` | bool | `true` | restore clipboard after replace |
| `playSound` | bool | `false` | play `/System/Library/Sounds/Glass.aiff` on success |
| `model` | string | - | LEGACY OpenAI model. Read only if `saved.models` is absent (then `models = {openai: saved.model}`). Still WRITTEN by `setModel('openai', x)` as `model = modelFor('openai')` so older builds sharing the file keep working. A Swift app can keep writing it for compatibility, or drop it (decision for the team; if the Electron app may still be run side by side, keep writing it). |

`getGeneral()` algorithm: `general = {...GENERAL_DEFAULTS, ...saved}` (shallow); coerce provider; legacy-model fallback as above.
`setGeneral(patch)`: `store.set('general', {...getGeneral(), ...patch})` (so it writes the whole merged object, including coerced provider).
`modelFor(provider)`: `String(general.models?.[provider] ?? '').trim() || PROVIDERS[provider].defaultModel`.
`setModel(provider, model)`: `models[provider] = String(model ?? '').trim()` (empty string stored = reset to default); if provider is openai also sets `model`.
Settings window `settings:set-general` accepts only `showIndicator`, `restoreClipboard`, `playSound` (coerced with `!!`). Provider and model have separate handlers.
Open-at-login is NOT in config: it is a macOS login item (`app.setLoginItemSettings`). In Swift use `SMAppService.mainApp`.

### 1.4 Providers table (`default-values.js`, verbatim)

| id | `name` | `shortName` | `defaultModel` | fallback `models` list (suggestions) | `keyPlaceholder` | `keyUrl` |
|---|---|---|---|---|---|---|
| `openai` | `OpenAI` | (none -> uses name) | `gpt-4o-mini` | `gpt-4o-mini`, `gpt-4o`, `gpt-4.1-nano`, `gpt-4.1-mini`, `gpt-4.1` | `sk-proj-…` | `https://platform.openai.com/api-keys` |
| `anthropic` | `Anthropic (Claude)` | `Anthropic` | `claude-haiku-5-5` | `claude-haiku-5-5`, `claude-sonnet-5-5`, `claude-opus-5-5` | `sk-ant-…` | `https://console.anthropic.com/settings/keys` |
| `google` | `Google (Gemini)` | `Google` | `gemini-3.5-flash-lite` | `gemini-3.5-flash-lite`, `gemini-3.8-flash` | `AIza…` | `https://aistudio.google.com/apikey` |
| `deepseek` | `DeepSeek` | (none) | `deepseek-flash` | `deepseek-flash`, `deepseek-v4-pro` | `sk-…` | `https://platform.deepseek.com/api_keys` |

`DEFAULT_PROVIDER = 'openai'`. `providerName(id)` = `shortName || name` of `PROVIDERS[id]`, falling back to OpenAI's when id unknown/undefined (-> "OpenAI"). Order of `PROVIDER_IDS` (UI order): openai, anthropic, google, deepseek. Model ids are placeholders that may not exist upstream; the user can type any id.

### 1.5 `actions`
Action: `{id: string (UUID v4), name: string, shortcut: string, prompt: string, mode: 'replace'|'copy'|'window', enabled: bool}`.

`normalizeAction(action, index)` (applied on every read AND write):
- `id`: existing or new random UUID
- `name`: `String(name ?? '').trim()`, or if empty `"Action " + (index+1)`
- `shortcut`: `action.shortcut || ''` (Electron accelerator string, see below)
- `prompt`: `action.prompt || ''`
- `mode`: must be in RESULT_MODES `['replace','copy','window']` else `'replace'`
- `enabled`: `action.enabled !== false` (missing -> true)
NOTE: `getActions()` calls `normalizeAction(action)` via `.map(normalizeAction)` so the index passed is the array index; ids generated on read are NOT persisted unless the array is saved (only on first seeding). Swift: persist after normalizing if ids were generated.

`getActions()`:
1. If `store.actions` is not an array: build from legacy `promptsSettings` if it is non-empty (each `{...item, name: nameFromPrompt(item.prompt, i)}`), else from defaults; normalize; `store.set('actions', ...)`; return.
2. Else return normalized array (not saved).
`promptsSettings` is never modified or removed ("copied and kept").

`nameFromPrompt(prompt, index)`: regex `/translate\b.*?\bto\s+([A-Za-z]+)/i` on the prompt; on match -> `"Translate to " + Capitalized(match[1])` (first letter upper, rest unchanged); else `"Action " + (index+1)`.

`newAction()` -> normalized `getDefaultValues('newAction')` = `{name:'New action', shortcut:'', mode:'replace', enabled:true, prompt:'Describe what to do with the selected text. Text: %text%'}` (+ fresh UUID). Not saved until `setActions`.

Shortcut strings are Electron accelerators, joined with `+`, e.g. `Control+Alt+Shift+G`, `Control+Shift+Alt+U`, `Control+Alt+Shift+Command+E`, `Command+Left`. Modifier tokens seen: `Control`, `Alt`, `Shift`, `Command` (also possibly `CommandOrControl`, `Option`, `Super`, `Meta` since Electron accepts them - the UI recorder only emits the first four; order is not normalized, so `Control+Shift+Alt+U` and `Control+Alt+Shift+U` both occur). Key tokens are Electron key codes (single letters/digits, `Left`, `Right`, `Up`, `Down`, `Space`, `Return`, `Tab`, `F1..F24`, etc.). The Swift app must parse these on import and map them to Carbon key codes/CGEvent flags. Empty string = "no shortcut".

Default actions for a fresh install (verbatim, in order; ids generated at seeding; all `mode:'replace'`, `enabled:true`):
1. name `Fix grammar`, shortcut `Control+Alt+Shift+G`, prompt:
   `Fix spelling, grammar and punctuation in the following text. Do not change the style or language. Return only the corrected text. Text: %text%`
2. `Simplify`, `Control+Alt+Shift+S`:
   `Rewrite the following text in plain, simple language. Keep the meaning and the original language. Return only the rewritten text. Text: %text%`
3. `Translate to English`, `Control+Alt+Shift+E`:
   `Translate the following text to English language and return only the translation. Text to translate: %text%`
4. `Translate to Ukrainian`, `Control+Alt+Shift+U`:
   `Translate the following text to Ukrainian language and return only the translation. Text to translate: %text%`

Settings-window saving (`settings:save-actions`): `setActions(actions)` (normalize + store), then re-register shortcuts, emit `settings-changed`, return `{actions, failures}` where failures = shortcuts that failed to register `[{id,name,shortcut}]`. No validation of duplicates in store (the OS registration failure reports them).

Placeholder: `%text%` replaced globally (`/%text%/g`) in the prompt with the selected text, using a function replacement so `$&`, `$1`, `$$` in the text stay literal. In Swift use plain `replacingOccurrences(of: "%text%", with: text)` (literal). Substitution of `%text%` into the already-substituted text is not repeated (single pass), so a selection containing `%text%` is fine.

### 1.6 `preferencesTextareaTranslator` (translation window prefs)
Shape: `{shortcut: string, languages: string[], prompt: string, selectedLanguage: string, switchPrev: string, switchNext: string}`.
Defaults (fresh install): `{shortcut:'Control+Shift+T', languages:['English','Ukrainian','Russian'], prompt: DEFAULT_TRANSLATOR_PROMPT, selectedLanguage:'English', switchPrev:'Command+Left', switchNext:'Command+Right'}`.
`DEFAULT_TRANSLATOR_PROMPT` = `Translate the following text to %lang% language and return only the translation. Text to translate: %text%`
`getTranslatorPrefs()`: `prefs = {shortcut:'', languages:[], prompt:'', selectedLanguage:'', switchPrev:'Command+Left', switchNext:'Command+Right', ...stored}`. If `!prefs.shortcut && languages empty && !prefs.prompt` (i.e. nothing configured) -> store and return the full defaults (so an empty shortcut by itself is preserved as "no shortcut" as long as languages or prompt exist). Else return prefs.
`setTranslatorPrefs(patch)`: shallow merge onto current, write, return. `translator:select-language` writes `selectedLanguage` on each language click. `settings:save-translator` accepts only keys `shortcut, languages, prompt, switchPrev, switchNext`, then re-registers shortcuts and emits `settings-changed`. The settings UI also gets `defaultTranslatorPrompt` (to offer a reset).
Placeholders in the translator prompt: `%text%` and `%lang%` (both global regex replace via `replacePlaceholderGood` - the pattern string is used as a regex source, harmless here; substitution is sequential: `%text%` first then `%lang%`, so a selection containing literal `%lang%` WOULD get replaced - minor bug, do it in a single pass in Swift).
Language detection prompt (translation window, `translator:detect`), verbatim: `'Name the language of the text below in English, one or two words, nothing else.\n\nText: ' + first 400 chars of the text`. Post-processing: trim, remove chars `. ! " ' « »` (regex `/[.!"'«»]/g`), take first line; if length <= 30 return it else `''`; any error -> `''` (silent). Uses `ask()` (active provider/model, no cancel signal).

### 1.7 Onboarding flag
`needsOnboarding()`: if `onboardingDone === undefined`: if legacy `openAiApiKey` truthy OR any provider's key-slot object is non-empty (`apiKeys`, `providerKeys.<id>` has any keys) -> set `onboardingDone=true`, return false; else return true. Otherwise `return done !== true`. `setOnboardingDone()` sets true.

### 1.8 Recommended Swift storage and first-launch migration
Do NOT share `config.json` writes with the Electron app long-term (the Electron app may still be installed; concurrent writes are unsynchronized, no locking). Recommendation:
1. New app stores its own settings (UserDefaults or its own JSON in `~/Library/Application Support/<new bundle id>/`), with an internal schema version.
2. On first launch, if the new store is empty and `~/Library/Application Support/hotkey-translator-electron/config.json` exists, import it read-only:
   - Parse with `JSONSerialization`/Codable using lenient decoding (every field optional).
   - `general`: apply 1.3 logic exactly (`provider` coercion; `models` else `{openai: model}`; defaults for booleans).
   - `actions`: if array, import with `normalizeAction` semantics, preserving `id`s (UUID strings) - keep them so any future sync is stable. If not an array but `promptsSettings` non-empty, build via `nameFromPrompt`. Else defaults.
   - `preferencesTextareaTranslator`, `paused`, `onboardingDone` as in 1.6/1.7. Treat `onboardingDone` as true if any key blob exists.
   - Convert shortcut strings (Electron accelerators) into the Swift app's own representation; unknown tokens -> leave the action with an empty shortcut and flag it in UI.
   - Ignore `openAiApiKey` plain text only if the user accepts; if present, it is a plaintext key that can be imported into the Keychain directly (and the user should be told it was in plaintext).
   - Never delete or rewrite the old file.
3. Offer "Import settings from Rekey (Electron)" as a menu item for re-run. Keys: see section 2.

**Swift port (2026-12-02):** the import always sets `onboardingDone = false`, ignoring the Electron flag and its key blobs. API keys are not imported (the user re-enters them, see `CLAUDE.md`), so after an import the active provider has no key; copying the flag would skip the wizard and leave Rekey without a key and without Accessibility for the new app. The wizard therefore shows once on the first Swift launch, where the user enters the key and grants Accessibility (`Core/Settings/ElectronConfigImporter.swift`).

---------------------------------------------------------------------

## 2. API key storage

### 2.1 Electron implementation (store.js)
- Keys are encrypted with `safeStorage.encryptStringAsync(value)` (Electron 45 async API) and stored as base64 of the returned Buffer, in the config.json under:
  - OpenAI: `apiKeys.<slot>`
  - others: `providerKeys.<providerId>.<slot>`
  - `slot` = `"app"` if `app.isPackaged` (installed build) else `"dev"` (`npm start`).
- Reading (`getApiKey(provider)`): slots tried in order `[ownSlot, ...otherSlots]`; for the first non-empty slot that decrypts, return the key (and if it came from the other slot, copy it into own slot via `writeOwnSlot(provider, key, dropOthers=false)`). A per-process in-memory cache `provider -> key` ('' = none) is used; failures to decrypt are NOT cached (user may grant Keychain access later) and result in `''`. Decryption uses `safeStorage.decryptStringAsync`; guarded by `isAsyncEncryptionAvailable()`.
- If no slot is non-empty (or async encryption unavailable) and provider is openai and legacy `openAiApiKey` exists: migrate it via `setApiKey`. (Bug-ish: if `isAsyncEncryptionAvailable()` is false and slots exist, falls to legacy branch; fine.)
- Writing (`setApiKey(key, provider)`): `value = String(key||'').trim()`; if async encryption available: `writeOwnSlot(provider, value, dropOthers=true)` -> the new key REPLACES the other slot's copy (`apiKeys = {}` then own slot set; empty value just removes own slot -> effectively deletes both). For openai also `store.delete('openAiApiKey')`. If encryption unavailable: openai -> plaintext into `openAiApiKey`; other providers -> throws `The Keychain is not available, so the API key can’t be saved`. Cache updated.
- UI never receives the key: `getApiKeyHint(provider)` -> `{hasKey: bool, last4: key.slice(-4) or ''}`. (Renderers got only this; the tray uses `hasKey`.)
- Provider-name validation: `Unknown AI provider: <id>` thrown for unknown ids.

### 2.2 Can a Swift app decrypt those blobs? Findings
Inspected the real config (structure only, no secret read):
- Both `apiKeys.app` and `apiKeys.dev` are base64 of 179 bytes beginning with ASCII `v10`; `(179-3) % 16 == 0`. This is exactly Chromium's macOS `os_crypt` format: `"v10" || AES-128-CBC(PKCS7)(plaintext)`.
- Chromium os_crypt (mac) scheme, from public Chromium source: a random "Safe Storage" password is kept in the login Keychain as a generic password: service `"<AppName> Safe Storage"`, account `"<AppName> Key"` (verified on this machine: service `hotkey-translator-electron Safe Storage`, account `hotkey-translator-electron Key`, in `login.keychain-db`; there is NO `Rekey Safe Storage` item - the app name Chromium uses came from package.json `name`, for both the installed and dev builds, so both slots share ONE secret). The AES key = `PBKDF2-HMAC-SHA1(password, salt="saltysalt", iterations=1003, dkLen=16)`; IV = 16 bytes of 0x20 (spaces); mode AES-128-CBC with PKCS#7 padding.
- Therefore decryption IS technically possible in Swift: `SecItemCopyMatching` for that generic password, derive the key with CommonCrypto `CCKeyDerivationPBKDF` (kCCPRFHmacAlgSHA1) and decrypt with `CCCrypt` AES128 CBC. CAVEAT 1: the Keychain item's ACL trusts only the Electron app binary (the item is created by that app; a different app reading it triggers the macOS "wants to use your confidential information stored in 'X Safe Storage'" prompt, and the user must type their login password / Always Allow; "Deny" -> error -25293/-128). That is a one-time, user-approved prompt and is legitimate, but unexpected for users. CAVEAT 2: this relies on an undocumented-by-Electron (but stable, Chromium-defined) internal format; the async API added in Electron 45 could change the format (current data shows `v10`). CAVEAT 3: the item name differs if a user's Electron build was named differently (derive it by trying `"<name> Safe Storage"` for candidates `hotkey-translator-electron`, `Rekey`, `GPT Translator`, `Electron`).
- A Swift app signed with a different identity cannot read it silently; ad-hoc builds change identity each build (the Electron README already documents repeated Keychain prompts for the same reason).

### 2.3 Recommended migration path
Primary: **re-enter the key** (onboarding step "paste your API key"; each key is validated via `listModels`, see 3.7). Store the new key in the Keychain as a generic password owned by the new app (`kSecClassGenericPassword`, service `<bundle id>`, account `apiKey.<providerId>`, `kSecAttrAccessibleWhenUnlocked`). Simple, no scary prompt, no dependency on Chromium internals.
Optional convenience: "Import API keys from Rekey (Electron)" button that does the Keychain read + decrypt above, clearly explained before the system prompt, on user action only, never automatically. If decrypt fails for any reason, fall back to re-entry silently. Also if legacy plaintext `openAiApiKey` exists, offer to import it directly (no Keychain needed).
Key hint: provide `hasKey` and `last4` for UI; never expose the key to UI layers.
Do not reproduce the two-slot (`app`/`dev`) design: it only exists because Electron dev and packaged builds had different safeStorage contexts. One slot in the Swift app.

---------------------------------------------------------------------

## 3. LLM providers (`providers.js`)

### 3.1 Constants
- `SYSTEM_PROMPT = 'You are a helpful assistant.'` (used for ALL providers).
- `LIST_TIMEOUT_MS = 15000` (model list fetch only).
- `ANTHROPIC_MAX_TOKENS = 8192`.
- Base URLs: OpenAI `https://api.openai.com/v1`; Anthropic `https://api.anthropic.com/v1`; Google `https://generativelanguage.googleapis.com/v1beta`; DeepSeek `https://api.deepseek.com`.
- `ANTHROPIC_VERSION = '2023-06-01'`.
- axios defaults: no explicit timeout on completion requests (axios default = none). So chat requests have NO timeout; the only way to stop a hung request is user cancel (Esc). Recommendation for Swift: keep cancel via Esc; consider adding a generous URLRequest timeout (e.g. 120 s) - but note this is a behavior change; mention in UI as "request timed out". axios follows redirects, uses system proxy settings? (Node: no automatic system proxy; Swift's URLSession will use system proxies - acceptable).
- No temperature, top_p, max_tokens (except Anthropic), or streaming is sent anywhere. No streaming at all: whole response is awaited. No retries.

### 3.2 Public API
- `ask(prompt, {signal})`: `{provider, model} = getActiveModel()` (settings), `apiKey = await getApiKey(provider)`, call `requestAI`.
- `requestAI({provider, apiKey, model, prompt, signal})`:
  1. `PROVIDERS[provider]` missing -> `Error("Unknown AI provider: <provider>")` (no code).
  2. `!apiKey` -> `Error("No <providerName> API key — add one in Settings → General")` with `code='NO_API_KEY'`, `provider`. (The em dash and arrow are literal.)
  3. `model = String(model || defaultModel).trim()` (note: after trim an all-whitespace model becomes empty string; `modelFor` already guards this for normal use).
  4. Calls provider function; any thrown error -> `toApiError(error, provider)` (3.6).
  5. Empty text (`''` after parsing) -> `Error("<providerName> returned an empty answer")` with `provider`. No code/status.
  6. Returns the text AS IS (no trimming of the answer text).
- Prompt is a single user message (the action prompt with `%text%` substituted).

### 3.3 OpenAI (`openai`) and DeepSeek (`deepseek`): chat completions
`POST {base}/chat/completions` where base is the OpenAI or DeepSeek URL (DeepSeek: `https://api.deepseek.com/chat/completions`).
Headers: `Authorization: Bearer <apiKey>`, `Content-Type: application/json`.
Body (JSON): `{"model": <model>, "messages": [{"role":"system","content":"You are a helpful assistant."},{"role":"user","content":<prompt>}]}`. DeepSeek adds `"thinking": {"type": "disabled"}` (comment: DeepSeek models think by default, slow for short edits).
Response: `data.choices[0].message.content` (string) or `''` if missing (optional chaining). (Does not handle array-of-parts content or `refusal`.)

### 3.4 Anthropic (`anthropic`)
`POST https://api.anthropic.com/v1/messages`
Headers: `x-api-key: <apiKey>`, `anthropic-version: 2023-06-01`, `Content-Type: application/json`.
Body: `{"model": <model>, "max_tokens": 8192, "system": "You are a helpful assistant.", "messages": [{"role":"user","content": <prompt>}]}`.
Response: `data.content` (array, default `[]`) -> keep blocks with `type == "text"` -> concatenate `.text` with no separator.

### 3.5 Google Gemini (`google`)
`POST https://generativelanguage.googleapis.com/v1beta/models/{id}:generateContent` where `id = model.replace(/^models\//,'')` URL-encoded with `encodeURIComponent`.
Headers: `x-goog-api-key: <apiKey>` (key is NOT in the query string), `Content-Type: application/json`.
Body: `{"systemInstruction": {"parts":[{"text":"You are a helpful assistant."}]}, "contents":[{"role":"user","parts":[{"text": <prompt>}]}]}`. No generationConfig, no safety settings.
Response: `candidates[0].content.parts` -> keep parts where `!part.thought` and `typeof part.text === 'string'` -> join texts with no separator. If the result is empty: `reason = data.promptFeedback?.blockReason || candidates[0]?.finishReason`; if `reason` exists and `reason !== 'STOP'` -> throw `Error("Google returned no answer (<reason>)")` with `apiCode = reason` (later wrapped by toApiError, which keeps `error.message` since no response data; and picks `apiCode` from `error.apiCode`). If reason is absent/STOP and text empty -> returns '' -> "Google returned an empty answer".

### 3.6 Error mapping (`toApiError(error, provider)`)
Order:
1. Cancellation: `axios.isCancel(error) || error.name==='CanceledError' || error.code==='ERR_CANCELED'` -> `Error('Canceled')` with `code='CANCELED'` (no status/provider). Swift: map `URLError.cancelled` / `CancellationError`.
2. Otherwise read `data = error.response?.data`; `apiError = data.error` if it is an object.
3. `status = error.response?.status`.
4. `apiCode = (typeof apiError.code === 'string' && apiError.code) || apiError.type || apiError.status || error.apiCode`. (OpenAI/DeepSeek: `error.code` string such as `insufficient_quota`, `invalid_api_key`, `model_not_found`; Anthropic: `error.type` such as `authentication_error`, `not_found_error`, `overloaded_error`; Google: `error.status` such as `INVALID_ARGUMENT`; note Google's numeric `error.code` is skipped by the typeof check.)
5. Google special case: if `apiError.details` contains an element with `reason === 'API_KEY_INVALID'`, set `status = 401` (Google answers 400 for a bad key).
6. Message: if `apiError` present: `` `${status}${apiCode ? ` (${apiCode})` : ''}: ${apiError.message || error.message}` `` e.g. `429 (insufficient_quota): You exceeded your current quota...`; else `error.message` (axios message such as `Request failed with status code 502`, `timeout of 15000ms exceeded`, `getaddrinfo ENOTFOUND api.openai.com`, `connect ECONNREFUSED`, `Network Error`). NOTE: for non-JSON error bodies (HTML 502 etc.) the message is just axios's generic text, `status` still set.
7. Result: plain `Error(message)` with `status`, `apiCode`, `provider`. Raw axios errors must never be retained or logged (they hold the Authorization header). In Swift: never log request headers/URLs with keys.

Predicates:
- `isKeyError(e)` = `e.code==='NO_API_KEY' || e.status===401`.
- `isModelError(e)` = `e.status===404` OR regex (case-insens.) `/model_not_found|not_found_error|model not exist|model .*not (found|supported)/i` matches `` `${apiCode} ${message}` `` (note: when apiCode undefined the string contains "undefined").
- `shortErrorText(e)` (indicator label), evaluated top to bottom, `name = providerName(e.provider)`:
  1. code `NO_API_KEY` -> `Add your {name} API key`
  2. status 401 -> `API key rejected`
  3. status 402 OR regex `/insufficient_quota|insufficient balance|credit balance/i` on `${apiCode} ${message}` -> `{name}: out of credit`
  4. status 429 -> `Too many requests — try again`
  5. `isModelError` -> `Model not available`
  6. status 529 or 503 -> `{name} is overloaded — try again`
  7. message matches `/1002|not allowed to send keystrokes/i` -> `Needs Accessibility access`
  8. message matches `/-1743|not authori[sz]ed to send apple events/i` -> `Needs Automation access`
  9. no status AND message matches `/network|ENOTFOUND|ECONN|timeout/i` -> `No connection to {name}`
  10. else `Request failed`
  Note that 429 `insufficient_quota` is caught by rule 3 before rule 4 (OpenAI returns 429 for out-of-quota).
  Swift note: items 7-8 are specific to osascript errors; the Swift rewrite will use CGEvent/Accessibility APIs, so replace them with the equivalent permission errors (Accessibility not trusted). Item 9 should key off `URLError` codes (`notConnectedToInternet`, `cannotFindHost`, `cannotConnectToHost`, `timedOut`, `networkConnectionLost`) rather than message text.

### 3.7 Model lists (also used as API key validation)
`listModels(provider, apiKey)` -> array of model id strings; errors go through `toApiError`. Timeout 15000 ms (axios `timeout`), no cancel signal.
- openai: `GET https://api.openai.com/v1/models`, header `Authorization: Bearer <key>`. Take `data.data[].id`; keep ids matching `/^(gpt-|o\d|chatgpt-)/`; drop ids matching `/(audio|realtime|tts|transcribe|image|search|embedding|moderation|instruct|codex|-\d{4}-\d{2}-\d{2}$)/` (the last alternative drops dated snapshots like `gpt-4o-2024-08-06`); sort ascending (JS default string sort = UTF-16 code unit order).
- anthropic: `GET https://api.anthropic.com/v1/models?limit=100` with anthropic headers (`x-api-key`, `anthropic-version`, `Content-Type`). `data.data[].id` in API order (newest first). No pagination handling (>100 ignored).
- google: `GET https://generativelanguage.googleapis.com/v1beta/models?pageSize=1000`, header `x-goog-api-key`. Take `data.models[]` (default `[]`) with `supportedGenerationMethods` including `generateContent`; `name.replace(/^models\//,'')`; keep `/^gemini-/`; drop `/(embedding|image|tts|audio|live|computer-use|robotics)/`; sort.
- deepseek: `GET https://api.deepseek.com/models`, `Authorization: Bearer`. All `data.data[].id`, sorted.
Uses in the app:
- Settings "check key" (`checkApiKey`): no key -> `{status:'none'}` and clears model cache for that provider; list OK -> `status:'ok'`, models cached per-provider in memory (`modelCache`); failure -> `status: error.status === 401 ? 'invalid' : 'error'`, message `Key rejected by {name}` (401) or `Couldn’t reach {name}` (note typographic apostrophe). Model suggestions = cached list if non-empty else the provider's fallback `models` from 1.4. The Model field is free text (any id allowed); suggestions are just a datalist. 
- Onboarding `onboarding:set-key`: trims key, calls `listModels`; on `status===401` returns `{ok:false, error: "<name> rejected this key. Check that it was copied whole."}` (key NOT saved); on any other error (offline etc.) the key is saved anyway (console log only); on success/other errors: `setApiKey`, `setGeneral({provider})` (selecting the provider), emit `settings-changed`.
- `settings:set-api-key`: saves key FIRST (no pre-validation), then checks it and returns the check result.

### 3.8 Cancellation
`AbortController` per running action; `signal` passed to axios (`signal` option) for completion requests only. Esc (global shortcut registered only while an action runs) calls `controller.abort()`. Aborting yields `CANCELED` error (3.6). The translation window requests and `settings:try-action` and the language detection are NOT cancellable. Model-list calls are not cancellable (15 s timeout).

### 3.9 "Try on sample text" (settings:try-action)
Input `{prompt, text}`; `filled = prompt.replace(/%text%/g, () => text)` (note: `String(prompt)`, `text` not stringified); `ask(filled)` on the active provider; returns `{ok:true,text}` or `{ok:false,error}` where error = if `code==='NO_API_KEY'`: `Add your {providerName(active provider)} API key in General first.` else `error.message`.

### 3.10 Translation window request (`translator:translate`)
Prompt = stored translator prompt with `%text%` then `%lang%` substituted; `ask(prompt)`; returns `{ok:true,text}` or `{ok:false, error: message, code, status, provider: providerName(error.provider)}` (provider converted to display name here). Errors are logged by message only. No cancel, no timeout.

---------------------------------------------------------------------

## 4. Utilities (`utils.js`) - clipboard, keystrokes, sound, speech

### 4.1 `delay(ms)` — promise sleep.

### 4.2 `getHighlightedText({copy = false})`  (core of the capture flow)
Sequence (exact):
1. `previous = await snapshotClipboard()`.
2. `clipboard.clear()` (empties the general pasteboard so "nothing selected" is detectable).
3. try: `await delay(800)` (lets the user release hotkey modifiers; CLAUDE.md warns against changing), then synthesize **Cmd+X** (`copy=false`, used for replace mode) or **Cmd+C** (`copy=true`: copy/window modes and the translation window), then `await delay(200)` (let the target app write the pasteboard). On any error from the keystroke step: `restoreClipboard(previous)` then rethrow.
4. `text = await clipboard.readText()` (plain-text flavor, string).
5. If `!text`: `restoreClipboard(previous)`; return `{text:'', previous}`. Otherwise return `{text, previous}` (clipboard is left holding the selected text; the CALLER decides to restore).
Total latency before read: 1000 ms. The 800 ms is a wait for modifier release; in Swift with CGEvent you can post key events with explicit flags (command only) and may not need 800 ms - but you must still ensure the hotkey modifiers (Control/Option/Shift) are physically released or suppressed; test before changing. No change-count check is used (the clear-first approach is the "nothing selected" detector). Swift improvement allowed: compare `NSPasteboard.changeCount`.

Caller semantics (shortcut-prompt.js):
- Replace mode: Cmd+X (so the later paste replaces the cut region). Others: Cmd+C and then immediately `restoreClipboard(previous)` after a successful capture.
- Empty text: no restore needed (already restored); the indicator shows `Select some text first` (kind `empty`).
- After the answer arrives in replace mode: `clipboard.writeText(result)` (awaited) -> Cmd+V -> indicator "Replaced" / hint `⌘Z to undo` -> if `general.restoreClipboard`: wait `RESTORE_CLIPBOARD_DELAY_MS = 600`, then `restoreClipboard(previous)`. Copy mode: `clipboard.writeText(result)`, indicator `Copied to clipboard`. Window mode: hide indicator, show result window with title = action name.
- Error/cancel after a cut (replace mode, `cut=true`): paste the original back: Cmd+V (the cut text is still on the clipboard), then if `restoreClipboard` setting: wait 600 ms, restore. Never paste error text into the document. `CANCELED` -> hide indicator, silent. Otherwise show error (indicator or dialog).
- If the user disabled `restoreClipboard`, in replace mode the clipboard keeps the result text (plain) after done; on error-paste-back it keeps the original selection.
- Translation window grab: `getHighlightedText({copy:true})`; if text found, `restoreClipboard(previous)` immediately; any error is logged and the window opens empty.

### 4.3 `snapshotClipboard()` / `restoreClipboard(snapshot)` — exact semantics
Electron implementation uses the async `clipboard.read()` -> array of `ClipboardItem`s (W3C Clipboard API objects), each with `types` (MIME types) and `getType(type)` -> Blob. Snapshot:
- For each item, for each MIME type, store the Blob (types that throw are skipped); items with zero readable types are dropped.
- Result: `{items: ClipboardItem[], text: <readText()>}`. On any exception reading: `{items: [], text: readText() or ''}`.
Restore:
- null snapshot -> no-op.
- If `snapshot.items.length`: `await clipboard.write(items)`; return on success. On exception: log message and fall through.
- Fallback: `snapshot.text` non-empty -> `writeText`; else `clipboard.clear()` (so an originally empty clipboard ends up empty).
Formats actually preserved: whatever Chromium exposes through the async Clipboard API, i.e. only web-standard MIME types: `text/plain`, `text/html`, `image/png` (and on Chromium: custom web formats). Electron's clipboard.read does NOT expose arbitrary UTI pasteboard types, `public.rtf`, file URLs (`public.file-url`, `NSFilenamesPboardType`), PDF, multiple items beyond what Chromium maps, or promised/lazy data. In practice RTF-only content from some apps is lost, file copies from Finder are lost (restored as nothing/plain text). README claims "images and rich text included".
**Swift spec (better, recommended):** snapshot every `NSPasteboardItem` in `NSPasteboard.general.pasteboardItems`: for each item, for each type in `item.types`, store `Data` from `data(forType:)` (skip nil / lazily-promised failures); keep the item order. Restore: `clearContents()` then `writeObjects(newItems)` where each new `NSPasteboardItem` has `setData(_:forType:)` for each saved type. This preserves RTF, file URLs, PDF, TIFF, etc. Do NOT restore if `NSPasteboard.changeCount` shows another writer changed the pasteboard after our own write (the Electron app restores unconditionally; keep that behavior for parity, but a changeCount guard is a safe improvement). Be aware of types that must be skipped: `dyn.*` dynamic types are fine to copy, but "org.nspasteboard.*" markers (e.g. `org.nspasteboard.TransientType`, `ConcealedType`, `AutoGeneratedType` from clipboard managers) - copying them is harmless; when WE write the result, consider adding `org.nspasteboard.TransientType` so clipboard managers don't record it (improvement, not in the original).

### 4.4 `pasteFromClipboard()` -> Cmd+V.

### 4.5 `pressMacShortcut(key, modifiers)` (keystroke emulation)
Runs `osascript -e 'tell application "System Events" to key code <N> using {command down}'` with physical key codes: `x=7, c=8, v=9, a=0, z=6, y=16`; non-mapped keys would use `keystroke "<key>"` (never used). Modifiers clause ` using {command down}`. On failure, throws `Error(stderr||message trimmed)` (so messages like `osascript is not allowed to send keystrokes. (1002)` or `... not authorized to send Apple events to System Events. (-1743)` flow to the error UI). Swift replacement: `CGEvent(keyboardEventSource:virtualKey:keyDown:)` with `.maskCommand`, posted to `.cghidEventTap`/`.cgSessionEventTap`, requiring Accessibility trust (`AXIsProcessTrusted`); no Automation (System Events) permission needed any more. Key codes identical (ANSI layout: X=7, C=8, V=9). The key-code approach (layout independent) must be preserved. Hotkey modifiers (Ctrl+Opt+Shift) may still be held when the event is posted: set flags explicitly to `.maskCommand` only; CGEvent flags override physical state for the posted event, but verify target apps; this is why an 800 ms release wait exists.

### 4.6 `replacePlaceholder(str, value)` — global literal `%text%` replacement (`/%text%/g` with function replacer = literal). `replacePlaceholderGood(text, placeholder, value)`: same but `placeholder` treated as a RegExp source, `g` flag (comment in Russian: "create regex to find placeholder"). Used only by the translator window.

### 4.7 `playDoneSound()` — `execFile('afplay', ['/System/Library/Sounds/Glass.aiff'])`, fire-and-forget, errors ignored. Swift: `NSSound(contentsOfFile:byReference:)` or `NSSound(named: "Glass")`.

### 4.8 Speech
`speakText(text, {voice, rate})`: runs `say` (with `-v voice`, `-r rate` if given; the app never passes options) with the text piped to stdin; resolves `{success:true}` or `{success:false, error}` (error also when killed). `stopSpeaking()`: `killall say`, ignore failure, `{success:true}`. IPC in `speech.js`: `speak-text {text,type}` -> stops any current speech, sends `speech-started(type)` to the sender, speaks, sends `speech-finished(type)`; `stop-speaking` -> stop + `speech-stopped`. One voice at a time; `type` is an opaque label passed back to the renderer (from ui/speak.js). Swift: `AVSpeechSynthesizer` or `NSSpeechSynthesizer` (the system default voice is what `say` uses).

---------------------------------------------------------------------

## 5. Event bus (`bus.js`)
`bus = new EventEmitter()` (Node). Documented in the file: `settings-changed`, `busy`; plus `open-settings` (used, undocumented in bus.js).

| Event | Payload | Emitters | Consumers |
|---|---|---|---|
| `settings-changed` | none | `settings.js` (after: set-api-key, set-provider, set-model, set-general, `applyChanges()` for save-actions / save-translator), `onboarding.js` (set-provider, set-key, final step at lines 74, 95, 103) | `main.mjs`: `refreshTrayMenu()` (rebuild menu: status line, action list, pause state). Shortcut re-registration is NOT done via the bus (settings.js calls `registerShortcuts()` directly in `applyChanges`, and the tray Pause/Resume item calls `setPaused`, `registerShortcuts()`, `refreshTrayMenu()` directly) |
| `busy` | boolean | `shortcut-prompt.js` `runAction` (true at start, false in `finally`) | `main.mjs`: `setTrayBusy(busy)` switches menu-bar icon (busy template icons) and tooltip `Rekey — working…` |
| `open-settings` | tab id string `'general'`/`'actions'`/`'translator'` | `shortcut-prompt.js` (error indicator "Settings" button; error dialog "Open Settings" button), `translate-textarea.js` (`translator:open-settings` IPC) | `main.mjs`: `showSettings(tab)` |
Swift: replace with `@Observable` model / Combine `PassthroughSubject`s or `NotificationCenter`; semantics: `busy` = action in progress (one at a time), `settings-changed` = rebuild menu + re-register global hotkeys.

Tray status string (for context): `Paused` / `No API key — click to add` / `Ready · <model>`.

Other state in `shortcut-prompt.js`: `running` (single action at a time; a second hotkey while running is silently ignored), `isActionRunning()`.

---------------------------------------------------------------------

## 6. Dead, buggy, surprising, not-to-port

1. **`translater.js` is confirmed dead code.** No file imports it (grep for `translater` across all .js/.mjs returns nothing outside itself; package.json `build.files` still packages `*.js` so it ships). Exports `translateText` and `spellCheck` with hardcoded OpenAI `gpt-3.5-turbo`, Russian prompts, `'Буфер обмена пуст'`/`'Ошибка при переводе: '` strings. Do NOT port. `electron-rebuild` devDependency also unused (per CLAUDE.md).
2. Unused functions in `utils.js`: `speakText/stopSpeaking` are used (speech.js); `replacePlaceholderGood` is used (translator only); no dead functions except the legacy `getHighlightedText` unused paths (`copy` param is used). The `a,z,y` key codes in `pressMacShortcut` are unused. `keystroke "<key>"` fallback is unused.
3. Legacy compatibility only: `openAiApiKey`, `general.model` (read), `promptsSettings`, key slots `app`/`dev`, the `setModel` double-write of `model`. Port only the read-side migration (section 1.8).
4. Docs drift: CLAUDE.md/README say OpenAI only and "Decision: stay on Electron; native Swift rewrite was considered and rejected" - this rewrite contradicts that recorded decision (flag to owner, informational).
5. `getActions()` generates new UUIDs for actions lacking `id` on each call until they are saved (only seeding path saves). Harmless today because every saved action has an id; in Swift assign ids at import and persist.
6. `replacePlaceholderGood` sequential replacement can substitute `%lang%` found inside the user's text; `%text%` is replaced first, then `%lang%` over the whole prompt including the inserted text. Use single-pass substitution.
7. Google error messages from the pre-throw path (`Google returned no answer (<reason>)`) pass through `toApiError` unchanged, with `status` undefined; `shortErrorText` therefore shows `Request failed` (not specific). Safety-blocked content ends in a generic indicator; the dialog "Details" button shows the full message.
8. `isModelError` string-concats `undefined` when `apiCode` missing (`"undefined ..."`) - harmless, but do not copy literally; use optional-safe matching.
9. No request timeout for completions (see 3.1); cancellation is the only stop. No retry or 429 backoff.
10. `getApiKey` swallows decrypt errors and returns `''` -> UI shows "no key" (README: "If you click Deny, Rekey behaves as if no key is set"). A Swift app with its own Keychain item has no such failure mode.
11. Model fallback lists and default ids in `default-values.js` reference model names (e.g. `claude-haiku-5-5`, `gemini-3.5-flash-lite`, `deepseek-flash`) that may be placeholders/future ids; treat as data, keep verbatim for parity but make them easy to update.
12. electron-store writes a SHARED file read by two executables with no locking; not a pattern to port (see 1.8).
13. Settings window must suspend global shortcuts while recording a shortcut (`settings:suspend-shortcuts` -> `globalShortcut.unregisterAll()`; resume on `settings:resume-shortcuts` or window close -> `registerShortcuts()`). With Carbon `RegisterEventHotKey`/a recorder view this is not required if the recorder uses a local key monitor and global hotkeys are unregistered while recording; keep the behavior.
14. Shortcut registration (`shortcuts.js`) for context: `registerShortcuts()` = unregisterAll, clear failures; if paused -> none registered; for each action with `enabled && shortcut`: register -> `runAction(action.id)`; failures collected as `{id,name,shortcut}`; plus translator shortcut -> `openTranslateWindow({grabSelection:true})` with failure entry `{id:'translator', name:'Translation window', shortcut}`. An Electron `register` returns false when taken by another app or already registered by this app (duplicates) and throws on invalid accelerator (treated as failure). While an action runs, `Escape` is registered globally (unregistered at the end); with Carbon hotkeys on Escape, ensure it is released even on error paths (finally block in the original).

### Pseudo-spec for the Swift core (summary of interfaces)
```
enum ProviderID: String { openai, anthropic, google, deepseek }
struct Provider { name, shortName?, defaultModel, fallbackModels, keyPlaceholder, keyUrl }
struct Action { id: UUID-string, name, shortcut, prompt, mode(.replace/.copy/.window), enabled }
struct General { provider, models:[ProviderID:String], showIndicator, restoreClipboard, playSound }
struct TranslatorPrefs { shortcut, languages, prompt, selectedLanguage, switchPrev, switchNext }
LLMClient.ask(prompt, provider, model, apiKey, cancellation) async throws -> String
  errors: .noAPIKey(provider), .canceled, .api(status?, apiCode?, message, provider), .empty(provider)
LLMClient.listModels(provider, apiKey) async throws -> [String]   // 15 s timeout
```

# План переписывания Rekey на Swift

Исходник: `../hotkey-translator-electron` (~4200 строк JS). Подробные спецификации поведения лежат в `docs/spec/`:

- [01-core-and-data.md](spec/01-core-and-data.md): схема настроек, миграции, ключи API, 4 LLM-провайдера, буфер обмена.
- [02-system-integration.md](spec/02-system-integration.md): хоткеи, поток действия с таймингами, индикатор, трей, окна, IPC-каналы, разрешения, подпись.
- [03-ui.md](spec/03-ui.md): все окна, тексты контролов, дизайн-токены, рекомендации по SwiftUI/AppKit.

## Что выяснилось при анализе

1. **Исходник ещё меняется.** В Electron-репо 18 незакоммиченных файлов: идёт переход на 4 провайдера (OpenAI, Anthropic, Gemini, DeepSeek). Окно Settings пока остаётся на одном OpenAI. README и CLAUDE.md описывают только OpenAI. Портировать нужно с зафиксированного коммита.
2. **Ключи API не перенести.** Они зашифрованы через Chromium `os_crypt`: «v10» + AES-128-CBC, ключ лежит в Keychain-записи `hotkey-translator-electron Safe Storage`. Расшифровать можно, но Keychain покажет запрос доступа. Основной путь — ввести ключ заново. Импорт можно оставить как опцию.
3. **Настройки перенести можно.** Нужно прочитать `~/Library/Application Support/hotkey-translator-electron/config.json`, учесть старую форму (`general.model`, `promptsSettings`) и сохранить UUID действий. Хоткеи хранятся строками Electron (`Control+Alt+Shift+G`), для них нужен парсер в Carbon key codes.
4. **Нативный код упрощает работу с разрешениями.** `CGEvent` для ⌘X/⌘C/⌘V требует только Accessibility. Пропадают разрешение Automation (System Events), ошибка `-1743` и задержки на запуск `osascript` (+50–200 мс на каждое нажатие).
5. **Баги, которые не нужно переносить:**
   - нет single-instance lock;
   - нет таймаута у запроса к LLM;
   - `killall say` останавливает чужие процессы `say`;
   - снимок буфера теряет RTF и файлы;
   - окно перевода и действие могут одновременно работать с буфером обмена;
   - `translater.js` и `replacePlaceholderGood` — мёртвый или кривой код.
6. **Хрупкие места, которые нужно сохранить и протестировать руками:**
   - задержка 800 мс перед ⌘X/⌘C;
   - восстановление буфера через 600 мс после ⌘V;
   - индикатор никогда не берёт фокус;
   - вставка вырезанного текста обратно при ошибке или отмене.

## Архитектура

- **Swift 6, AppKit-оболочка + SwiftUI внутри окон.** Окна — синглтоны `NSWindow`/`NSPanel` с `NSHostingView`. `Settings`-сцена SwiftUI в LSUIElement-приложении работает ненадёжно.
- **Проект:** XcodeGen (`project.yml` в git, `.xcodeproj` генерируется). Его удобно править агентам, нет конфликтов в pbxproj. Сборка и тесты: `xcodebuild` из CLI.
- **Сторонних зависимостей нет.** Сеть: `URLSession` async/await. Хоткеи: своя обёртка над Carbon `RegisterEventHotKey`; KeyboardShortcuts не сообщает об ошибках регистрации. Речь: `AVSpeechSynthesizer`. Автозапуск: `SMAppService`.
- **Без App Sandbox, с hardened runtime.** Постинг клавиш в чужие приложения в песочнице не работает.

Модули (папки в одном таргете + тест-таргет):

| Модуль | Содержимое |
|---|---|
| `Core/Settings` | модель настроек (Codable), `SettingsStore`, импорт config.json, миграции |
| `Core/Secrets` | хранение ключей в Keychain по провайдерам, hint «последние 4» |
| `Core/LLM` | протокол `LLMProvider`, 4 реализации, ошибки, список моделей, таймаут, отмена |
| `System/Hotkeys` | Carbon-обёртка, парсер/форматтер accelerator-строк, suspend/resume, динамический Esc |
| `System/Keystrokes` | CGEvent ⌘X/⌘C/⌘V, ожидание по `changeCount` |
| `System/Clipboard` | полный снимок/восстановление `NSPasteboardItem` |
| `System/Permissions` | `AXIsProcessTrusted`, открытие нужной панели System Settings |
| `Flow/ActionRunner` | поток действия: replace / copy / window, отмена, ошибки, вставка обратно |
| `UI/*` | StatusItem, Indicator, Result, Translation, Onboarding, Settings |

## Этапы

Модели агентов: **Opus** — системная интеграция, поток действия и Settings (тонкая логика, много AppKit). **Sonnet** — чётко специфицированные модули. Каждый этап я проверяю сам: смотрю дифф, собираю через `xcodebuild`, гоняю тесты. Нажатия хоткеев в живых приложениях проверяешь ты.

### Этап 0. Подготовка (ты + я, последовательно)

- [x] Multi-provider рефакторинг закоммичен в Electron-репо. База порта — `0355a8c` (v1.1.0), спецификации сверены с ней.
- [x] Xcode: вызывается через `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`, `sudo` не нужен.
- [x] `git init` в `rekey-swift`, CLAUDE.md с решениями и правилами.
- [x] XcodeGen 2.49.0 установлен.
- [ ] Ты: создать сертификат подписи — `scripts/create-signing-cert.sh` (macOS спросит пароль). До этого сборки подписываются ad-hoc.

### Статус (2026-12-01)

- [x] Этап 0 — подготовка.
- [x] Этап 1 — каркас и контракты (`Rekey/Contracts/`).
- [x] Этап 2 — модули A–D слиты в master; сборка без предупреждений, 114 юнит-тестов зелёные. Ручные проверки модулей перенесены в этап 3.
- [ ] Этап 3 — поток действия и подключение сервисов. Код и юнит-тесты готовы (141 тест). Осталась ручная проверка по [MANUAL-TESTS.md](MANUAL-TESTS.md).
- [ ] Этап 4 — окна Settings, Translation, Onboarding (2026-12-02): три ветки слиты, временный диалог ключа удалён, сборка без предупреждений, юнит-тесты зелёные. Осталась ручная проверка по [MANUAL-TESTS.md](MANUAL-TESTS.md), раздел «Этап 4».
- [ ] Этап 5 — ревью, ручной чек-лист, релиз.

### Этап 1. Каркас (1 агент, Opus, последовательно)

- `project.yml`, таргеты `Rekey` + `RekeyTests`, deployment target, `LSUIElement`, entitlements, hardened runtime, подпись.
- `AppDelegate`: single-instance, Edit-меню (без него не работают ⌘C/⌘V в текстовых полях), `NSStatusItem` с существующими template-иконками и `icon.icns`.
- Скрипт `scripts/build.sh`: сборка `.app` и проверка `codesign --verify`.
- **Готово, когда** приложение запускается без иконки в Dock и с иконкой в меню-баре, а тест-таргет зелёный.

### Этап 2. Модули (4 агента параллельно, каждый в своём worktree)

| # | Модуль | Модель | Готово, когда |
|---|---|---|---|
| A | Settings + импорт config.json + Keychain | Sonnet | юнит-тесты на импорт реального образца config.json (старый и новый формат) |
| B | LLM-провайдеры (4) + ошибки + список моделей | Sonnet | тесты на сборку запросов и разбор ответов/ошибок на моках `URLProtocol` |
| C | Hotkeys + Keystrokes + Clipboard + Permissions | Opus | тесты парсера accelerator-строк; ручная проверка хоткея и ⌘C в TextEdit |
| D | Indicator (NSPanel) + Result-окно + Speech | Sonnet | индикатор у курсора не забирает фокус; окно результата с Copy/Speak |

Модули зависят только от интерфейсов каркаса, файлы не пересекаются. Ветки мержу я после ревью.

### Этап 3. Поток действия (1 агент, Opus, последовательно)

- `ActionRunner` по разделу 3 спецификации 02: тайминги, режимы результата, Esc, вставка вырезанного обратно, ошибки в индикатор или алерт, проверка Accessibility перед действием.
- Подключение к StatusItem (busy-иконка) и хоткеям.
- **Готово, когда** 4 дефолтных действия работают в TextEdit, Notes, Safari, Slack и VS Code (ручной чек-лист).

### Этап 4. Окна (3 агента параллельно)

| Окно | Модель | Сложность |
|---|---|---|
| Settings: General / Actions / Translator, рекордер хоткеев, список действий, «Try on sample text…», языки с перестановкой, ключи и модели по провайдерам, автозапуск | Opus | высокая |
| Translation: перевод выделенного, переключение языков `⌘←/⌘→` через local event monitor | Sonnet | средняя |
| Onboarding (3 шага) | Sonnet | низкая |

### Этап 5. Финиш (последовательно)

- Ревью всего кода (отдельный агент без моего контекста) и прогон ручного чек-листа из спецификации 02, раздел 10.
- README, CHANGELOG, скриншоты, сборка dmg/zip, релиз (только по твоей команде).
- Обновить в Electron-CLAUDE.md пункт «Swift rewrite rejected».

## Принятые решения (2026-12-01)

1. **macOS 14+.**
2. **Подпись — самоподписанный сертификат** «Rekey Local Signing». Accessibility не сбрасывается между сборками, Gatekeeper по-прежнему требует `xattr -cr`.
3. **Настройки:** один раз импортировать `config.json` Electron-версии, дальше хранить свой JSON в `~/Library/Application Support/Rekey/`. В Electron-конфиг не писать.
4. **Bundle ID `com.andreymorkovin.rekey.swift`** на время разработки, перед релизом вернуть `com.andreymorkovin.rekey`.

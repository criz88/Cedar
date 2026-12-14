# AGENTS.md

青杉 (Cedar) is a macOS Chinese input method whose goal is to behave and look exactly like the
system Pinyin input method, while using the 水杉 (msime) engine for better conversion.

## Product rules

- Native parity first. Every interaction (keys, candidate window, punctuation, Caps Lock, input
  source switching) should match macOS Pinyin – Simplified. When unsure, check Apple's docs
  (support.apple.com/guide/chinese-input-method) or the system IME, not other third-party IMEs.
- Never take over language switching: one Chinese input source, `TICapsLockLanguageSwitchCapable`,
  no hidden English mode, no Shift toggling.
- Shift+letter goes to the engine with `MSIME_ENGINE_KEY_SHIFT_ONLY` and `shift_letter_entry` on but
  every local mode off: a capital starts or continues the composition (`GitHub`, `Hello` offered as
  words), and never opens msime's U/E/T/… modes.
- Keep it small. No themes, skins, translation, vocabulary, cloud, or clipboard features.

## Layout

| Path | What |
| --- | --- |
| `Sources/CedarCore/Engine.swift` | Swift wrapper over the msime C ABI (`msime_engine.h`). Copies every borrowed string. |
| `Sources/CedarCore/InputSession.swift` | Key handling: routing to the engine, which keys become candidate-window commands (mirrors the system Pinyin), smart punctuation. Platform independent and unit-tested. |
| `Sources/CedarCore/Preferences.swift` | User settings and their mapping to engine session options. |
| `Sources/CedarCore/PersonalWord.swift` | Rows of the Words / Quick Phrases lists. A word the engine learns is also filed under its 五笔 86/98 codes; the list folds those into the pinyin row and removes them with it (the engine does not). |
| `Sources/CedarCore/Sorting.swift` | Sorting-bar modes: radical/stroke/emoji tables and the 拆字 lookup. |
| `App/Sources/Settings/` | Settings, a separate process of the bundle (`Cedar --settings`, launched by `SettingsLauncher` from the input menu) so its text fields can use Cedar itself. Laid out like System Settings: AppKit shell (`SettingsWindowController`: split view, native unified toolbar with `displayMode = .iconOnly` (52pt like System Settings; with labels it is 66pt), fixed 720pt width, green button zooms to screen height (no full screen), sidebar icons centred under the close button, sidebar with coloured Hugeicons tiles, app menu with About while open) + SwiftUI grouped forms for option pages (`SettingsPanes`) + AppKit lists (`UserWordsViewController`: words and quick phrases, add/edit sheet validated by the engine). Don't put tables/lists inside a SwiftUI `Form`: they don't scroll. |
| `App/Resources/Icons` | Hugeicons Free SVGs (MIT), exported by `scripts/make-icons.py` (pinned version). `App/Resources/AppIcon.icon` (Icon Composer 27.2 Liquid Glass document, compiled by Xcode into `Assets.car` + `AppIcon.icns`) from `scripts/make-app-icon.swift`. |
| `App/Resources/Localizable.xcstrings` | UI strings: English source, zh-Hans, zh-Hant (Taiwan), zh-HK. Input source names are in `*.lproj/InfoPlist.strings`. |
| `App/Resources/Engine/msime-others.db` | Our emoji database for the engine (generated, committed). |
| `App/Sources/` | InputMethodKit host: `InputController` (IMK entry), `ClientHandler` (marked text, commits), `CandidateWindow` (the system candidate window, see below), `IMKPrivate.h/.m` (private IMK declarations + exception guard), `PreferencesMenu` (input menu), `EngineHost` (shared session + persisted prefs), `CandidateSmokeTest` (`--candidate-smoke`). |
| `Tools/imk-research` | Class/protocol dumpers and a selector symbolizer for shared-cache disassembly; how the system UI was found. |
| `Tools/cedar-probe` | CLI to feed keys to the engine and print state. Use it to learn engine behaviour before coding against it. |
| `scripts/` | `fetch-engine.sh` (vendor), `install.sh` (build + install + register), `input-source.swift` (TIS register/enable/select/status), `make-icon.swift` (menu icon). |
| `project.yml` | XcodeGen spec. `Cedar.xcodeproj` is generated and not committed. |

## Input sources

Like Apple's Chinese input methods, each way of typing is its own input source under its
language (`InputMode`, `Info.plist`): Simplified 拼音 (`….Hans`), 双拼 (`….Shuangpin.Hans`),
五笔 (`….Wubi`); Traditional 注音 (`….Zhuyin`), 拼音 (`….Hant`), 双拼 (`….Shuangpin.Hant`); Cantonese 粤拼
(`….Jyutping`, `yue-Hant`). Users add them only in System Settings › Keyboard › Input Sources;
Settings holds per-method options (双拼布局, 五笔版本…), as Apple's do. One engine session is
prepared for all five schemes and `switch_scheme`s (≈1 ms) when IMK reports the mode through
`setValue(_:forTag: kTextServiceInputModePropertyTag)`.

- 五笔 / 注音 / 粤拼 data come from the matching msime-dictionary release (pinned in `engine.env`,
  licenses in `Vendor/data/licenses`). 五笔 is pre-merged into `msime-pinyin.db` by
  `fetch-engine.sh`, and `Engine.prepareRuntime` seeds new generations via APFS `clonefile(2)`
  before `msime_engine_prepare_runtime_for` validates and replays `msime_user.db` (cold prepare
  ≈5–20 ms; installers also run `Cedar --prepare`); 注音 and 粤拼 are read through
  `language_dictionaries`.
- 注音 follows Apple's 繁體注音 guide (`InputSession.handleZhuyin`): standard keyboard (digits and
  `,./;-` are bopomofo, also from idle); text converts as you type; Space after a complete syllable
  opens the candidates (before one it is the first tone), Space again moves down a row; Return
  picks / enters; Esc closes the list; ⇧⌫ removes the last key (re-typed into the engine);
  shifted keys are punctuation (`<` → ，). The engine has no caret inside a zhuyin sentence and
  MOVE_LEFT would commit, so ←/→ are swallowed while composing.
- Traditional 拼音/双拼: the engine writes Simplified, so `InputSession` converts what it shows and
  commits with `ChineseConverter` (OpenCC 1.4.2, `App/Resources/OpenCC`): Taiwan forms, or Hong
  Kong forms when the region is HK/MO. Picks commit from the unconverted list and are converted
  once; the sentence model gets Simplified context. 粤拼's dictionary is already Traditional.
- 五笔 (host rules): a fifth key enters the highlighted candidate and starts the next code; a
  unique four-key code commits at once (setting); picks are never held inline.
- Name it 五笔, not 王码 / 五笔字型 (trademarks; upstream asks for this).

## Settings ⇄ input method

Both processes share the preferences domain and `EngineHost`. Distributed notifications
(`app.cedar.preferences` / `.release` / `.released` / `.reload`, object = sender pid) carry
preference changes both ways and the dictionary lease: an edit from Settings that gets
`MSIME_ENGINE_BUSY` asks the input method to close its sessions, retries, then asks it to reopen
(which also reloads quick phrases). The input method takes the data back after 5 s regardless.

Settings shares the input method's bundle ID, so while it runs imklaunchagent finds the bundle
"running" and never starts the input method (clients log `NO Endpoint`; Cedar cannot type and the
input menu has no Cedar items). `postinstall` kills every `Cedar` and reopens only Settings, so
Settings starts the input method itself (`SettingsLauncher.startInputMethodIfNeeded`, installed
copies only).

Host-side features (not engine options): quick phrases (personal-dictionary `quick_phrase` entries,
offered first when the input equals the key; the engine only uses them in its K mode),
punctuation replacements (applied to the mark a punctuation key produced), ⇧⌫ / input menu
"Forget Selected Word" (`msime_engine_remove`), sentence correction (←/→ send
`CONVERSION_LEFT/RIGHT`; the marked text shows `state.conversion` with the focus selected; Space
with no replacements and Return commit it). The engine's `punctuation.paired` does nothing on the
key path (it is for hosts that auto-close brackets), so paired punctuation is not offered.

## Upstream engine

- Pinned in `scripts/engine.env` (msime-engine-capi release + quanpin data pack + SHA-256 from the
  release's `SHA256SUMS`). `fetch-engine.sh` downloads, verifies, and wraps the static library as
  `Vendor/MSIMEEngine.xcframework` (module `CMSIMEEngine`). `Vendor/` is not committed.
- Upgrading: bump versions/checksums (and `MSIME_DATA_CONTENT_ID` when data changes) in
  `engine.env`, run `scripts/fetch-engine.sh`, `swift test`, then probe changed behaviour.
  Only `Engine.swift` should need edits for ABI additions; the C ABI is append-only within major 1.
- Key routing must follow the upstream README "按键路由" section (letters → `key_char`,
  `spelling_symbols` → `key_char`, other punctuation → `key_punct`, digits → `key_char` then select).

## System candidate window

The built-in Pinyin's candidate window is InputMethodKit's own `IMKCandidates`
(`CIMCandidateController : IMKCandidates` in CoreChineseEngine) with panel type
`kIMKScrollingGridCandidatePanel`, fed through private API: an `IMKCandidateListDictionary`,
sorting modes, and a delegate implementing `IMKCandidatesDelegate`. `CandidateWindow` does the
same; `InputSession` maps keys to window commands following `-[CIMPinyinEngine handleITABCEvent]`.
Details and the reverse-engineering workflow: `Tools/imk-research/README.md`.

- Private API is declared in `App/Sources/IMKPrivate.h`, checked at runtime
  (`YPCandidateWindowSupported`), and every call is wrapped in `YPCatch`.
- The window reports highlight/picks by handing back the `IMKCandidate` objects we created; map
  them to engine indexes by identity, never by text.
- After a macOS update run `--candidate-smoke`. If it fails, re-derive with `Tools/imk-research`.
- Sorting bar: 词频 (engine order), 部首 / 笔画 (single characters grouped via Unihan), 表情, 拆字 (a
  second engine session in chaizi mode). IMK only fits the bar into the window when there are at
  least two modes.

## Generated data

`scripts/make-tables.py` (needs `Vendor/` first) writes `App/Resources/Tables/*.tsv` and
`App/Resources/Engine/msime-others.db`; outputs are committed, sources pinned in the script:
Unihan (radicals/strokes), rime-ice `opencc/emoji.txt` (word → emoji, GPL-3.0, curated for typing),
Unicode `emoji-test.txt` (qualified forms, category, order), and readings from the vendored
`msime-pinyin.db`. The engine's own `msime-others.db` is not used: upstream marks its emoji and
kaomoji sources as unrecorded. With `expressive.emoji_candidates` the engine mixes emoji in itself
(你好 → 👋 second, like macOS Pinyin). The build copies the database into the bundle's `Dictionary`.
- Expand/collapse below the text: IMKUIPanel animates the window frame and its content clip view
  separately; the system IMEs run as extensions whose host animates the frame, but in an IMKServer
  process the two drift and the first line dips. `YPInstallTopAnchoredPanelResize` (IMKPrivate.m)
  swaps that method for top-anchored resizes: content pinned to the top, only the frame animates.
- `--candidate-smoke` uses a stand-in text client and, with Screen Recording permission, films the
  animation (ScreenCaptureKit, 120 fps) and fails if the highlighted first candidate moves >1pt.
  Without the fix it measures ~40pt; judge animation changes with it, not with view frames.

## Commands

```sh
scripts/fetch-engine.sh          # once, and after bumping engine.env
swift test                       # core tests against the real engine + data
swift run cedar-probe nihao "<space>" "<punct:,>"   # inspect engine behaviour
scripts/install.sh               # Debug build (CedarDev.app, isolated .dev ID/data) → ~/Library/Input Methods
scripts/install.sh Release       # Release build (Cedar.app) → ~/Library/Input Methods
scripts/make-pkg.sh              # user installer: home-folder install, registers but never enables
swift scripts/input-source.swift [--dev] status
xcodegen generate && xcodebuild -project Cedar.xcodeproj -scheme Cedar build   # app only
build/DerivedData/Build/Products/Debug/CedarDev.app/Contents/MacOS/CedarDev --settings [section] -AppleLanguages '(zh-Hant)'
                                 # settings window alone, optionally in another language
build/DerivedData/Build/Products/Debug/CedarDev.app/Contents/MacOS/CedarDev --candidate-smoke
                                 # drive the system candidate window on this macOS; exits 1 on regressions
```

Anything shipped must be universal (Intel Macs get no error from the installer, just a dead input
source). `xcodebuild -scheme` without `-destination` builds only the first destination (My Mac,
arm64) despite `ARCHS`, so `make-pkg.sh` and CI pass `-destination generic/platform=macOS` and
check `lipo -archs`.

After the first install macOS may need a log out/in before the source appears. Reinstalling kills
the running `Cedar` process; IMK relaunches it on the next keystroke. Logs:
`log stream --predicate 'subsystem == "app.cedar.inputmethod.Cedar"'`.

## Conventions

- `CedarCore` is Swift 6 (strict concurrency). The app target is Swift 5 mode with minimal
  concurrency checking because InputMethodKit is not concurrency-annotated; all IMK callbacks
  arrive on the main thread.
- Behaviour changes to key handling go in `InputSession` with a test in
  `Tests/CedarCoreTests/InputSessionTests.swift` first. Tests use the real engine with
  learning disabled so rankings are stable.
- Do not draw candidate UI ourselves. Look, layout and animation come from InputMethodKit.
- New UI strings: write English in code (`String(localized:)` / SwiftUI literals) and add zh-Hans,
  zh-Hant and zh-HK to `Localizable.xcstrings` in the same change. Terms follow Apple's own
  localizations (半角 / 半形, 设置 / 設定).
- Preferences must decode settings saved by older versions: add new fields to
  `Preferences.init(from:)` with `decodeIfPresent`.
- Info.plist: input mode keys cannot use build-setting variables in dictionary keys; the mode id
  `app.cedar.inputmethod.Cedar.Hans` is spelled out.
- Commit messages: imperative summary line, body explains why.

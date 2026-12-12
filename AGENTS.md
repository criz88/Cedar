# AGENTS.md

原拼 (Yuanpin) is a macOS Chinese input method whose goal is to behave and look exactly like the
system Pinyin input method, while using the 水杉 (msime) engine for better conversion.

## Product rules

- Native parity first. Every interaction (keys, candidate window, punctuation, Caps Lock, input
  source switching) should match macOS Pinyin – Simplified. When unsure, check Apple's docs
  (support.apple.com/guide/chinese-input-method) or the system IME, not other third-party IMEs.
- Never take over language switching: one Chinese input source, `TICapsLockLanguageSwitchCapable`,
  no hidden English mode, no Shift toggling.
- Keep it small. No themes, skins, translation, vocabulary, cloud, or clipboard features.

## Layout

| Path | What |
| --- | --- |
| `Sources/YuanpinCore/Engine.swift` | Swift wrapper over the msime C ABI (`msime_engine.h`). Copies every borrowed string. |
| `Sources/YuanpinCore/InputSession.swift` | Key handling: routing to the engine, which keys become candidate-window commands (mirrors the system Pinyin), smart punctuation. Platform independent and unit-tested. |
| `Sources/YuanpinCore/Preferences.swift` | User settings and their mapping to engine session options. |
| `App/Sources/` | InputMethodKit host: `InputController` (IMK entry), `ClientHandler` (marked text, commits), `CandidateWindow` (the system candidate window, see below), `IMKPrivate.h/.m` (private IMK declarations + exception guard), `PreferencesMenu` (input menu), `EngineHost` (shared session + persisted prefs), `CandidateSmokeTest` (`--candidate-smoke`). |
| `Tools/imk-research` | Class/protocol dumpers and a selector symbolizer for shared-cache disassembly; how the system UI was found. |
| `Tools/yuanpin-probe` | CLI to feed keys to the engine and print state. Use it to learn engine behaviour before coding against it. |
| `scripts/` | `fetch-engine.sh` (vendor), `install.sh` (build + install + register), `input-source.swift` (TIS register/enable/select/status), `make-icon.swift` (menu icon). |
| `project.yml` | XcodeGen spec. `Yuanpin.xcodeproj` is generated and not committed. |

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
- Sorting bar shows only 词频 (the engine has no radical/stroke ordering).

## Commands

```sh
scripts/fetch-engine.sh          # once, and after bumping engine.env
swift test                       # core tests against the real engine + data
swift run yuanpin-probe nihao "<space>" "<punct:,>"   # inspect engine behaviour
scripts/install.sh               # Release build → ~/Library/Input Methods, register + enable
swift scripts/input-source.swift status
xcodegen generate && xcodebuild -project Yuanpin.xcodeproj -scheme Yuanpin build   # app only
build/DerivedData/Build/Products/Debug/Yuanpin.app/Contents/MacOS/Yuanpin --candidate-smoke
                                 # drive the system candidate window on this macOS; exits 1 on regressions
```

After the first install macOS may need a log out/in before the source appears. Reinstalling kills
the running `Yuanpin` process; IMK relaunches it on the next keystroke. Logs:
`log stream --predicate 'subsystem == "app.yuanpin.inputmethod.Yuanpin"'`.

## Conventions

- `YuanpinCore` is Swift 6 (strict concurrency). The app target is Swift 5 mode with minimal
  concurrency checking because InputMethodKit is not concurrency-annotated; all IMK callbacks
  arrive on the main thread.
- Behaviour changes to key handling go in `InputSession` with a test in
  `Tests/YuanpinCoreTests/InputSessionTests.swift` first. Tests use the real engine with
  learning disabled so rankings are stable.
- Do not draw candidate UI ourselves. Look, layout and animation come from InputMethodKit.
- Info.plist: input mode keys cannot use build-setting variables in dictionary keys; the mode id
  `app.yuanpin.inputmethod.Yuanpin.Hans` is spelled out.
- Commit messages: imperative summary line, body explains why.

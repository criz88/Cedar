# 原拼 Yuanpin

A Chinese Pinyin input method for macOS that looks and behaves like the built-in Pinyin – Simplified,
powered by the open-source [水杉输入法 engine](https://github.com/metasequoiaime/msime) for better
sentence conversion.

- One Chinese input source; Caps Lock switching to ABC works exactly like the system IME.
- The system's own candidate window (the one macOS Pinyin uses, with its expand animation), and the
  same keys: digits to pick, ← → to move, ↓ `=` `]` / ↑ `[` `-` between lines, Space to pick,
  Return for letters, Esc to cancel.
- Chinese punctuation with ASCII after digits (`3.14`, `1,000`); `⌥⇧H` or the input menu switches to
  half-width punctuation.
- English words, emoji and symbols among the candidates (`github` → GitHub, `nihao` → 你好 👋,
  `duihao` → ✓), optional next-word predictions, sentence correction with ←/→, ⇧⌫ to forget a word.
- Your own words and quick phrases; any Chinese punctuation mark can be replaced (「」 quotes).
- 全拼 and 双拼 (小鹤, 自然码, 微软, 智能 ABC, 首道), fuzzy pinyin, spelling correction, local learning
  with a learned-words list; all in Yuanpin Settings (input menu → Open Yuanpin Settings…). Sidebar icons: Hugeicons (MIT).
- Input sources like Apple's: Simplified 拼音 / 双拼 / 五笔, Traditional 注音 / 拼音 / 双拼
  (OpenCC conversion, Taiwan or Hong Kong forms by region), Cantonese 粤拼.
- English, Simplified Chinese, Traditional Chinese (Taiwan) and Traditional Chinese (Hong Kong) UI.

## Build and install

Requires Xcode 16+, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and macOS 14+.

```sh
scripts/install.sh
```

This fetches the pinned engine and dictionary, builds a Release app, installs it to
`~/Library/Input Methods/Yuanpin.app`, and enables the Simplified input source (a development
shortcut).

To build the installer for users:

```sh
scripts/make-pkg.sh        # → build/Yuanpin-<version>.pkg (unsigned)
```

The package installs into the user's home folder without an administrator password and only
registers the input sources. Like Apple's input methods, users then add **原拼** under Simplified or
Traditional Chinese in System Settings → Keyboard → Input Sources; the installer's last page and
Yuanpin Settings say how. Log out and in once if it is not listed after the very first install.

## License

GPL-3.0-only. The engine (`msime-engine-capi`) is MPL-2.0 and the bundled dictionary is GPL-3.0 /
CC-BY-SA-4.0; their notices are shipped in `Yuanpin.app/Contents/Resources/Licenses`. Generated
data in `App/Resources` comes from Unihan and Unicode emoji data (Unicode License v3) and rime-ice
(GPL-3.0); see `scripts/make-tables.py`.

# 青杉 Cedar

[简体中文](README.md) | English

[![Release](https://img.shields.io/github/v/release/criz88/Cedar?include_prereleases&label=Release)](https://github.com/criz88/Cedar/releases)
[![CI](https://img.shields.io/github/actions/workflow/status/criz88/Cedar/ci.yml?label=CI)](https://github.com/criz88/Cedar/actions/workflows/ci.yml)
[![macOS](https://img.shields.io/badge/macOS-14.0%2B-blue)](https://github.com/criz88/Cedar/releases)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-green.svg)](LICENSE)

**Cedar (青杉)** is an open-source Chinese input method for macOS designed to look and behave just like Apple's built-in Chinese input methods, powered by the open-source [Metasequoia IME engine (msime)](https://github.com/metasequoiaime/msime) for stronger sentence conversion.

Focused strictly on typing—no themes, no cloud sync, no telemetry, and no bloat.

---

## Features

- **Native macOS candidate window & feel**
  - Uses InputMethodKit's own `IMKCandidates` panel directly—giving you the exact look, expand animation, grid navigation, and sorting bar (Frequency / Radical / Strokes / Emoji / Chaizi) of macOS Pinyin.
  - Respects macOS input source switching: no hidden English mode, no Shift toggling, and full `Caps Lock` switching to ABC just like the system IME.
- **Per-method input sources** (just like Apple's Chinese input methods, added individually in System Settings)
  - **Simplified Chinese**: Pinyin (Quanpin), Shuangpin (Xiaohe, Ziranma, Microsoft, Smart ABC, Shoudao), Wubi (86 / 98)
  - **Traditional Chinese**: Zhuyin (standard keyboard following Apple's Traditional Zhuyin key bindings), Pinyin, Shuangpin (OpenCC conversion with Taiwan or Hong Kong forms chosen automatically by region)
  - **Cantonese**: Jyutping
- **Smarter candidates & editing**
  - Mixed English & capitalized words (`github` → `GitHub`, `Hello` stays in the composition with English offered first).
  - Inline emoji, symbols, and date/time candidates (`nihao` → 你好 👋, `duihao` → ✓, `riqi` / `shijian` / `xingqi`).
  - Smart punctuation (ASCII `.` `,` `:` after digits like `3.14` and `1,000`); `⌥⇧H` toggles half-width punctuation; replace any Chinese punctuation mark or switch between curly (`“ ”`) and corner (`「 」`) quotes in one click.
  - Optional next-word predictions, `←`/`→` word-by-word sentence correction, and `⇧⌫` to forget a highlighted candidate.
- **Offline learning & personal dictionary**
  - Fuzzy pinyin, typing autocorrection, configurable frequency ranking, custom words, and quick phrases—all stored locally.
  - Native System Settings-style preferences window localized in English, Simplified Chinese, Traditional Chinese (Taiwan), and Traditional Chinese (Hong Kong).
- **Built-in updates**
  - Checks GitHub Releases directly, verifies SHA-256 checksums and Apple code signatures, and installs updates into your home folder without requiring an administrator password (with an opt-in pre-release channel for alpha/beta builds).

---

## Installation

### Requirements

- **macOS 14.0 (Sonoma)** or later
- Universal binary (Apple Silicon & Intel)

### Install

1. Download the latest `Cedar-<version>.pkg` from [GitHub Releases](https://github.com/criz88/Cedar/releases).
2. Open the `.pkg` installer. It installs `Cedar.app` into `~/Library/Input Methods/` **without an administrator password** and registers the input sources without modifying your active list.
3. Open **System Settings → Keyboard → Input Sources**, click **Edit… → +**, and add **Cedar (青杉)** under Simplified Chinese, Traditional Chinese, or Cantonese.
4. If Cedar does not appear in the list after the very first install, log out of macOS and log back in once.

### Update & Uninstall

- **Update**: Open the input menu → **Open Cedar Settings…** → **General → Software Update**, or download and run a newer `.pkg` directly (your settings and learned dictionary are preserved).
- **Uninstall**: Remove Cedar from **System Settings → Keyboard → Input Sources**, then remove the bundle:
  ```sh
  rm -rf ~/Library/Input\ Methods/Cedar.app
  # Optionally remove local user dictionary and preferences:
  rm -rf ~/Library/Application\ Support/Cedar ~/Library/Caches/app.cedar.inputmethod.Cedar
  defaults delete app.cedar.inputmethod.Cedar 2>/dev/null || true
  ```

---

## Keyboard Shortcuts

| Key | Action |
| --- | --- |
| `Space` / Digits | Pick candidate (in Zhuyin, `Space` after a complete syllable opens candidates) |
| `Return` | Commit raw letters or converted sentence |
| `Esc` | Cancel composition / close candidate list |
| `←` `→` | Move caret (or step through words when sentence correction is enabled) |
| `↓` `=` `]` / `↑` `-` `[` | Move between candidate rows / expand grid |
| `⌥⇧H` | Toggle half-width / full-width punctuation |
| `⇧⌫` | Forget highlighted candidate word |
| `Caps Lock` | Switch between Cedar and ABC (follows macOS setting) |

---

## Privacy

All conversion, dictionary lookups, and learning happen 100% locally on your Mac. Nothing you type is ever sent anywhere. Cedar only contacts the GitHub Releases API when automatic update checks are enabled or when you manually click **Check for Updates**.

---

## Build from Source

Requires macOS 14+, Xcode 26+ (to compile the Liquid Glass `AppIcon.icon`), and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
# Dev install: fetch pinned engine + dictionaries, build Release, install to ~/Library/Input Methods
scripts/install.sh

# Run core tests against the real engine
swift test

# Build user installer → build/Cedar-<version>.pkg
scripts/make-pkg.sh
```

See [AGENTS.md](AGENTS.md) for architecture notes and development conventions.

---

## License & Acknowledgments

Licensed under [GNU General Public License v3.0 (GPL-3.0-only)](LICENSE).

Cedar builds on the following open-source projects and datasets (full notices are shipped in `Cedar.app/Contents/Resources/Licenses`):

- **[msime-engine-capi](https://github.com/metasequoiaime/msime)** — MPL-2.0
- **[msime-dictionary](https://github.com/metasequoiaime/msime-dictionary)** (including rime-ice, zhwiki, libchewing, rime-cantonese) — GPL-3.0 / CC-BY-SA-4.0 / CC-BY-4.0 / LGPL / MIT
- **[OpenCC](https://github.com/BYVoid/OpenCC)** — Apache-2.0 (Simplified/Traditional conversion tables)
- **[Unicode Unihan & Emoji Data](https://unicode.org/license.txt)** — Unicode License v3 (radicals, strokes, and emoji metadata)
- **[rime-ice](https://github.com/iDvel/rime-ice)** — GPL-3.0 (curated emoji mappings)
- **[Hugeicons](https://hugeicons.com)** — MIT (Settings sidebar icons)

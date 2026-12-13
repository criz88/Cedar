# 青杉 Cedar

简体中文 | [English](README.en.md)

[![Release](https://img.shields.io/github/v/release/criz88/Cedar?include_prereleases&label=Release)](https://github.com/criz88/Cedar/releases)
[![CI](https://github.com/criz88/Cedar/actions/workflows/ci.yml/badge.svg)](https://github.com/criz88/Cedar/actions/workflows/ci.yml)
[![macOS](https://img.shields.io/badge/macOS-14.0%2B-blue)](https://github.com/criz88/Cedar/releases)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-green.svg)](LICENSE)

**青杉（Cedar）** 是一款专为 macOS 打造的开源中文输入法。它的外观、按键习惯与交互体验全面对齐 macOS 系统自带中文输入法，底层采用开源的 [水杉输入法引擎（msime）](https://github.com/metasequoiaime/msime) 提供更准确流畅的整句转换。

专注打字本身——没有主题皮肤、没有云端同步、没有广告与多余功能。

---

## 核心特性

- **原生候选窗与交互**
  - 直接驱动 macOS 系统自带的 `IMKCandidates` 候选窗，拥有与系统拼音一致的视觉样式、展开动画、网格导航及排序栏（词频 / 部首 / 笔画 / 表情 / 拆字）。
  - 遵循系统输入法切换理念：不内置隐藏英文模式、不劫持 `Shift` 切换中英，`Caps Lock` 切换 ABC 与系统拼音体验完全一致。
- **多输入方案，独立输入源**（与 Apple 原生输入法一样，按需在系统设置中添加）
  - **简体中文**：拼音（全拼）、双拼（小鹤 / 自然码 / 微软 / 智能 ABC / 首道）、五笔（86 / 98）
  - **繁体中文**：注音（标准键盘，遵循 Apple 繁体注音按键规范）、拼音、双拼（通过 OpenCC 转换，按系统地区自动适配台湾 / 香港字形）
  - **粤语**：粤拼
- **更聪明的候选与编辑体验**
  - 中英混输与大写英文词（`github` → `GitHub`，`Hello` 保持在输入串中并优先提供英文候选）。
  - 候选内置 Emoji、常用符号与日期时间（`nihao` → 你好 👋，`duihao` → ✓，`riqi` / `shijian` / `xingqi`）。
  - 智能中英文标点（数字后自动输出半角 `.` `,` `:` 如 `3.14`、`1,000`）；`⌥⇧H` 快速切换半角标点；支持自定义任意中文标点替换及一键切换弯引号 `“ ”` / 直角引号 `「 」`。
  - 可选联想词预测、`←` / `→` 逐词修改整句、`⇧⌫` 一键遗忘错词。
- **完全离线与本地学习**
  - 模糊音、常见拼写纠错、可调节词频策略、自造词与快捷短语管理，全部在本地完成。
  - 原生系统设置风格界面，支持简体中文、繁体中文（台湾）、繁体中文（香港）与英文四种界面语言。
- **应用内检查与更新**
  - 内置 GitHub Releases 更新检查器，支持 SHA-256 与签名校验，免密码静默升级（可在「设置 → 通用 → 软件更新」中开关自动检查或接收 Alpha/Beta 测试版）。

---

## 安装与使用

### 系统要求

- **macOS 14.0 (Sonoma)** 及以上
- 原生通用安装包（同时支持 Apple Silicon 与 Intel Mac）

### 安装步骤

1. 前往 [Releases 页面](https://github.com/criz88/Cedar/releases) 下载最新的 `Cedar-<version>.pkg`。
2. 双击运行安装包。安装包会将 `Cedar.app` 安装到当前用户的 `~/Library/Input Methods/` 目录，**无需管理员密码**，也不会擅自修改你的输入法列表。
3. 打开 **系统设置 → 键盘 → 输入法**，点击 **编辑… → +**，在「简体中文」「繁体中文」或「粤语」下选择并添加你需要的 **青杉** 输入法。
4. 如果首次安装后列表中暂未显示青杉，请注销 macOS 并重新登录一次。

### 更新与卸载

- **更新**：点击菜单栏输入法图标 → **打开青杉设置…** → **通用 → 软件更新**，即可一键检查并安装更新；也可直接下载新版 `.pkg` 覆盖安装，个人词库与设置会完整保留。
- **卸载**：先在「系统设置 → 键盘 → 输入法」中移除青杉，然后删除应用文件：
  ```sh
  rm -rf ~/Library/Input\ Methods/Cedar.app
  # 如需同时清除本地词库与偏好设置（可选）：
  rm -rf ~/Library/Application\ Support/Cedar ~/Library/Caches/app.cedar.inputmethod.Cedar
  defaults delete app.cedar.inputmethod.Cedar 2>/dev/null || true
  ```

---

## 常用按键

| 按键 | 功能 |
| --- | --- |
| `Space` / 数字键 | 选择候选词（注音模式下，完整音节后按 `Space` 打开候选窗） |
| `Return` | 提交当前输入的字母或整句 |
| `Esc` | 取消当前输入 / 关闭候选窗 |
| `←` `→` | 移动光标（开启逐词改句时用于在已转换句子中选择要替换的词） |
| `↓` `=` `]` / `↑` `-` `[` | 候选翻行 / 展开候选网格 |
| `⌥⇧H` | 切换全角 / 半角标点 |
| `⇧⌫` | 遗忘当前高亮的候选词 |
| `Caps Lock` | 在青杉与 ABC 之间快速切换（沿用系统设置） |

---

## 隐私说明

青杉的所有拼音转换、词库查询与词频学习均在本地离线运行，不会上传任何输入内容或个人词库。应用仅在你启用「自动检查更新」或手动点击「检查更新」时，向 GitHub Releases API 查询公开版本信息。

---

## 从源码构建

构建需要 macOS 14+、Xcode 26+（用于编译 Liquid Glass 应用图标 `AppIcon.icon`）与 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。

```sh
# 开发安装：拉取锁定版本的引擎与词库、构建 Release 版并安装到 ~/Library/Input Methods
scripts/install.sh

# 运行核心单元测试
swift test

# 构建用户安装包 → build/Cedar-<version>.pkg
scripts/make-pkg.sh
```

更多架构说明与开发约定请参考 [AGENTS.md](AGENTS.md)。

---

## 开源许可与致谢

本项目采用 [GNU General Public License v3.0 (GPL-3.0-only)](LICENSE) 开源许可。

青杉站在以下优秀开源项目和数据之上（完整许可文本随应用打包在 `Cedar.app/Contents/Resources/Licenses`）：

- **[水杉输入法引擎（msime-engine-capi）](https://github.com/metasequoiaime/msime)** — MPL-2.0
- **[msime-dictionary](https://github.com/metasequoiaime/msime-dictionary)**（含 rime-ice、zhwiki、libchewing、rime-cantonese 等词库）— GPL-3.0 / CC-BY-SA-4.0 / CC-BY-4.0 / LGPL / MIT 等
- **[OpenCC](https://github.com/BYVoid/OpenCC)** — Apache-2.0（简繁转换词表与规则）
- **[Unicode Unihan & Emoji Data](https://unicode.org/license.txt)** — Unicode License v3（部首、笔画与 Emoji 数据）
- **[rime-ice](https://github.com/iDvel/rime-ice)** — GPL-3.0（Emoji 词表）
- **[Hugeicons](https://hugeicons.com)** — MIT（设置侧边栏图标）

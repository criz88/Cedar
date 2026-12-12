# InputMethodKit research tools

How the system Pinyin candidate window was found, and how to re-check it after a macOS update.
None of these ship in the app.

```sh
IMK=/System/Library/Frameworks/InputMethodKit.framework/Versions/A/InputMethodKit
CCE=/System/Library/PrivateFrameworks/CoreChineseEngine.framework/Versions/A/CoreChineseEngine
for t in list-classes dump-class dump-protocol symbolize; do swiftc -O $t.swift -o /tmp/$t; done

/tmp/list-classes $CCE                      # CIMInputController, CIMCandidateController, CIMPinyinEngine ...
/tmp/dump-class $CCE:$IMK CIMCandidateController IMKCandidates IMKCandidatesPrivate
/tmp/dump-protocol IMKCandidatesDelegate
dyld_info -arch arm64e -disassemble $CCE | /tmp/symbolize $CCE:$IMK > /tmp/cce.txt
grep -n 'CIMPinyinEngine handleITABCEvent' /tmp/cce.txt   # native key routing for the candidate window
```

Findings this app relies on (macOS 27):

- `CIMCandidateController : IMKCandidates`; the built-in Pinyin uses panel type
  `kIMKScrollingGridCandidatePanel` (`IMKUIExpandableCandidateWindowController`).
- `IMKCandidateBasedInputController -showCandidateListDictionary:sortingModes:selectedSortingMode:alignment:`
  sets sorting modes, alignment, an `IMKCandidateListDictionary`, the selected mode, then `show:`.
- The window needs a delegate implementing `IMKCandidatesDelegate`; without one, collapsing raises.
- `handleITABCEvent` (horizontal layout): digits → `numberKeyPressed:`; `=` `]` ↓ → `moveDown:`;
  `[` ↑ → `moveUp:`; `-` → `moveUp:` only after the highlight moved; ← → `moveLeft:` unless on the
  first candidate (then the caret moves); → → `moveRight:` only with the caret at the end;
  PageUp/PageDown → `pageUp:`/`pageDown:`; Tab when expanded → next/previous sorting method.

`Yuanpin --candidate-smoke` exercises the real `CandidateWindow` against the running OS.

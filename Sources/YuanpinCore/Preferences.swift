import Foundation

/// User-facing settings. Deliberately small: only what macOS's own Pinyin offers plus shuangpin.
public struct Preferences: Codable, Equatable, Sendable {
    public enum Layout: String, Codable, CaseIterable, Sendable {
        case quanpin
        case xiaohe, ziranma, microsoft, smartABC = "smart_abc", shoudao

        public var isShuangpin: Bool { self != .quanpin }
    }

    public var layout: Layout = .quanpin
    /// Always type ASCII punctuation, like ABC, while still composing Chinese.
    public var halfWidthPunctuation = false
    public var fuzzyPinyin: Set<String> = []

    public init() {}

    public static let allFuzzyRules = ["z_zh", "c_ch", "s_sh", "n_l", "f_h", "r_l", "an_ang", "en_eng", "in_ing", "ian_iang", "uan_uang"]
}

public enum EngineOptions {
    /// Session options JSON (minus `version`/`paths`) for the given preferences.
    public static func make(_ prefs: Preferences) -> [String: Any] {
        var options: [String: Any] = [
            "scheme": prefs.layout.isShuangpin ? "shuangpin" : "quanpin",
            "enabled_schemes": ["quanpin", "shuangpin"],
            "autocorrect": ["transposition", "neighbor"],
            "fuzzy_pinyin": prefs.fuzzyPinyin.sorted(),
            // About one collapsed row of the system candidate window.
            "first_page_rows": 6,
            "next_word_prediction": false,
            "frequency": ["mode": "promote"],
            "punctuation": [
                "chinese": true,
                "paired": false,
                "lock": prefs.halfWidthPunctuation ? "ascii" : "follow",
            ],
            "english": ["mixed_candidates": false],
            // macOS Pinyin types Shift+letter literally; no hidden mode switches.
            "local_modes": ["shift_letter_entry": false],
        ]
        if prefs.layout.isShuangpin {
            options["shuangpin"] = ["profile": prefs.layout.rawValue, "preedit_shows_keys": false]
        }
        return options
    }
}

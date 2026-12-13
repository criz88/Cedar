import Foundation

/// User settings. Everything here maps onto an engine session option or host behaviour.
public struct Preferences: Codable, Equatable, Sendable {
    /// The shuangpin key layout (the Shuangpin input sources use it, as macOS's 双拼布局).
    public enum ShuangpinLayout: String, Codable, CaseIterable, Sendable {
        case xiaohe, ziranma, microsoft, smartABC = "smart_abc", shoudao
    }

    public enum WubiVersion: String, Codable, CaseIterable, Sendable {
        case wubi86, wubi98
    }

    /// How picking a candidate changes later ranking (engine `frequency.mode`).
    public enum FrequencyMode: String, Codable, CaseIterable, Sendable {
        case disabled, promote, halve, pin, linear
    }

    public enum Autocorrect: String, Codable, CaseIterable, Sendable {
        case transposition, neighbor, deletion, insertion
    }

    public var shuangpinLayout: ShuangpinLayout = .xiaohe
    /// Show the typed shuangpin keys inline instead of the quanpin they spell.
    public var shuangpinShowsKeys = false
    /// Always type ASCII punctuation, like ABC, while still composing Chinese.
    public var halfWidthPunctuation = false
    /// Fuzzy pinyin as a whole; `fuzzyPinyin` holds which sound pairs it covers.
    public var fuzzyPinyinEnabled = false
    public var fuzzyPinyin = Set(Preferences.allFuzzyRules)
    public var autocorrect: Set<Autocorrect> = [.transposition, .neighbor]
    /// English words among the candidates (`hello`, `GitHub`).
    public var englishCandidates = true
    /// Emoji among the candidates (你好 → 👋).
    public var emojiCandidates = true
    /// After a commit, suggest the next word (macOS Pinyin: 显示联想词语).
    public var nextWordPrediction = false
    /// riqi / shijian / xingqi offer today's date, time and weekday.
    public var dateTimeCandidates = true
    public var frequencyMode: FrequencyMode = .promote
    /// Learn new words and their frequency from what you pick.
    public var learning = true
    /// Learn which words you use together.
    public var personalContext = true
    /// Candidate text size in points.
    public var candidateFontSize: Double = 16
    /// Symbols among the candidates (duihao → ✓, jiantou → →).
    public var symbolCandidates = true
    /// How many picks before a word moves up (engine `frequency.trigger_count`, 1–10).
    public var frequencyTriggerCount = 1
    /// Places a word moves up per pick in `.linear` mode (1–10).
    public var frequencyLinearStep = 1
    /// ←/→ walk the converted sentence word by word to correct it, instead of the pinyin letters.
    public var sentenceCorrection = false
    /// ⇧⌫ forgets the highlighted candidate (macOS Pinyin: Forget Selected Word).
    public var forgetWordShortcut = true
    public var wubiVersion: WubiVersion = .wubi86
    /// z stands for any key in a wubi code.
    public var wubiZWildcard = true
    /// Wubi codes with no match are read as pinyin.
    public var wubiMixedPinyin = false
    /// A full four-key code with a single candidate is entered at once.
    public var wubiAutoCommitUnique = true
    /// Chinese punctuation output → what to type instead (“ → 「). Keys are the engine's defaults.
    public var punctuationOverrides: [String: String] = [:]
    /// Automatically check GitHub Releases for newer versions.
    public var automaticallyCheckForUpdates = true
    /// Include alpha/beta pre-releases when checking for updates; nil follows the installed version.
    public var includePrereleaseUpdates: Bool? = nil

    public func effectiveIncludePrereleases(currentVersion: SemanticVersion) -> Bool {
        includePrereleaseUpdates ?? currentVersion.isPrerelease
    }

    public init() {}

    private enum LegacyKeys: String, CodingKey {
        case layout
    }

    /// Every Chinese punctuation mark the keyboard types, with its key, in keyboard order.
    public static let punctuation: [(key: String, output: String)] = [
        (",", "，"), (".", "。"), (";", "；"), (":", "："), ("?", "？"), ("!", "！"),
        ("\"", "“"), ("\"", "”"), ("'", "‘"), ("'", "’"), ("(", "（"), (")", "）"),
        ("[", "【"), ("]", "】"), ("<", "《"), (">", "》"), ("{", "「"), ("}", "」"),
        ("\\", "、"), ("^", "……"), ("_", "——"), ("$", "￥"), ("`", "·"),
    ]

    /// The quotation-mark presets: curly (the default) and corner brackets.
    public static let cornerQuotes = ["“": "「", "”": "」", "‘": "『", "’": "』"]

    public static let allFuzzyRules = ["z_zh", "c_ch", "s_sh", "n_l", "f_h", "r_l", "an_ang", "en_eng", "in_ing", "ian_iang", "uan_uang"]
    public static let fontSizes: [Double] = [14, 16, 18, 24, 36]

    // Settings saved by an older version lack newer keys; those take their defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Preferences()
        func decode<T: Decodable>(_ key: CodingKeys, _ fallback: T) throws -> T {
            try c.decodeIfPresent(T.self, forKey: key) ?? fallback
        }
        // Before Shuangpin had its own input sources, `layout` held either quanpin or the shuangpin layout.
        shuangpinLayout = try c.decodeIfPresent(ShuangpinLayout.self, forKey: .shuangpinLayout)
            ?? (try? decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(ShuangpinLayout.self, forKey: .layout)) ?? d.shuangpinLayout
        shuangpinShowsKeys = try decode(.shuangpinShowsKeys, d.shuangpinShowsKeys)
        halfWidthPunctuation = try decode(.halfWidthPunctuation, d.halfWidthPunctuation)
        let rules = try c.decodeIfPresent(Set<String>.self, forKey: .fuzzyPinyin)
        // Before the master switch existed, any chosen rule meant fuzzy pinyin was on.
        fuzzyPinyinEnabled = try decode(.fuzzyPinyinEnabled, !(rules ?? []).isEmpty)
        fuzzyPinyin = rules.flatMap { $0.isEmpty ? nil : $0 } ?? d.fuzzyPinyin
        autocorrect = try decode(.autocorrect, d.autocorrect)
        englishCandidates = try decode(.englishCandidates, d.englishCandidates)
        emojiCandidates = try decode(.emojiCandidates, d.emojiCandidates)
        nextWordPrediction = try decode(.nextWordPrediction, d.nextWordPrediction)
        dateTimeCandidates = try decode(.dateTimeCandidates, d.dateTimeCandidates)
        frequencyMode = try decode(.frequencyMode, d.frequencyMode)
        learning = try decode(.learning, d.learning)
        personalContext = try decode(.personalContext, d.personalContext)
        candidateFontSize = try decode(.candidateFontSize, d.candidateFontSize)
        symbolCandidates = try decode(.symbolCandidates, d.symbolCandidates)
        frequencyTriggerCount = try decode(.frequencyTriggerCount, d.frequencyTriggerCount)
        frequencyLinearStep = try decode(.frequencyLinearStep, d.frequencyLinearStep)
        sentenceCorrection = try decode(.sentenceCorrection, d.sentenceCorrection)
        forgetWordShortcut = try decode(.forgetWordShortcut, d.forgetWordShortcut)
        punctuationOverrides = try decode(.punctuationOverrides, d.punctuationOverrides)
        wubiVersion = try decode(.wubiVersion, d.wubiVersion)
        wubiZWildcard = try decode(.wubiZWildcard, d.wubiZWildcard)
        wubiMixedPinyin = try decode(.wubiMixedPinyin, d.wubiMixedPinyin)
        wubiAutoCommitUnique = try decode(.wubiAutoCommitUnique, d.wubiAutoCommitUnique)
        automaticallyCheckForUpdates = try decode(.automaticallyCheckForUpdates, d.automaticallyCheckForUpdates)
        includePrereleaseUpdates = try c.decodeIfPresent(Bool.self, forKey: .includePrereleaseUpdates)
    }
}

public enum EngineOptions {
    /// Session options JSON (minus `version`/`paths`) for the given preferences, starting in `scheme`.
    public static func make(_ prefs: Preferences, scheme: Engine.Scheme = .quanpin) -> [String: Any] {
        [
            "scheme": scheme.name,
            "shuangpin": ["profile": prefs.shuangpinLayout.rawValue, "preedit_shows_keys": prefs.shuangpinShowsKeys],
            "wubi": ["profile": prefs.wubiVersion.rawValue, "mixed_pinyin": prefs.wubiMixedPinyin, "z_wildcard": prefs.wubiZWildcard],
            "enabled_schemes": Engine.Scheme.allCases.map(\.name),
            "autocorrect": Preferences.Autocorrect.allCases.filter(prefs.autocorrect.contains).map(\.rawValue),
            "fuzzy_pinyin": prefs.fuzzyPinyinEnabled ? prefs.fuzzyPinyin.sorted() : [],
            // About one collapsed row of the system candidate window.
            "first_page_rows": 6,
            "next_word_prediction": prefs.nextWordPrediction,
            "frequency": [
                "mode": prefs.frequencyMode.rawValue,
                "trigger_count": min(max(prefs.frequencyTriggerCount, 1), 10),
                "linear_step": min(max(prefs.frequencyLinearStep, 1), 10),
            ],
            "learning": prefs.learning,
            "personal_context": prefs.personalContext,
            "punctuation": [
                "chinese": true,
                "paired": false,
                "lock": prefs.halfWidthPunctuation ? "ascii" : "follow",
            ],
            "english": ["mixed_candidates": prefs.englishCandidates],
            "expressive": ["emoji_candidates": prefs.emojiCandidates, "symbol_candidates": prefs.symbolCandidates],
            // Shift+letter starts a composition with the capital, so GitHub or Hello can be typed
            // and offered as words; every Shift+letter mode (U, T, E, …) stays off: no hidden modes.
            "local_modes": [
                "shift_letter_entry": true,
                "unicode": false, "date_time": false, "quick_phrase": false, "emoji": false,
                "kaomoji": false, "super_jianpin": false, "temporary_english": false,
                "temporary_japanese": false, "expression": false, "chaizi": false, "symbol": false,
                "date_time_inline": prefs.dateTimeCandidates,
                "date_time_menu": false,
            ],
        ]
    }
}

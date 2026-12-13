import Foundation
import Testing
@testable import CedarCore

/// Integration tests against the real engine and the vendored data pack (run scripts/fetch-engine.sh first).
@Suite(.serialized)
struct InputSessionTests {
    let session: InputSession

    init() throws {
        session = try Self.makeSession()
    }

    /// `isolated` gives the session its own user data, for tests that change it (forgetting a word).
    static func makeSession(_ prefs: Preferences = Preferences(), isolated: URL? = nil) throws -> InputSession {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("cedar-tests")
        let paths = Engine.Paths(
            resources: try resources(root: root, tmp: tmp),
            userData: (isolated ?? tmp).appendingPathComponent("user"),
            cache: (isolated ?? tmp).appendingPathComponent("cache")
        )
        var options = EngineOptions.make(prefs)
        options["learning"] = false
        options["personal_context"] = false
        let engine = try Engine(paths: paths, contentID: "tests", options: options)
        let session = InputSession(engine: engine, preferences: prefs)
        session.tables = try SortingTables(directory: root.appendingPathComponent("App/Resources/Tables"))
        session.chaizi = try ChaiziLookup(paths: paths, contentID: "tests")
        session.converter = converter
        return session
    }

    static let converter = ChineseConverter(directory: URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("App/Resources/OpenCC"))

    private static let resourcesLock = NSLock()

    /// The vendored data plus our generated emoji database, as the app bundles them. Copies, not
    /// symlinks: the engine refuses resource paths that resolve elsewhere. APFS clones them.
    static func resources(root: URL, tmp: URL) throws -> URL {
        try resourcesLock.withLock {
            let dir = tmp.appendingPathComponent("resources")
            let fm = FileManager.default
            let others = root.appendingPathComponent("App/Resources/Engine/msime-others.db")
            let copied = dir.appendingPathComponent("msime-others.db")
            let stamp = root.appendingPathComponent("Vendor/.stamp")
            let copiedStamp = dir.appendingPathComponent(".stamp")
            if fm.contentsEqual(atPath: others.path, andPath: copied.path),
               fm.contentsEqual(atPath: stamp.path, andPath: copiedStamp.path) { return dir }
            try? fm.removeItem(at: dir)
            try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
            try fm.copyItem(at: root.appendingPathComponent("Vendor/data"), to: dir)
            try fm.copyItem(at: others, to: copied)
            try? fm.copyItem(at: stamp, to: copiedStamp)
            return dir
        }
    }

    @discardableResult
    func type(_ text: String) -> String {
        text.map { session.handle(.char($0)).commit }.joined()
    }

    var words: [String] { session.candidates?.words ?? [] }

    @Test func compositionShowsSyllablesSeparatedBySpaces() {
        type("nihao")
        #expect(session.composition == Composition(text: "ni hao", caret: 6))
        #expect(words.first == "你好")
    }

    @Test func spaceCommitsHighlightedAndEnterCommitsLetters() {
        type("nihao")
        #expect(session.handle(.space) == Update(handled: true, commit: "你好"))
        #expect(!session.isComposing)
        type("nihao")
        #expect(session.handle(.enter(shift: false)).commit == "nihao")
    }

    @Test func spaceCommitsTheHighlightTheWindowReports() {
        type("shi")
        let third = words[2]
        session.highlightedIndex = 2
        #expect(session.handle(.space).commit == third)
    }

    @Test func navigationKeysBecomeWindowCommands() {
        type("shi")
        #expect(session.handle(.down).command == .lineDown)
        #expect(session.handle(.up).command == .lineUp)
        #expect(session.handle(.char("=")).command == .lineDown)
        #expect(session.handle(.char("]")).command == .lineDown)
        #expect(session.handle(.char("[")).command == .lineUp)
        #expect(session.handle(.pageDown).command == .pageDown)
        #expect(session.handle(.pageUp).command == .pageUp)
        #expect(session.isComposing, "navigation never types brackets or commits")
    }

    @Test func minusPagesBackOnlyAfterNavigating() {
        type("shi")
        let first = words[0]
        #expect(session.handle(.char("-")).commit.hasPrefix(first), "untouched list: - commits and types")
        type("shi")
        _ = session.handle(.char("="))
        #expect(session.handle(.char("-")).command == .lineUp)
    }

    @Test func digitsAskTheWindowToPickOnItsLine() {
        type("shi")
        #expect(session.handle(.char("3")) == Update(handled: true, command: .number(3)))
        #expect(session.handle(.char("0")) == Update(handled: true), "0 is not a selection key")
    }

    @Test func pickAfterDigitUsesTheCurrentRevision() {
        type("shi")
        let list = session.candidates
        let third = words[2]
        #expect(session.handle(.char("3")).command == .number(3))
        #expect(session.candidates == list, "a digit does not change the list the window shows")
        #expect(session.select(index: 2).commit == third)
    }

    @Test func selectByIndexCommits() {
        type("ni")
        let second = words[1]
        #expect(session.select(index: 1).commit == second)
        #expect(!session.isComposing)
    }

    @Test func leftMovesCaretOnFirstCandidateOtherwiseHighlight() {
        type("nihao")
        #expect(session.handle(.left).command == nil)
        #expect(session.composition?.caret == 5, "caret moved inside the pinyin: ni ha|o")
        #expect(session.handle(.right).command == nil, "caret not at end: Right moves the caret")
        #expect(session.composition?.caret == 6)
        session.highlightedIndex = 1
        #expect(session.handle(.left).command == .left)
        #expect(session.handle(.right).command == .right)
    }

    @Test func tabSwitchesSortingOnlyWhenExpanded() {
        type("shi")
        #expect(session.handle(.tab(shift: false)) == Update(handled: true))
        session.isWindowExpanded = true
        #expect(session.handle(.tab(shift: true)).command == .nextSortingMode(reverse: true))
    }

    @Test func newInputResetsHighlight() {
        type("shi")
        session.highlightedIndex = 4
        type("j")
        #expect(session.highlightedIndex == 0)
    }

    @Test func singleLetterListsEverything() {
        type("a")
        #expect(words.count > 100)
    }

    @Test func punctuationCommitsHighlightedThenChinesePunctuation() {
        type("ni")
        let second = words[1]
        session.highlightedIndex = 1
        #expect(session.handle(.char(",")).commit == second + "，")
    }

    @Test func idlePunctuationIsFullWidth() {
        #expect(session.handle(.char(".")).commit == "。")
        #expect(session.handle(.char("\"")).commit == "“")
    }

    @Test func punctuationAfterDigitsStaysHalfWidth() {
        #expect(session.handle(.char("3")) == .passThrough)
        #expect(session.handle(.char(".")) == .passThrough)
        #expect(session.handle(.char("1")) == .passThrough)
        #expect(session.handle(.char("4")) == .passThrough)
        #expect(session.handle(.char(",")) == .passThrough)
        session.noteCaretMoved()
        #expect(session.handle(.char(",")).commit == "，")
    }

    @Test func digitsAndSpacePassThroughWhenIdle() {
        #expect(session.handle(.char("7")) == .passThrough)
        #expect(session.handle(.space) == .passThrough)
        #expect(!session.isComposing)
    }

    @Test func escapeCancelsAndBackspaceEdits() {
        type("nihao")
        _ = session.handle(.backspace)
        #expect(session.composition?.text == "ni ha")
        #expect(session.handle(.escape) == Update(handled: true))
        #expect(!session.isComposing)
    }

    @Test func partialSelectionStaysInlineUntilTheRestIsPicked() {
        type("nihaoshijie")
        let index = words.firstIndex(of: "你好")!
        #expect(session.select(index: index) == Update(handled: true))
        #expect(session.composition == Composition(text: "你好shi jie", caret: 9))
        #expect(session.handle(.space).commit == "你好世界")
    }

    @Test func escapeAfterPartialSelectionDropsEverything() {
        type("nihaoshijie")
        _ = session.select(index: words.firstIndex(of: "你好")!)
        #expect(session.handle(.escape) == Update(handled: true))
        #expect(session.composition == nil)
        #expect(session.handle(.char("a")).commit == "", "nothing left over")
    }

    @Test func returnAfterPartialSelectionCommitsWordsAndLetters() {
        type("nihaoshijie")
        _ = session.select(index: words.firstIndex(of: "你好")!)
        #expect(session.handle(.enter(shift: false)).commit == "你好shijie")
    }

    @Test func halfWidthPreferenceKeepsAsciiPunctuation() throws {
        var prefs = Preferences()
        prefs.halfWidthPunctuation = true
        let session = try Self.makeSession(prefs)
        #expect(session.handle(.char(",")) == .passThrough)
        _ = "ni".map { session.handle(.char($0)) }
        #expect(session.handle(.char(".")).commit == "你.")
    }

    @Test func shuangpinXiaohe() throws {
        var prefs = Preferences()
        prefs.shuangpinLayout = .xiaohe
        let session = try Self.makeSession(prefs)
        try session.switchScheme(.shuangpin)
        _ = "nihc".map { session.handle(.char($0)) }
        #expect(session.candidates?.words.first == "你好")
        #expect(session.composition == Composition(text: "ni hao", caret: 6))
    }

    @Test func radicalModeGroupsSingleCharacters() throws {
        type("ni")
        session.sortingMode = .radical
        let list = try #require(session.candidates)
        #expect(list.mode == .radical)
        #expect(list.groups.count > 3)
        #expect(list.groups.allSatisfy { $0.title != nil && $0.items.allSatisfy { $0.text.count == 1 } })
        let ni = try #require(list.groups.first { $0.items.contains { $0.text == "你" } })
        #expect(ni.title == "人")
    }

    @Test func strokeModeOrdersByStrokeCount() throws {
        type("ni")
        session.sortingMode = .stroke
        let titles = try #require(session.candidates).groups.compactMap(\.title)
        #expect(titles == titles.sorted { Int($0.dropLast())! < Int($1.dropLast())! })
    }

    @Test func pickingInAnotherModeCommitsThatCharacter() throws {
        type("ni")
        session.sortingMode = .stroke
        let items = try #require(session.candidates).items
        session.highlightedIndex = 3
        #expect(session.handle(.space).commit == items[3].text)
        #expect(!session.isComposing)
    }

    @Test func emojiModeMatchesChineseKeywords() throws {
        type("nihao")
        session.sortingMode = .emoji
        let items = try #require(session.candidates).items
        #expect(items.first?.text == "👋")
        #expect(session.select(index: 0).commit == "👋")
        #expect(!session.isComposing)
    }

    @Test func chaiziModeSpellsComponents() throws {
        type("jiji")
        session.sortingMode = .chaizi
        #expect(try #require(session.candidates).words.prefix(2) == ["喆", "兓"])
    }

    @Test func typingReturnsToFrequency() {
        type("ni")
        session.sortingMode = .radical
        type("h")
        #expect(session.sortingMode == .frequency)
    }

    @Test func emojiFollowsTheMatchingWord() {
        type("nihao")
        #expect(Array(words.prefix(2)) == ["你好", "👋"])
    }

    @Test func englishWordsAreCandidates() {
        type("github")
        #expect(words.first == "GitHub")
        _ = session.handle(.escape)
        type("hello")
        #expect(words.first == "hello")
    }

    @Test func capitalisedEnglishWordsStayInTheComposition() {
        type("GitHub")
        #expect(session.composition?.text == "GitHub")
        #expect(words.first == "GitHub")
        _ = session.handle(.escape)
        type("Hello")
        #expect(words.first == "Hello")
        #expect(session.handle(.space).commit == "Hello")
        type("iPhone")
        #expect(words.first == "iPhone")
    }

    @Test func shiftLetterOpensNoHiddenMode() {
        // U, E, T… would open Unicode, emoji, date modes in msime; here they are just capitals.
        for letter in ["U", "E", "T", "V"] {
            type(letter)
            #expect(session.composition?.text == letter)
            #expect(session.handle(.enter(shift: false)).commit == letter)
        }
    }

    @Test func englishAndEmojiCanBeTurnedOff() throws {
        var prefs = Preferences()
        prefs.englishCandidates = false
        prefs.emojiCandidates = false
        let session = try Self.makeSession(prefs)
        _ = "nihao".map { session.handle(.char($0)) }
        #expect(!(session.candidates?.words.contains("👋") ?? false))
        _ = session.handle(.escape)
        _ = "github".map { session.handle(.char($0)) }
        #expect(!(session.candidates?.words.contains("GitHub") ?? false))
    }

    @Test func predictionOffersNextWordsPickedByNumber() throws {
        var prefs = Preferences()
        prefs.nextWordPrediction = true
        let session = try Self.makeSession(prefs)
        _ = "nihao".map { session.handle(.char($0)) }
        #expect(session.handle(.space).commit == "你好")
        #expect(session.isPredicting)
        let first = try #require(session.candidates?.words.first)
        #expect(session.handle(.char("1")) == Update(handled: true, command: .number(1)))
        #expect(session.select(index: 0).commit == first)
    }

    @Test func predictionGivesWayToTyping() throws {
        var prefs = Preferences()
        prefs.nextWordPrediction = true
        let session = try Self.makeSession(prefs)
        _ = "nihao".map { session.handle(.char($0)) }
        _ = session.handle(.space)
        #expect(session.handle(.space) == .passThrough, "space is not a pick")
        #expect(!session.isPredicting)
        _ = "nihao".map { session.handle(.char($0)) }
        _ = session.handle(.space)
        _ = session.handle(.char("w"))
        #expect(session.isComposing && !session.isPredicting)
    }

    @Test func savedPreferencesWithoutNewKeysStillDecode() throws {
        let old = #"{"layout":"xiaohe","halfWidthPunctuation":true,"fuzzyPinyin":["z_zh"]}"#
        let prefs = try JSONDecoder().decode(Preferences.self, from: Data(old.utf8))
        #expect(prefs.shuangpinLayout == .xiaohe && prefs.halfWidthPunctuation && prefs.englishCandidates)
        #expect(prefs.fuzzyPinyinEnabled && prefs.fuzzyPinyin == ["z_zh"], "a chosen rule meant fuzzy pinyin was on")
        let none = try JSONDecoder().decode(Preferences.self, from: Data(#"{"fuzzyPinyin":[]}"#.utf8))
        #expect(!none.fuzzyPinyinEnabled && none.fuzzyPinyin.count == Preferences.allFuzzyRules.count, "turning it on covers every pair")
    }

    @Test func fuzzyPinyinMasterSwitchGatesTheRules() throws {
        var prefs = Preferences()
        #expect(EngineOptions.make(prefs)["fuzzy_pinyin"] as? [String] == [])
        prefs.fuzzyPinyinEnabled = true
        #expect((EngineOptions.make(prefs)["fuzzy_pinyin"] as? [String])?.count == Preferences.allFuzzyRules.count)
        let fuzzy = try Self.makeSession(prefs)
        _ = "sanghai".map { fuzzy.handle(.char($0)) }
        #expect(fuzzy.candidates?.words.prefix(5).contains("上海") == true, "s typed for sh still finds 上海")
        type("sanghai")
        #expect(session.candidates?.words.prefix(5).contains("上海") == false, "off by default")
    }

    @Test func personalDictionaryListsAndForgetsLearnedWords() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("cedar-dict-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let paths = Engine.Paths(resources: try Self.resources(root: root, tmp: FileManager.default.temporaryDirectory.appendingPathComponent("cedar-tests")),
                                 userData: tmp.appendingPathComponent("user"), cache: tmp.appendingPathComponent("cache"))
        do {
            let engine = try Engine(paths: paths, contentID: "dict", options: EngineOptions.make(Preferences()))
            let session = InputSession(engine: engine, preferences: Preferences())
            _ = "woaishurufa".map { session.handle(.char($0)) }
            let sentence = try #require(session.candidates?.items.first)
            _ = session.select(index: 0)
            #expect(!sentence.text.isEmpty)
        }
        Engine.flushLearning()
        let learned = try Engine.userWords(paths: paths, contentID: "dict")
        #expect(!learned.isEmpty, "the picked sentence became a personal word")
        try Engine.remove(learned[0], paths: paths, contentID: "dict")
        #expect(try Engine.userWords(paths: paths, contentID: "dict").count == learned.count - 1)
        try Engine.resetLearning(paths: paths, contentID: "dict")
        #expect(try Engine.userWords(paths: paths, contentID: "dict").isEmpty)
    }

    @Test func symbolsAreCandidates() {
        type("duihao")
        #expect(words.prefix(4).contains("✓"))
    }

    @Test func quickPhrasesComeFirstForTheirKey() {
        session.quickPhrases = ["dz": ["北京市海淀区"]]
        type("dz")
        #expect(words.first == "北京市海淀区")
        #expect(session.handle(.space).commit == "北京市海淀区")
        type("dza")
        #expect(words.first != "北京市海淀区")
    }

    @Test func cornerQuotesReplaceCurlyOnes() throws {
        var prefs = Preferences()
        prefs.punctuationOverrides = Preferences.cornerQuotes
        let session = try Self.makeSession(prefs)
        #expect(session.handle(.char("\"")).commit == "「")
        #expect(session.handle(.char("\"")).commit == "」")
        _ = "nihao".map { session.handle(.char($0)) }
        #expect(session.handle(.char("\"")).commit == "你好「", "the composition before the mark is untouched")
        #expect(session.handle(.char(",")).commit == "，", "marks without a replacement stay")
    }

    @Test func sentenceCorrectionWalksTheConvertedSentence() throws {
        var prefs = Preferences()
        prefs.sentenceCorrection = true
        let session = try Self.makeSession(prefs)
        _ = "woaibeijing".map { session.handle(.char($0)) }
        _ = session.handle(.left)
        let composition = try #require(session.composition)
        #expect(composition.text == "我爱北京")
        #expect(composition.focus == 3..<4, "the last character is up for replacement")
        #expect(session.candidates?.words.first == "京")
        _ = session.handle(.right)
        #expect(session.handle(.enter(shift: false)).commit == "我爱北京", "Return enters the sentence, not the letters")
    }

    @Test func escapeFirstLeavesCorrection() throws {
        var prefs = Preferences()
        prefs.sentenceCorrection = true
        let session = try Self.makeSession(prefs)
        _ = "woaibeijing".map { session.handle(.char($0)) }
        _ = session.handle(.left)
        _ = session.handle(.escape)
        #expect(session.composition?.text == "wo ai bei jing")
        _ = session.handle(.escape)
        #expect(!session.isComposing)
    }

    @Test func leftMovesThePinyinCaretWithoutCorrection() {
        type("nihao")
        _ = session.handle(.left)
        #expect(session.composition?.focus == nil)
        #expect(session.composition?.caret == 5)
    }

    @Test func shiftBackspaceForgetsTheHighlightedWord() throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("cedar-forget-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scratch) }
        let session = try Self.makeSession(isolated: scratch)
        _ = "nihao".map { session.handle(.char($0)) }
        #expect(session.candidates?.words.first == "你好")
        #expect(session.handle(.shiftBackspace) == Update(handled: true))
        #expect(session.candidates?.words.contains("你好") == false)
        #expect(session.composition?.text == "ni hao", "the input stays")
    }

    @Test func frequencyOptionsReachTheEngine() {
        var prefs = Preferences()
        prefs.frequencyMode = .linear
        prefs.frequencyTriggerCount = 3
        prefs.frequencyLinearStep = 20
        let frequency = EngineOptions.make(prefs)["frequency"] as? [String: Any]
        #expect(frequency?["mode"] as? String == "linear")
        #expect(frequency?["trigger_count"] as? Int == 3)
        #expect(frequency?["linear_step"] as? Int == 10, "clamped to the engine's range")
    }

    @Test func traditionalModeShowsAndCommitsTraditional() {
        session.traditional = .taiwan
        type("toufa")
        #expect(words.first == "頭髮", "phrase-level: 发 in 头发 is 髮, not 發")
        #expect(session.handle(.space).commit == "頭髮")
        type("fazhan")
        #expect(words.first == "發展")
        _ = session.handle(.escape)
        session.traditional = nil
        type("toufa")
        #expect(words.first == "头发")
    }

    @Test func traditionalVariantsDiffer() {
        let c = Self.converter
        #expect(c.traditional("软件", .standard) == "軟件")
        #expect(c.traditional("软件", .taiwanPhrases) == "軟體")
        #expect(c.traditional("线", .taiwan) == "線")
        #expect(c.traditional("着", .hongKong) == "着")
        #expect(c.traditional("着", .taiwan) == "著")
        #expect(c.traditional("👋 ✓ hello", .taiwan) == "👋 ✓ hello")
        #expect(c.simplified("頭髮") == "头发")
    }

    @Test func traditionalPicksMidInputConvertOnce() {
        session.traditional = .taiwan
        type("nihaoshijie")
        _ = session.select(index: session.candidates!.words.firstIndex(of: "你好")!)
        #expect(session.composition?.text.hasPrefix("你好") == true)
        #expect(session.handle(.space).commit == "你好世界")
        type("woaibeijing")
        _ = session.select(index: session.candidates!.words.firstIndex(of: "我愛")!)
        #expect(session.composition?.text.hasPrefix("我愛") == true)
    }

    @Test func wubiTypesFromCodes() throws {
        try session.switchScheme(.wubi)
        type("wqvb")
        #expect(words.first == "你好")
        #expect(session.handle(.space).commit == "你好")
    }

    @Test func wubiFifthKeyEntersTheCandidateAndStartsTheNextCode() throws {
        try session.switchScheme(.wubi)
        type("wqvb")
        #expect(session.handle(.char("g")).commit == "你好")
        #expect(session.composition?.text == "g")
    }

    @Test func wubiUniqueFullCodeIsEnteredAtOnce() throws {
        try session.switchScheme(.wubi)
        // Find a four-key code with a single candidate, then expect it to commit on its own.
        var prefs = Preferences()
        prefs.wubiAutoCommitUnique = false
        let probe = try Self.makeSession(prefs)
        try probe.switchScheme(.wubi)
        let code = try #require(["wqiy", "tfnh", "ktmy", "hhhg", "ggll", "ddhd"].first { code in
            _ = code.map { probe.handle(.char($0)) }
            defer { _ = probe.handle(.escape) }
            return probe.candidates?.items.count == 1
        })
        let commits = code.map { session.handle(.char($0)).commit }.joined()
        #expect(!commits.isEmpty && !session.isComposing)
    }

    @Test func wubiPicksAreNotHeldInline() throws {
        try session.switchScheme(.wubi)
        type("ggtt")
        #expect(session.select(index: 0).commit == "五笔")
    }

    @Test func jyutpingWritesCantonese() throws {
        try session.switchScheme(.cantonese)
        type("neihou")
        #expect(words.first == "你好")
        type("gwongdung")
        _ = session.handle(.escape)
        type("gwongdung")
        #expect(words.first == "廣東")
    }

    @Test func zhuyinConvertsAsYouTypeAndReturnEntersIt() throws {
        try session.switchScheme(.zhuyin)
        type("z06wu35j/ jp6")
        #expect(session.composition?.text == "繁體中文")
        #expect(session.candidates == nil, "no candidate window until asked for")
        #expect(session.handle(.enter(shift: false)).commit == "繁體中文")
    }

    @Test func zhuyinSpaceIsTheFirstToneThenOpensCandidates() throws {
        try session.switchScheme(.zhuyin)
        type("j/")
        #expect(session.composition?.text == "ㄨㄥ")
        _ = session.handle(.space)
        #expect(session.composition?.text == "翁", "Space completes the syllable with the first tone")
        _ = session.handle(.space)
        #expect((session.candidates?.items.count ?? 0) > 1, "Space again opens the candidates")
        #expect(session.handle(.space).command == .lineDown, "and then moves down a row")
        #expect(session.handle(.char("2")) == Update(handled: true, command: .number(2)), "digits pick while the list is open")
        _ = session.handle(.escape)
        #expect(session.candidates == nil && session.isComposing, "Esc closes the list, keeps the text")
    }

    @Test func zhuyinShiftBackspaceRemovesTheLastKey() throws {
        try session.switchScheme(.zhuyin)
        type("56j4vm,6")
        #expect(session.composition?.text == "植物學")
        _ = session.handle(.shiftBackspace)
        #expect(session.composition?.text.hasSuffix("ㄒㄩㄝ") == true)
    }

    @Test func zhuyinKeysStartFromIdleAndShiftedKeysArePunctuation() throws {
        try session.switchScheme(.zhuyin)
        #expect(session.handle(.char("5")).handled, "5 is ㄓ, not a digit")
        _ = session.handle(.escape)
        type("su3")
        #expect(session.handle(.char("<")).commit == "你，")
        #expect(session.handle(.left) == .passThrough, "idle arrows belong to the app")
    }

    @Test func modesMapToSchemesAndScripts() {
        #expect(InputMode(id: "app.cedar.inputmethod.Cedar.Hans") == .pinyinSimplified)
        #expect(InputMode(id: "app.cedar.inputmethod.Cedar.Shuangpin.Hant") == .shuangpinTraditional)
        #expect(InputMode(id: "app.cedar.inputmethod.Cedar.dev.Hans", bundleID: "app.cedar.inputmethod.Cedar.dev") == .pinyinSimplified)
        #expect(InputMode(id: "app.cedar.inputmethod.Cedar.dev.Hans") == nil)
        #expect(InputMode(id: "com.apple.keylayout.ABC") == nil)
        #expect(InputMode.wubi.scheme == .wubi && !InputMode.wubi.needsConversion)
        #expect(InputMode.jyutping.writesTraditional && !InputMode.jyutping.needsConversion)
        #expect(InputMode.traditionalVariant(region: "HK") == .hongKong)
        #expect(InputMode.traditionalVariant(region: "TW") == .taiwan)
        #expect(InputMode.traditionalVariant(region: "US") == .taiwan)
    }

    @Test func legacyLayoutBecomesTheShuangpinLayout() throws {
        let prefs = try JSONDecoder().decode(Preferences.self, from: Data(#"{"layout":"ziranma"}"#.utf8))
        #expect(prefs.shuangpinLayout == .ziranma)
        let quanpin = try JSONDecoder().decode(Preferences.self, from: Data(#"{"layout":"quanpin"}"#.utf8))
        #expect(quanpin.shuangpinLayout == .xiaohe)
    }

    @Test func coldPrepareSeedsFastAndReplaysExistingUserWords() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("cedar-prepare-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let paths = Engine.Paths(
            resources: try Self.resources(root: root, tmp: FileManager.default.temporaryDirectory.appendingPathComponent("cedar-tests")),
            userData: tmp.appendingPathComponent("user"),
            cache: tmp.appendingPathComponent("cache")
        )
        try Engine.prepare(paths: paths, contentID: "old-gen")
        try Engine.edit(previous: nil, replacement: Engine.UserWord(kind: "pinyin", key: "ce'shi'ci", value: "测世辞", weight: 5_000_000), paths: paths, contentID: "old-gen")
        try Engine.edit(previous: nil, replacement: Engine.UserWord(kind: "wubi", key: "abcd", value: "五笔测试", weight: 5_000_000), paths: paths, contentID: "old-gen")

        let clock = ContinuousClock()
        let elapsed = try clock.measure {
            try Engine.prepare(paths: paths, contentID: "new-gen")
        }
        #expect(elapsed < .milliseconds(500), "pre-merged + APFS clonefile cold prepare should take ~5–20 ms, took \(elapsed)")

        let engine = try Engine(paths: paths, contentID: "new-gen", options: EngineOptions.make(Preferences()))
        let upgraded = InputSession(engine: engine, preferences: Preferences())
        _ = "ceshici".map { upgraded.handle(.char($0)) }
        #expect(upgraded.candidates?.words.first == "测世辞", "pinyin personal words replay into the new generation")
        _ = upgraded.handle(.escape)
        try upgraded.switchScheme(.wubi)
        _ = "abcd".map { upgraded.handle(.char($0)) }
        #expect(upgraded.candidates?.words.first == "五笔测试", "wubi personal words replay into the new generation")
        _ = upgraded.handle(.escape)
        _ = "wqvb".map { upgraded.handle(.char($0)) }
        #expect(upgraded.candidates?.words.first == "你好", "shipped wubi table works from pre-merged msime-pinyin.db")
    }

    @Test func caretMapsThroughSeparators() {
        #expect(InputSession.caretInPreedit(editing: "nihao", preedit: "ni'hao", caretByte: 2) == 2)
        #expect(InputSession.caretInPreedit(editing: "nihao", preedit: "ni'hao", caretByte: 3) == 4)
        #expect(InputSession.caretInPreedit(editing: "nihao", preedit: "ni'hao", caretByte: 5) == 6)
    }
}

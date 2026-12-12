import Foundation
import Testing
@testable import YuanpinCore

/// Integration tests against the real engine and the vendored data pack (run scripts/fetch-engine.sh first).
@Suite(.serialized)
struct InputSessionTests {
    let session: InputSession

    init() throws {
        session = try Self.makeSession()
    }

    static func makeSession(_ prefs: Preferences = Preferences()) throws -> InputSession {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("yuanpin-tests")
        let paths = Engine.Paths(
            resources: try resources(root: root, tmp: tmp),
            userData: tmp.appendingPathComponent("user"),
            cache: tmp.appendingPathComponent("cache")
        )
        var options = EngineOptions.make(prefs)
        options["learning"] = false
        options["personal_context"] = false
        let engine = try Engine(paths: paths, contentID: "tests", options: options)
        let session = InputSession(engine: engine, preferences: prefs)
        session.tables = try SortingTables(directory: root.appendingPathComponent("App/Resources/Tables"))
        session.chaizi = try ChaiziLookup(paths: paths, contentID: "tests")
        return session
    }

    /// The vendored data plus our generated emoji database, as the app bundles them. Copies, not
    /// symlinks: the engine refuses resource paths that resolve elsewhere. APFS clones them.
    static func resources(root: URL, tmp: URL) throws -> URL {
        let dir = tmp.appendingPathComponent("resources")
        let fm = FileManager.default
        let others = root.appendingPathComponent("App/Resources/Engine/msime-others.db")
        let copied = dir.appendingPathComponent("msime-others.db")
        if let a = try? fm.contentsEqual(atPath: others.path, andPath: copied.path), a { return dir }
        try? fm.removeItem(at: dir)
        try fm.copyItem(at: root.appendingPathComponent("Vendor/data"), to: dir)
        try fm.copyItem(at: others, to: copied)
        return dir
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
        prefs.layout = .xiaohe
        let session = try Self.makeSession(prefs)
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
        #expect(prefs.layout == .xiaohe && prefs.halfWidthPunctuation && prefs.englishCandidates)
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
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("yuanpin-dict-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let paths = Engine.Paths(resources: try Self.resources(root: root, tmp: FileManager.default.temporaryDirectory.appendingPathComponent("yuanpin-tests")),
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

    @Test func caretMapsThroughSeparators() {
        #expect(InputSession.caretInPreedit(editing: "nihao", preedit: "ni'hao", caretByte: 2) == 2)
        #expect(InputSession.caretInPreedit(editing: "nihao", preedit: "ni'hao", caretByte: 3) == 4)
        #expect(InputSession.caretInPreedit(editing: "nihao", preedit: "ni'hao", caretByte: 5) == 6)
    }
}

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
            resources: root.appendingPathComponent("Vendor/data"),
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

    @Test func uppercaseAndDigitsPassThroughWhenIdle() {
        #expect(session.handle(.char("A")) == .passThrough)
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

    @Test func caretMapsThroughSeparators() {
        #expect(InputSession.caretInPreedit(editing: "nihao", preedit: "ni'hao", caretByte: 2) == 2)
        #expect(InputSession.caretInPreedit(editing: "nihao", preedit: "ni'hao", caretByte: 3) == 4)
        #expect(InputSession.caretInPreedit(editing: "nihao", preedit: "ni'hao", caretByte: 5) == 6)
    }
}

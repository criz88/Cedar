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
        return InputSession(engine: engine, preferences: prefs)
    }

    @discardableResult
    func type(_ text: String) -> String {
        text.map { session.handle(.char($0)).commit }.joined()
    }

    @Test func compositionShowsSyllablesSeparatedBySpaces() {
        type("nihao")
        #expect(session.composition == Composition(text: "ni hao", caret: 6))
        #expect(session.window?.highlightedWord == "你好")
        #expect(session.window?.rows.first?.count == 9)
    }

    @Test func spaceCommitsHighlightedAndEnterCommitsLetters() {
        type("nihao")
        #expect(session.handle(.space) == Update(handled: true, commit: "你好"))
        #expect(!session.isComposing)
        type("nihao")
        #expect(session.handle(.enter(shift: false)).commit == "nihao")
    }

    @Test func arrowsMoveHighlightAcrossRows() {
        type("shi")
        let first = session.window!
        #expect(first.highlightedColumn == 0)
        _ = session.handle(.right)
        #expect(session.window?.highlightedColumn == 1)
        _ = session.handle(.left)
        _ = session.handle(.left)
        #expect(session.window?.highlightedColumn == 0, "left at the first candidate stays put")
        for _ in 0..<9 { _ = session.handle(.right) }
        #expect(session.window?.firstRow == 1)
        #expect(session.window?.highlightedColumn == 0)
        #expect(session.window?.canPageUp == true)
    }

    @Test func spaceCommitsTheMovedHighlight() {
        type("shi")
        let second = session.window!.rows[0][1]
        _ = session.handle(.right)
        #expect(session.handle(.space).commit == second)
    }

    @Test func digitsSelectWithinTheCurrentRow() {
        type("shi")
        _ = session.handle(.char("="))
        let row = session.window!.rows[0]
        #expect(session.window?.firstRow == 1)
        #expect(session.handle(.char("3")).commit == row[2])
    }

    @Test func minusAndEqualsPage() {
        type("shi")
        _ = session.handle(.char("="))
        _ = session.handle(.char("="))
        #expect(session.window?.firstRow == 2)
        _ = session.handle(.char("-"))
        #expect(session.window?.firstRow == 1)
        _ = session.handle(.char("]"))
        #expect(session.window?.firstRow == 2)
        _ = session.handle(.char("["))
        #expect(session.window?.firstRow == 1)
        #expect(session.isComposing, "paging keys never type brackets")
    }

    @Test func downExpandsAndUpCollapses() {
        type("shi")
        _ = session.handle(.down)
        let window = session.window!
        #expect(window.isExpanded)
        #expect(window.rows.count == InputSession.expandedRowCount)
        _ = session.handle(.down)
        #expect(session.window?.highlightedRow == 1)
        _ = session.handle(.up)
        _ = session.handle(.up)
        #expect(session.window?.isExpanded == false)
    }

    @Test func singleLetterGrowsWhenPaging() {
        type("a")
        let before = session.window!
        #expect(before.canPageDown)
        for _ in 0..<5 { _ = session.handle(.char("=")) }
        #expect(session.window!.firstRow == 5)
    }

    @Test func punctuationCommitsHighlightedThenChinesePunctuation() {
        type("ni")
        _ = session.handle(.right)
        let second = session.window!.highlightedWord!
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
        #expect(session.handle(.escape) == Update(handled: true, commit: ""))
        #expect(!session.isComposing)
    }

    @Test func partialSelectionKeepsComposingTheRest() {
        type("nihaoshijie")
        let index = session.window!.rows[0].firstIndex(of: "你好")!
        #expect(session.handle(.char(Character(String(index + 1)))).commit == "你好")
        #expect(session.composition?.text == "shi jie")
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
        #expect(session.window?.highlightedWord == "你好")
        #expect(session.composition == Composition(text: "ni hao", caret: 6))
    }

    @Test func caretMapsThroughSeparators() {
        #expect(InputSession.caretInPreedit(editing: "nihao", preedit: "ni'hao", caretByte: 2) == 2)
        #expect(InputSession.caretInPreedit(editing: "nihao", preedit: "ni'hao", caretByte: 3) == 4)
        #expect(InputSession.caretInPreedit(editing: "nihao", preedit: "ni'hao", caretByte: 5) == 6)
    }
}

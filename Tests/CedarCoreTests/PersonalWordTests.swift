import Foundation
import Testing
@testable import CedarCore

struct PersonalWordTests {
    typealias Entry = Engine.UserWord

    static let pinyin = Entry(kind: "pinyin", key: "pin'ying", value: "品应", weight: 10000)
    static let wubi = Entry(kind: "wubi", key: "kkyi", value: "品应", weight: 7)
    static let wubi98 = Entry(kind: "wubi98", key: "kkoi", value: "品应", weight: 9)

    @Test func aLearnedWordIsOneRowAndGoesWithItsCodes() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("cedar-words-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let paths = Engine.Paths(resources: try InputSessionTests.resources(root: root, tmp: FileManager.default.temporaryDirectory.appendingPathComponent("cedar-tests")),
                                 userData: tmp.appendingPathComponent("user"), cache: tmp.appendingPathComponent("cache"))
        do {
            let engine = try Engine(paths: paths, contentID: "words", options: EngineOptions.make(Preferences()))
            let session = InputSession(engine: engine, preferences: Preferences())
            _ = "woaishurufa".map { session.handle(.char($0)) }
            _ = session.select(index: 0)
        }
        Engine.flushLearning()
        let dictionary = try Engine.userWords(paths: paths, contentID: "words")
        #expect(Set(dictionary.map(\.kind)) == ["pinyin", "wubi", "wubi98"], "the engine files a learned word under its 五笔 codes too")

        let rows = PersonalWord.words(in: dictionary)
        #expect(rows.map(\.key) == ["wo ai shu ru fa"])
        try Engine.edit(PersonalWord.removing(rows, from: dictionary), paths: paths, contentID: "words")
        #expect(try Engine.userWords(paths: paths, contentID: "words").isEmpty)
    }

    @Test func codesStayWhileAnotherReadingRemains() {
        let other = Entry(kind: "pinyin", key: "pin'yin", value: "品应", weight: 10000)
        let dictionary = [Self.pinyin, other, Self.wubi, Self.wubi98]
        let rows = PersonalWord.words(in: dictionary)
        #expect(rows.map(\.key) == ["pin ying", "pin yin"])
        #expect(PersonalWord.removing([rows[0]], from: dictionary) == [Engine.Edit(previous: Self.pinyin, replacement: nil)])
        #expect(PersonalWord.removing(rows, from: dictionary).compactMap(\.previous) == dictionary)
    }

    @Test func codesLeftWithoutPinyinAreOneRow() {
        let english = Entry(kind: "english", key: "github", value: "GitHub")
        let rows = PersonalWord.words(in: [english, Self.wubi, Self.wubi98])
        #expect(rows.map(\.value) == ["GitHub", "品应"])
        #expect(rows[1].key == "kkyi, kkoi")
        #expect(rows[1].entry == nil, "only removable")
    }

    @Test func changingTheTextDropsTheOldCodes() throws {
        let dictionary = [Self.pinyin, Self.wubi, Self.wubi98]
        let row = try #require(PersonalWord.words(in: dictionary).first)
        let retyped = Entry(kind: "pinyin", key: "pin'ying", value: "品莹", weight: 10000)
        #expect(row.replacing(with: retyped, in: dictionary) == [
            Engine.Edit(previous: Self.pinyin, replacement: retyped),
            Engine.Edit(previous: Self.wubi, replacement: nil),
            Engine.Edit(previous: Self.wubi98, replacement: nil),
        ])
        let respelled = Entry(kind: "pinyin", key: "pin'yin", value: "品应", weight: 10000)
        #expect(row.replacing(with: respelled, in: dictionary) == [Engine.Edit(previous: Self.pinyin, replacement: respelled)])
    }

    @Test func quickPhrasesNeverTakeCodesAlong() {
        let phrase = Entry(kind: "quick_phrase", key: "py", value: "品应")
        let dictionary = [phrase, Self.wubi]
        let rows = PersonalWord.quickPhrases(in: dictionary)
        #expect(rows.map(\.key) == ["py"])
        #expect(PersonalWord.removing(rows, from: dictionary) == [Engine.Edit(previous: phrase, replacement: nil)])
    }
}

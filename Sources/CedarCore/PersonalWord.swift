/// A row of the Words or Quick Phrases list in Settings.
///
/// When the engine learns a word it files it under its pinyin and also under its 五笔 86 and 98
/// codes, so that it can be typed in 五笔 too. To the user that is one word: the row shows the
/// pinyin, and removing it or changing its text takes the codes along (the engine leaves them).
public struct PersonalWord: Hashable, Sendable {
    /// The entries the row stands for: one pinyin, English or quick phrase entry, or the 五笔 codes
    /// of a word whose pinyin is gone.
    public let entries: [Engine.UserWord]

    static let codeKinds: Set<String> = ["wubi", "wubi98"]

    public var value: String { entries[0].value }
    /// The pinyin spaced out, the English spelling, the abbreviation, or the 五笔 codes.
    public var key: String {
        var seen = Set<String>()
        return entries.map(\.key).filter { seen.insert($0).inserted }.joined(separator: ", ")
            .replacingOccurrences(of: "'", with: " ")
    }
    /// The entry the editor changes; a row of 五笔 codes can only be removed.
    public var entry: Engine.UserWord? { entries.count == 1 ? entries[0] : nil }

    /// The Words list: pinyin and English entries, with the 五笔 codes folded into their word.
    public static func words(in dictionary: [Engine.UserWord]) -> [PersonalWord] {
        let readings = Set(dictionary.filter { $0.kind == "pinyin" }.map(\.value))
        var rows: [[Engine.UserWord]] = []
        var orphanRow: [String: Int] = [:]
        for entry in dictionary {
            if entry.kind == "pinyin" || entry.kind == "english" {
                rows.append([entry])
            } else if codeKinds.contains(entry.kind), !readings.contains(entry.value) {
                if let row = orphanRow[entry.value] { rows[row].append(entry) } else {
                    orphanRow[entry.value] = rows.count
                    rows.append([entry])
                }
            }
        }
        return rows.map(PersonalWord.init)
    }

    public static func quickPhrases(in dictionary: [Engine.UserWord]) -> [PersonalWord] {
        dictionary.filter { $0.kind == "quick_phrase" }.map { PersonalWord(entries: [$0]) }
    }

    /// Deletes `words`, and the 五笔 codes of every word whose last pinyin entry goes with them.
    public static func removing(_ words: [PersonalWord], from dictionary: [Engine.UserWord]) -> [Engine.Edit] {
        let removed = words.flatMap(\.entries)
        let gone = Set(removed.filter { $0.kind == "pinyin" }.map(\.value))
            .subtracting(dictionary.filter { $0.kind == "pinyin" && !removed.contains($0) }.map(\.value))
        let codes = dictionary.filter { codeKinds.contains($0.kind) && gone.contains($0.value) && !removed.contains($0) }
        return (removed + codes).map { Engine.Edit(previous: $0, replacement: nil) }
    }

    /// Replaces the row's entry. A new text leaves the old one's 五笔 codes spelling nothing, so
    /// they go as if the word were removed.
    public func replacing(with replacement: Engine.UserWord, in dictionary: [Engine.UserWord]) -> [Engine.Edit] {
        guard let entry else { return [] }
        let codes = replacement.value == entry.value ? [] : Self.removing([self], from: dictionary).filter { $0.previous != entry }
        return [Engine.Edit(previous: entry, replacement: replacement)] + codes
    }
}

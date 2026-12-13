import Foundation

/// A key press, already decoded from the platform event.
public enum Key: Equatable, Sendable {
    /// A printable ASCII character as typed (already shifted, e.g. `A`, `!`, `<`).
    case char(Character)
    case space
    case enter(shift: Bool)
    case escape
    case backspace
    /// ⇧⌫: forget the highlighted candidate.
    case shiftBackspace
    case forwardDelete
    case left, right, up, down
    case tab(shift: Bool)
    case home, end
    case pageUp, pageDown
}

/// Inline (marked) text the host should show at the caret.
public struct Composition: Equatable, Sendable {
    public var text: String
    /// Caret offset in UTF-16 units, as `NSRange` expects.
    public var caret: Int
    /// While correcting a sentence: the part the candidates would replace, in UTF-16 units.
    public var focus: Range<Int>?

    public init(text: String, caret: Int, focus: Range<Int>? = nil) {
        self.text = text
        self.caret = caret
        self.focus = focus
    }
}

/// The candidates the window should show. `id` changes whenever the list does, and only then.
public struct CandidateList: Equatable, Sendable {
    public var id: UInt64
    public var mode: SortingMode
    public var groups: [CandidateGroup]

    public init(id: UInt64, mode: SortingMode = .frequency, groups: [CandidateGroup]) {
        self.id = id
        self.mode = mode
        self.groups = groups
    }

    /// All items in window order; the window's highlight and picks index into this.
    public var items: [CandidateItem] { groups.flatMap(\.items) }
    public var words: [String] { items.map(\.text) }
}

/// Navigation the system candidate window performs itself (InputMethodKit's `IMKCandidates`).
/// The session decides *which* keys navigate, mirroring macOS Pinyin; the window does the moving
/// and reports the new highlight back through `highlightedIndex`.
public enum CandidateCommand: Equatable, Sendable {
    /// Number key on the current line (`numberKeyPressed:`); the window reports the pick.
    case number(Int)
    case lineDown, lineUp
    case left, right
    case pageDown, pageUp
    case nextSortingMode(reverse: Bool)
}

/// The result of one key: whether we consumed it, text to insert into the client right now, and
/// candidate-window navigation to perform.
public struct Update: Equatable, Sendable {
    public var handled: Bool
    public var commit: String
    public var command: CandidateCommand?

    public init(handled: Bool, commit: String = "", command: CandidateCommand? = nil) {
        self.handled = handled
        self.commit = commit
        self.command = command
    }

    public static let passThrough = Update(handled: false)
    static let consumed = Update(handled: true)
}

/// macOS-Pinyin-style key handling on top of the engine. The engine owns spelling, decoding and
/// learning; the system candidate window owns layout and highlight movement. Key routing follows
/// `-[CIMPinyinEngine handleITABCEvent]` of the built-in Pinyin input method.
public final class InputSession {
    public private(set) var engine: Engine
    public let preferences: Preferences

    /// Index into `candidates.words` the window currently highlights. The host keeps it in sync.
    public var highlightedIndex = 0
    /// Whether the candidate window is expanded into its grid. The host keeps it in sync.
    public var isWindowExpanded = false

    private var state = Engine.State()
    private var cachedList: CandidateList?
    /// Bumped when the engine's candidates change. The engine's own revision also moves on keys
    /// that leave the list as it was (a digit it does not spell with), so it cannot identify the list.
    private var listID: UInt64 = 0
    /// The user moved the highlight since the list last changed; `-` then pages back instead of typing.
    private var hasNavigated = false
    /// Last character we know reached the client, for smart half-width punctuation after digits.
    private var lastOutput: Character?
    /// Words picked for the start of a longer input while the rest is still being composed. Like
    /// macOS Pinyin they stay inline (`你好shi jie`) and reach the client together with the rest.
    private var pickedPrefix = ""

    /// Called when a new composition starts; returns the text before the caret, if the client exposes it.
    public var contextProvider: (() -> String?)?
    /// Data for the 部首 / 笔画 / 表情 modes, and the 拆字 lookup. Modes without them list nothing.
    public var tables: SortingTables?
    public var chaizi: ChaiziLookup?
    /// The user's quick phrases (`dz` → an address), offered first when the input is exactly a key.
    public var quickPhrases: [String: [String]] = [:]
    /// OpenCC data for the Traditional input mode.
    public var converter: ChineseConverter?
    /// Set while the Traditional input mode is active: what is shown and committed is converted.
    public var traditional: TraditionalVariant? {
        didSet {
            guard traditional != oldValue else { return }
            listID += 1
        }
    }

    /// The expanded window's ranking mode. Picking another mode replaces the list; typing on resets it.
    public var sortingMode: SortingMode = .frequency {
        didSet {
            guard sortingMode != oldValue else { return }
            listID += 1
            highlightedIndex = 0
        }
    }

    /// The engine scheme of the active input mode.
    public private(set) var scheme: Engine.Scheme

    public init(engine: Engine, preferences: Preferences, scheme: Engine.Scheme = .quanpin) {
        self.engine = engine
        self.preferences = preferences
        self.scheme = scheme
    }

    /// Follows the input mode the user switched to (the composition is dropped).
    public func switchScheme(_ scheme: Engine.Scheme) throws {
        guard scheme != self.scheme else { return }
        try engine.switchScheme(scheme)
        self.scheme = scheme
        pickedPrefix = ""
        _ = apply(Engine.Result(handled: true, commit: nil, revision: 0))
        listID += 1
    }

    public var isComposing: Bool { state.isComposing }

    private var hasCandidates: Bool { state.candidateCount > 0 && !state.isPrediction }
    /// Next-word suggestions after a commit: shown, but only an explicit pick commits them.
    public var isPredicting: Bool { state.candidateCount > 0 && state.isPrediction }

    /// Correcting a converted sentence word by word (←/→ with `sentenceCorrection`).
    private var isCorrecting: Bool { !state.conversion.isEmpty }

    public var composition: Composition? {
        guard !state.editingText.isEmpty else { return nil }
        if isCorrecting {
            // Converted piece by piece so the focus still covers the same characters.
            let scalars = Array(state.conversion.unicodeScalars)
            func piece(_ part: ArraySlice<Unicode.Scalar>) -> String { String(String.UnicodeScalarView(part)) }
            let focus = state.conversionFocus.clamped(to: 0..<scalars.count)
            let before = display(pickedPrefix + piece(scalars[..<focus.lowerBound]))
            let focused = display(piece(scalars[focus]))
            let after = display(piece(scalars[focus.upperBound...]))
            let start = before.utf16.count
            return Composition(text: before + focused + after, caret: start, focus: start..<(start + focused.utf16.count))
        }
        let spelled = state.preedit.isEmpty ? state.editingText : state.preedit
        let text = spelled.replacingOccurrences(of: "'", with: " ")
        let caret = Self.caretInPreedit(editing: state.editingText, preedit: spelled, caretByte: state.caretByte)
        let prefix = display(pickedPrefix)
        return Composition(text: prefix + text, caret: prefix.utf16.count + caret)
    }

    /// Text as the active input mode writes it: Simplified as the engine gives it, or converted.
    private func display(_ text: String) -> String {
        guard let traditional, let converter else { return text }
        return converter.traditional(text, traditional)
    }

    /// The full candidate list for the current composition, as shown, or nil when there is nothing to show.
    public var candidates: CandidateList? {
        guard let list = rawCandidates else { return nil }
        if let cachedDisplayList, cachedDisplayList.id == list.id { return cachedDisplayList }
        let shown = traditional == nil ? list : CandidateList(id: list.id, mode: list.mode, groups: list.groups.map { group in
            CandidateGroup(title: group.title.map(display), items: group.items.map { CandidateItem(text: display($0.text), engineIndex: $0.engineIndex) })
        })
        cachedDisplayList = shown
        return shown
    }

    private var cachedDisplayList: CandidateList?

    /// The list in the engine's script; picks commit from it, and conversion happens on the way out.
    private var rawCandidates: CandidateList? {
        guard hasCandidates || isPredicting else { return nil }
        if let cachedList, cachedList.id == listID { return cachedList }
        let words = (0..<state.candidateCount).map { engine.candidate($0, revision: state.revision)?.word ?? "" }
        let groups: [CandidateGroup]
        switch isPredicting ? .frequency : sortingMode {
        case .frequency:
            let phrases = isCorrecting || isPredicting ? [] : quickPhrases[state.editingText.lowercased()] ?? []
            groups = [CandidateGroup(title: nil, items: phrases.map { CandidateItem(text: $0, engineIndex: nil) }
                + words.enumerated().map { CandidateItem(text: $1, engineIndex: $0) })]
        case .radical:
            groups = tables?.byRadical(words) ?? []
        case .stroke:
            groups = tables?.byStroke(words) ?? []
        case .emoji:
            groups = [CandidateGroup(title: nil, items: tables?.emoji(for: words) ?? [])]
        case .chaizi:
            let pinyin = state.preedit.isEmpty ? state.editingText : state.preedit
            let chars = chaizi?.characters(for: pinyin) ?? []
            groups = [CandidateGroup(title: nil, items: chars.map { CandidateItem(text: $0, engineIndex: nil) })]
        }
        let list = CandidateList(id: listID, mode: sortingMode, groups: groups)
        cachedList = list
        return list
    }

    private func item(at index: Int) -> CandidateItem? {
        let items = rawCandidates?.items ?? []
        return items.indices.contains(index) ? items[index] : nil
    }

    // MARK: Input

    public func handle(_ key: Key) -> Update {
        // Esc while correcting only leaves the correction (the engine's first Esc).
        if key == .escape, state.isComposing, !isCorrecting { pickedPrefix = "" }
        return finish(state.isComposing ? handleComposing(key) : handleIdle(key))
    }

    /// Commit whatever is inline as typed (e.g. focus loss, switching to another input source).
    public func commitRaw() -> String {
        guard state.isComposing else { return "" }
        return finish(Update(handled: true, commit: apply(engine.command(.commitRawWithoutLearning)))).commit
    }

    /// Pick a candidate by its index in `candidates.items` (number key, click, or Space).
    public func select(index: Int) -> Update {
        guard hasCandidates || isPredicting, let item = item(at: index) else { return .consumed }
        return finish(Update(handled: true, commit: commit(item)))
    }

    /// Forgets the highlighted candidate (⇧⌫ or the input menu): a learned word is deleted, a
    /// shipped one stops appearing. Returns whether anything was forgotten.
    @discardableResult
    public func forgetHighlighted() -> Bool {
        guard hasCandidates, let index = item(at: highlightedIndex)?.engineIndex else { return false }
        let result = engine.remove(index, revision: state.revision)
        _ = apply(result)
        return result.handled
    }

    /// Engine rows are committed through the engine (so it learns); emoji and 拆字 results replace
    /// the whole composition.
    private func commit(_ item: CandidateItem) -> String {
        if let index = item.engineIndex { return apply(engine.select(index, revision: state.revision)) }
        _ = apply(engine.command(.cancel))
        return item.text
    }

    /// Holds back text committed mid-composition and releases it with the end of the composition.
    private func finish(_ update: Update) -> Update {
        var update = update
        // Wubi enters each pick at once; the others keep partial picks inline.
        if state.isComposing, scheme != .wubi {
            pickedPrefix += update.commit
            update.commit = ""
        } else if !pickedPrefix.isEmpty {
            update.commit = pickedPrefix + update.commit
            pickedPrefix = ""
        }
        update.commit = display(update.commit)
        if let last = update.commit.last { lastOutput = last }
        return update
    }

    /// Focus or app changed: forget context used for smart punctuation and sentence rescoring.
    public func resetContext() {
        lastOutput = nil
        engine.resetContext()
    }

    public func noteCaretMoved() { lastOutput = nil }

    /// Clears next-word suggestions (focus moved, or a key that does not pick one).
    public func dismissPrediction() {
        guard isPredicting else { return }
        engine.set(.predictionAllowed, 0)
        engine.set(.predictionAllowed, 1)
        refresh()
    }

    private func refresh() {
        _ = apply(Engine.Result(handled: true, commit: nil, revision: 0))
    }

    private func handleIdle(_ key: Key) -> Update {
        if isPredicting {
            // Number keys pick a suggestion; letters start the next word; anything else dismisses.
            if case .char(let c) = key, c.isASCII, let digit = c.wholeNumberValue, (1...9).contains(digit) {
                return Update(handled: true, command: .number(digit))
            }
            let isLetter: Bool = if case .char(let c) = key { c.isASCII && c.isLetter } else { false }
            if !isLetter { dismissPrediction() }
            if key == .escape { return .consumed }
        }
        guard case .char(let c) = key, let ascii = c.asciiValue else {
            lastOutput = nil
            return .passThrough
        }
        // Zhuyin: digits and , . / ; - are bopomofo on the standard keyboard, so they start a syllable.
        if scheme == .zhuyin, state.spellingSymbols.contains(c) {
            return Update(handled: true, commit: apply(engine.keyChar(ascii)))
        }
        if c.isLetter {
            if let context = contextProvider?(), !context.isEmpty {
                engine.setContext(traditional == nil ? context : converter?.simplified(context) ?? context)
            }
            let result = engine.keyChar(ascii, shiftOnly: c.isUppercase)
            let commit = apply(result)
            return result.handled ? Update(handled: true, commit: commit) : .passThrough
        }
        if c.isLetter || c.isNumber || c == " " {
            lastOutput = c
            return .passThrough
        }
        // Punctuation right after a digit stays ASCII so numbers like 3.14 and 1,000 type naturally.
        if let last = lastOutput, last.isASCII, last.isNumber, ".,:".contains(c) {
            lastOutput = c
            return .passThrough
        }
        let result = engine.keyPunct(ascii)
        let commit = punctuated(apply(result))
        if result.handled { return Update(handled: true, commit: commit) }
        lastOutput = c
        return .passThrough
    }

    private func handleComposing(_ key: Key) -> Update {
        if scheme == .zhuyin, let update = handleZhuyin(key) { return update }
        switch key {
        case .char(let c):
            return handleComposingChar(c)
        case .space:
            if hasCandidates { return select(index: highlightedIndex) }
            // A corrected sentence with nothing left to replace: Space enters it.
            return Update(handled: true, commit: apply(engine.command(isCorrecting ? .commitCandidate : .commitRaw)))
        case .enter(let shift):
            // While correcting, Return enters the sentence as shown rather than the letters.
            if isCorrecting { return Update(handled: true, commit: apply(engine.command(.commitCandidate))) }
            return Update(handled: true, commit: apply(engine.command(shift ? .commitRawWithoutLearning : .commitRaw)))
        case .escape:
            return Update(handled: true, commit: apply(engine.command(.cancel)))
        case .backspace:
            return Update(handled: true, commit: apply(engine.command(.backspace)))
        case .shiftBackspace:
            if preferences.forgetWordShortcut, forgetHighlighted() { return .consumed }
            return Update(handled: true, commit: apply(engine.command(.backspace)))
        case .forwardDelete:
            return Update(handled: true, commit: apply(engine.command(.deleteForward)))
        case .left:
            // On the first candidate, Left moves the caret inside the pinyin instead — or, with
            // sentence correction, steps back through the converted sentence.
            if hasCandidates, highlightedIndex != 0, !isCorrecting { return navigate(.left) }
            let correct = preferences.sentenceCorrection || isCorrecting
            return Update(handled: true, commit: apply(engine.command(correct ? .conversionLeft : .moveLeft)))
        case .right:
            if isCorrecting { return Update(handled: true, commit: apply(engine.command(.conversionRight))) }
            // Right walks the candidates only once the caret is at the end of the pinyin.
            if hasCandidates, state.caretByte >= state.editingText.utf8.count { return navigate(.right) }
            return Update(handled: true, commit: apply(engine.command(.moveRight)))
        case .down:
            return hasCandidates ? navigate(.lineDown) : .consumed
        case .up:
            return hasCandidates ? navigate(.lineUp) : .consumed
        case .pageDown:
            return hasCandidates ? navigate(.pageDown) : .consumed
        case .pageUp:
            return hasCandidates ? navigate(.pageUp) : .consumed
        case .tab(let shift):
            return hasCandidates && isWindowExpanded ? navigate(.nextSortingMode(reverse: shift)) : .consumed
        case .home:
            return Update(handled: true, commit: apply(engine.command(.moveHome)))
        case .end:
            return Update(handled: true, commit: apply(engine.command(.moveEnd)))
        }
    }

    /// macOS Zhuyin's keys where they differ from pinyin (Apple's guide, 繁體注音): the text
    /// converts as you type; Space after a complete syllable opens the candidates (before one, it
    /// is the first tone), Space again moves down a row; Return picks a candidate or enters the
    /// text; ⇧⌫ removes the last key. The engine has no caret inside a zhuyin sentence, so ← and →
    /// do nothing rather than end the composition.
    private func handleZhuyin(_ key: Key) -> Update? {
        let listOpen = hasCandidates
        switch key {
        case .space:
            if listOpen { return navigate(.lineDown) }
            guard Self.endsWithCompleteSyllable(state.preedit) else { return Update(handled: true, commit: apply(engine.keyChar(0x20))) }
            return Update(handled: true, commit: apply(engine.command(.openCandidateList)))
        case .enter:
            if listOpen { return select(index: highlightedIndex) }
            return Update(handled: true, commit: apply(engine.command(.commitCandidate)))
        case .escape where listOpen:
            return Update(handled: true, commit: apply(engine.command(.openCandidateList)))
        case .shiftBackspace:
            let keys = String(state.editingText.dropLast())
            _ = apply(engine.command(.cancel))
            for byte in keys.utf8 { _ = apply(engine.keyChar(byte)) }
            return .consumed
        case .left, .right, .home, .end:
            return listOpen ? navigate(key == .left ? .left : .right) : .consumed
        case .char(let c) where listOpen && c.isASCII && (1...9).contains(c.wholeNumberValue ?? 0):
            return Update(handled: true, command: .number(c.wholeNumberValue!))
        default:
            return nil
        }
    }

    /// Whether the zhuyin preedit ends in a converted character rather than bopomofo still being typed.
    static func endsWithCompleteSyllable(_ preedit: String) -> Bool {
        guard let last = preedit.unicodeScalars.last else { return false }
        let bopomofo = (0x3100...0x312F).contains(last.value) || (0x31A0...0x31BF).contains(last.value)
        let tone = ["ˊ", "ˇ", "ˋ", "˙"].contains(String(last))
        return !bopomofo && !tone
    }

    private func handleComposingChar(_ c: Character) -> Update {
        guard let ascii = c.asciiValue else { return .consumed }
        if c.isLetter, scheme == .wubi, state.editingText.count >= 4 {
            // A fifth key enters the highlighted candidate (or drops a code with none) and starts
            // the next code, as wubi input methods do.
            var commit = ""
            if hasCandidates, let item = item(at: highlightedIndex) { commit = self.commit(item) } else { _ = apply(engine.command(.cancel)) }
            commit += apply(engine.keyChar(ascii, shiftOnly: c.isUppercase))
            return Update(handled: true, commit: commit + autoCommitUniqueWubi())
        }
        if c.isLetter || c == "'" || state.spellingSymbols.contains(c) {
            return Update(handled: true, commit: apply(engine.keyChar(ascii)) + autoCommitUniqueWubi())
        }
        if c.isNumber {
            let result = engine.keyChar(ascii)
            if result.handled || result.commit != nil {
                return Update(handled: true, commit: apply(result))
            }
            // Unhandled characters still advance the revision; later picks must use the new one.
            state.revision = result.revision
            guard hasCandidates, let digit = c.wholeNumberValue, (1...9).contains(digit) else { return .consumed }
            return Update(handled: true, command: .number(digit))
        }
        // = and ] go to the next line; [ always, and - once the user has moved the highlight, go back.
        if hasCandidates {
            if c == "=" || c == "]" { return navigate(.lineDown) }
            if c == "[" || (c == "-" && hasNavigated) { return navigate(.lineUp) }
        }
        // Any other punctuation ends the composition with the highlighted candidate.
        var commit = ""
        if hasCandidates, let item = item(at: highlightedIndex), item.engineIndex != 0 {
            commit += item.engineIndex.map { apply(engine.finish(from: $0, revision: state.revision)) } ?? self.commit(item)
        }
        let result = engine.keyPunct(ascii)
        commit += punctuated(apply(result))
        if !result.handled {
            // ASCII punctuation (half-width mode, or keys without a Chinese form): the engine leaves
            // the composition alone, so end it ourselves and type the key as is.
            if state.isComposing {
                commit += apply(hasCandidates
                    ? engine.finish(from: 0, revision: state.revision)
                    : engine.command(.commitRaw))
            }
            commit.append(c)
        }
        return Update(handled: true, commit: commit)
    }

    /// A complete four-key wubi code with exactly one candidate is entered straight away.
    private func autoCommitUniqueWubi() -> String {
        guard scheme == .wubi, preferences.wubiAutoCommitUnique, state.editingText.count == 4, state.candidateCount == 1 else { return "" }
        return apply(engine.select(0, revision: state.revision))
    }

    /// Applies the user's punctuation replacements to text a punctuation key produced; the mark
    /// is at its end (anything before it is the composition the key ended).
    private func punctuated(_ text: String) -> String {
        guard !preferences.punctuationOverrides.isEmpty else { return text }
        for (output, replacement) in preferences.punctuationOverrides.sorted(by: { $0.key.count > $1.key.count })
        where !output.isEmpty && text.hasSuffix(output) {
            return String(text.dropLast(output.count)) + replacement
        }
        return text
    }

    private func navigate(_ command: CandidateCommand) -> Update {
        hasNavigated = true
        return Update(handled: true, command: command)
    }

    /// Re-read the engine state after a mutating call; a new candidate list resets navigation.
    private func apply(_ result: Engine.Result) -> String {
        let previous = state.revision
        state = engine.state()
        if state.revision != previous {
            listID += 1
            sortingMode = .frequency
            highlightedIndex = 0
            hasNavigated = false
            // Single-letter quanpin starts with a short list; the window scrolls freely, so take it all.
            if state.editingText.count == 1, engine.expandCandidates() { state = engine.state() }
        }
        return result.commit ?? ""
    }

    static func caretInPreedit(editing: String, preedit: String, caretByte: Int) -> Int {
        let editingUTF8 = Array(editing.utf8)
        let target = min(caretByte, editingUTF8.count)
        // Shuangpin preedit is the expanded quanpin, so only the end maps exactly.
        if target == editingUTF8.count { return preedit.utf16.count }
        var e = 0
        var utf16 = 0
        for scalar in preedit.unicodeScalars {
            if e >= target { break }
            if e < editingUTF8.count, scalar.isASCII, UInt8(scalar.value) == editingUTF8[e] { e += 1 }
            utf16 += scalar.utf16.count
        }
        return utf16
    }
}

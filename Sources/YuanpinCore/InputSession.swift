import Foundation

/// A key press, already decoded from the platform event.
public enum Key: Equatable, Sendable {
    /// A printable ASCII character as typed (already shifted, e.g. `A`, `!`, `<`).
    case char(Character)
    case space
    case enter(shift: Bool)
    case escape
    case backspace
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
}

/// The candidates the window should show. `id` changes whenever the list does, and only then.
public struct CandidateList: Equatable, Sendable {
    public var id: UInt64
    public var words: [String]

    public init(id: UInt64, words: [String]) {
        self.id = id
        self.words = words
    }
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

    public init(engine: Engine, preferences: Preferences) {
        self.engine = engine
        self.preferences = preferences
    }

    public var isComposing: Bool { state.isComposing }

    private var hasCandidates: Bool { state.candidateCount > 0 && !state.isPrediction }

    public var composition: Composition? {
        guard !state.editingText.isEmpty else { return nil }
        let display = state.preedit.isEmpty ? state.editingText : state.preedit
        let text = display.replacingOccurrences(of: "'", with: " ")
        let caret = Self.caretInPreedit(editing: state.editingText, preedit: display, caretByte: state.caretByte)
        return Composition(text: pickedPrefix + text, caret: pickedPrefix.utf16.count + caret)
    }

    /// The full candidate list for the current composition, or nil when there is nothing to show.
    public var candidates: CandidateList? {
        guard hasCandidates else { return nil }
        if let cachedList, cachedList.id == listID { return cachedList }
        let words = (0..<state.candidateCount).map { engine.candidate($0, revision: state.revision)?.word ?? "" }
        let list = CandidateList(id: listID, words: words)
        cachedList = list
        return list
    }

    // MARK: Input

    public func handle(_ key: Key) -> Update {
        if key == .escape, state.isComposing { pickedPrefix = "" }
        return finish(state.isComposing ? handleComposing(key) : handleIdle(key))
    }

    /// Commit whatever is inline as typed (e.g. focus loss, switching to another input source).
    public func commitRaw() -> String {
        guard state.isComposing else { return "" }
        return finish(Update(handled: true, commit: apply(engine.command(.commitRawWithoutLearning)))).commit
    }

    /// Pick a candidate by its index in `candidates` (number key, click, or Space).
    public func select(index: Int) -> Update {
        guard hasCandidates, index >= 0, index < state.candidateCount else { return .consumed }
        return finish(Update(handled: true, commit: apply(engine.select(index, revision: state.revision))))
    }

    /// Holds back text committed mid-composition and releases it with the end of the composition.
    private func finish(_ update: Update) -> Update {
        var update = update
        if state.isComposing {
            pickedPrefix += update.commit
            update.commit = ""
        } else if !pickedPrefix.isEmpty {
            update.commit = pickedPrefix + update.commit
            pickedPrefix = ""
        }
        if let last = update.commit.last { lastOutput = last }
        return update
    }

    /// Focus or app changed: forget context used for smart punctuation and sentence rescoring.
    public func resetContext() {
        lastOutput = nil
        engine.resetContext()
    }

    public func noteCaretMoved() { lastOutput = nil }

    private func handleIdle(_ key: Key) -> Update {
        guard case .char(let c) = key, let ascii = c.asciiValue else {
            lastOutput = nil
            return .passThrough
        }
        if c.isLowercase, c.isLetter {
            if let context = contextProvider?(), !context.isEmpty { engine.setContext(context) }
            return Update(handled: true, commit: apply(engine.keyChar(ascii)))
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
        let commit = apply(result)
        if result.handled { return Update(handled: true, commit: commit) }
        lastOutput = c
        return .passThrough
    }

    private func handleComposing(_ key: Key) -> Update {
        switch key {
        case .char(let c):
            return handleComposingChar(c)
        case .space:
            if hasCandidates { return select(index: highlightedIndex) }
            return Update(handled: true, commit: apply(engine.command(.commitRaw)))
        case .enter(let shift):
            return Update(handled: true, commit: apply(engine.command(shift ? .commitRawWithoutLearning : .commitRaw)))
        case .escape:
            return Update(handled: true, commit: apply(engine.command(.cancel)))
        case .backspace:
            return Update(handled: true, commit: apply(engine.command(.backspace)))
        case .forwardDelete:
            return Update(handled: true, commit: apply(engine.command(.deleteForward)))
        case .left:
            // On the first candidate, Left moves the caret inside the pinyin instead.
            if hasCandidates, highlightedIndex != 0 { return navigate(.left) }
            return Update(handled: true, commit: apply(engine.command(.moveLeft)))
        case .right:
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

    private func handleComposingChar(_ c: Character) -> Update {
        guard let ascii = c.asciiValue else { return .consumed }
        if c.isLetter || c == "'" || state.spellingSymbols.contains(c) {
            return Update(handled: true, commit: apply(engine.keyChar(ascii)))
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
        if highlightedIndex != 0, hasCandidates {
            commit += apply(engine.finish(from: highlightedIndex, revision: state.revision))
        }
        let result = engine.keyPunct(ascii)
        commit += apply(result)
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

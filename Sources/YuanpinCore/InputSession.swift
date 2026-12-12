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

/// What the candidate window should display. Rows are fixed-size slices of the engine's list.
public struct CandidateWindow: Equatable, Sendable {
    public var rows: [[String]]
    /// Absolute row index of `rows[0]`.
    public var firstRow: Int
    /// Index into `rows`.
    public var highlightedRow: Int
    public var highlightedColumn: Int
    public var isExpanded: Bool
    public var canPageUp: Bool
    public var canPageDown: Bool

    public init(rows: [[String]], firstRow: Int, highlightedRow: Int, highlightedColumn: Int,
                isExpanded: Bool, canPageUp: Bool, canPageDown: Bool) {
        self.rows = rows
        self.firstRow = firstRow
        self.highlightedRow = highlightedRow
        self.highlightedColumn = highlightedColumn
        self.isExpanded = isExpanded
        self.canPageUp = canPageUp
        self.canPageDown = canPageDown
    }

    public var highlightedWord: String? {
        rows.indices.contains(highlightedRow) && rows[highlightedRow].indices.contains(highlightedColumn)
            ? rows[highlightedRow][highlightedColumn] : nil
    }
}

/// The result of one key: whether we consumed it, and text to insert into the client right now.
public struct Update: Equatable, Sendable {
    public var handled: Bool
    public var commit: String

    public init(handled: Bool, commit: String) {
        self.handled = handled
        self.commit = commit
    }

    public static let passThrough = Update(handled: false, commit: "")
}

/// macOS-Pinyin-style key handling on top of the engine. Owns candidate navigation (highlight,
/// rows, expansion); the engine owns spelling, decoding and learning.
public final class InputSession {
    public private(set) var engine: Engine
    public let preferences: Preferences
    public var rowSize: Int { preferences.candidatesPerPage }
    public static let expandedRowCount = 6

    private var state = Engine.State()
    private var highlight = 0
    private var expanded = false
    private var expandedTopRow = 0
    private var expandedFromEngine = false
    /// Last character we know reached the client, for smart half-width punctuation after digits.
    private var lastOutput: Character?

    /// Called when a new composition starts; returns the text before the caret, if the client exposes it.
    public var contextProvider: (() -> String?)?

    public init(engine: Engine, preferences: Preferences) {
        self.engine = engine
        self.preferences = preferences
        engine.set(.firstPageRows, preferences.candidatesPerPage)
    }

    public var isComposing: Bool { state.isComposing }

    public var composition: Composition? {
        guard !state.editingText.isEmpty else { return nil }
        let display = state.preedit.isEmpty ? state.editingText : state.preedit
        let text = display.replacingOccurrences(of: "'", with: " ")
        let caret = Self.caretInPreedit(editing: state.editingText, preedit: display, caretByte: state.caretByte)
        return Composition(text: text, caret: caret)
    }

    public var window: CandidateWindow? {
        guard state.candidateCount > 0, !state.isPrediction else { return nil }
        let totalRows = (state.candidateCount + rowSize - 1) / rowSize
        let currentRow = highlight / rowSize
        let first = expanded ? expandedTopRow : currentRow
        let visible = expanded ? min(Self.expandedRowCount, totalRows - first) : 1
        let rows = (first..<first + visible).map { row in
            (row * rowSize..<min((row + 1) * rowSize, state.candidateCount)).compactMap {
                engine.candidate($0, revision: state.revision)?.word
            }
        }
        return CandidateWindow(
            rows: rows,
            firstRow: first,
            highlightedRow: currentRow - first,
            highlightedColumn: highlight % rowSize,
            isExpanded: expanded,
            canPageUp: currentRow > 0,
            canPageDown: currentRow < totalRows - 1 || canGrow
        )
    }

    private var canGrow: Bool { !expandedFromEngine && state.editingText.count == 1 }

    // MARK: Input

    public func handle(_ key: Key) -> Update {
        let wasComposing = state.isComposing
        let update = wasComposing ? handleComposing(key) : handleIdle(key)
        if let last = update.commit.last { lastOutput = last }
        return update
    }

    /// Commit whatever is inline as typed (e.g. focus loss, switching to another input source).
    public func commitRaw() -> String {
        guard state.isComposing else { return "" }
        let commit = apply(engine.command(.commitRawWithoutLearning))
        lastOutput = commit.last
        return commit
    }

    public func cancel() {
        guard state.isComposing else { return }
        _ = apply(engine.command(.cancel))
    }

    /// Pick a candidate by its position in the visible window (mouse click).
    public func select(row: Int, column: Int) -> Update {
        guard let window else { return .passThrough }
        let index = (window.firstRow + row) * rowSize + column
        guard index < state.candidateCount else { return Update(handled: true, commit: "") }
        let update = Update(handled: true, commit: apply(engine.select(index, revision: state.revision)))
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
            if state.candidateCount > 0 {
                return Update(handled: true, commit: apply(engine.select(highlight, revision: state.revision)))
            }
            return Update(handled: true, commit: apply(engine.command(.commitRaw)))
        case .enter(let shift):
            return Update(handled: true, commit: apply(engine.command(shift ? .commitRawWithoutLearning : .commitRaw)))
        case .escape:
            if expanded {
                expanded = false
                return Update(handled: true, commit: "")
            }
            return Update(handled: true, commit: apply(engine.command(.cancel)))
        case .backspace:
            return Update(handled: true, commit: apply(engine.command(.backspace)))
        case .forwardDelete:
            return Update(handled: true, commit: apply(engine.command(.deleteForward)))
        case .left:
            moveHighlight(to: highlight - 1)
        case .right:
            moveHighlight(to: highlight + 1)
        case .down, .tab(shift: false):
            if expanded { moveHighlight(to: highlight + rowSize, clampToLast: true) } else { setExpanded(true) }
        case .up, .tab(shift: true):
            if expanded, highlight / rowSize == 0 { setExpanded(false) } else if expanded { moveHighlight(to: highlight - rowSize) }
        case .pageDown:
            page(+1)
        case .pageUp:
            page(-1)
        case .home, .end:
            break
        }
        return Update(handled: true, commit: "")
    }

    private func handleComposingChar(_ c: Character) -> Update {
        guard let ascii = c.asciiValue else { return Update(handled: true, commit: "") }
        if c.isLetter || c == "'" || state.spellingSymbols.contains(c) {
            return Update(handled: true, commit: apply(engine.keyChar(ascii)))
        }
        if c.isNumber {
            let result = engine.keyChar(ascii)
            if result.handled || result.commit != nil {
                return Update(handled: true, commit: apply(result))
            }
            state.revision = result.revision
            guard let digit = c.wholeNumberValue, digit >= 1, digit <= rowSize, state.candidateCount > 0 else {
                return Update(handled: true, commit: "")
            }
            let index = (highlight / rowSize) * rowSize + digit - 1
            guard index < state.candidateCount else { return Update(handled: true, commit: "") }
            return Update(handled: true, commit: apply(engine.select(index, revision: result.revision)))
        }
        // macOS Pinyin pages rows with -/= and [/].
        if state.candidateCount > 0, "-=[]".contains(c) {
            page(c == "=" || c == "]" ? +1 : -1)
            return Update(handled: true, commit: "")
        }
        // Any other punctuation ends the composition with the highlighted candidate.
        var commit = ""
        if highlight != 0, state.candidateCount > 0 {
            commit += apply(engine.finish(from: highlight, revision: state.revision))
        }
        let result = engine.keyPunct(ascii)
        commit += apply(result)
        if !result.handled {
            // ASCII punctuation (half-width mode, or keys without a Chinese form): the engine leaves
            // the composition alone, so end it ourselves and type the key as is.
            if state.isComposing {
                commit += apply(state.candidateCount > 0
                    ? engine.finish(from: 0, revision: state.revision)
                    : engine.command(.commitRaw))
            }
            commit.append(c)
        }
        return Update(handled: true, commit: commit)
    }

    // MARK: Navigation

    private func setExpanded(_ value: Bool) {
        guard state.candidateCount > 0 else { return }
        if value { growIfNeeded() }
        expanded = value
        expandedTopRow = highlight / rowSize
    }

    private func page(_ delta: Int) {
        let row = highlight / rowSize + delta
        guard row >= 0 else { return }
        if row * rowSize >= state.candidateCount { growIfNeeded() }
        guard row * rowSize < state.candidateCount else { return }
        moveHighlight(to: row * rowSize)
    }

    private func moveHighlight(to index: Int, clampToLast: Bool = false) {
        if index >= state.candidateCount { growIfNeeded() }
        var target = index
        if clampToLast, target >= state.candidateCount, (target / rowSize) * rowSize < state.candidateCount {
            target = state.candidateCount - 1
        }
        guard target >= 0, target < state.candidateCount else { return }
        highlight = target
        let row = target / rowSize
        if row < expandedTopRow { expandedTopRow = row }
        if row >= expandedTopRow + Self.expandedRowCount { expandedTopRow = row - Self.expandedRowCount + 1 }
    }

    /// Single-letter quanpin starts with a short list; fetch the rest once the user goes past it.
    private func growIfNeeded() {
        guard canGrow else { return }
        expandedFromEngine = true
        if engine.expandCandidates() { state = engine.state() }
    }

    /// Re-read the engine state after a mutating call; new candidates reset navigation.
    private func apply(_ result: Engine.Result) -> String {
        let previous = state.revision
        state = engine.state()
        if state.revision != previous {
            highlight = 0
            expanded = false
            expandedTopRow = 0
            expandedFromEngine = false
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

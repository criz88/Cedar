import AppKit
import InputMethodKit
import YuanpinCore

protocol CandidateWindowDelegate: AnyObject {
    func candidateWindow(didHighlight index: Int)
    func candidateWindow(didSelect index: Int)
    func candidateWindow(didSelectSortingMode mode: SortingMode)
}

/// The system candidate window, set up the way macOS Pinyin sets up its own: an expandable
/// `IMKCandidates` grid fed with an `IMKCandidateListDictionary`, with this object as its delegate
/// (the role `IMKCandidateBasedInputController` plays for the built-in input methods).
final class CandidateWindow: NSObject, YPCandidatesDelegate {
    private static var instance: CandidateWindow?
    private static var unsupported = false

    /// The process-wide window, created on first use with the IMK server.
    static func shared(server: IMKServer?) -> CandidateWindow? {
        if let instance { return instance }
        guard !unsupported, let server else { return nil }
        guard YPCandidateWindowSupported(),
              let candidates = IMKCandidates(server: server, panelType: kIMKScrollingGridCandidatePanel) else {
            unsupported = true
            log.fault("system candidate window API unavailable on this macOS")
            return nil
        }
        instance = CandidateWindow(candidates: candidates)
        return instance
    }

    private static let sortingModes = SortingMode.allCases.map(\.rawValue)

    weak var delegate: CandidateWindowDelegate?

    private let candidates: IMKCandidates
    private var objects: [AnyObject] = []
    private var shownListID: UInt64?
    /// Top-left the window keeps while it grows or shrinks below the text, so the first line never
    /// moves. IMK otherwise re-derives the position for every animation step.
    private var pinnedTopLeft: NSPoint?

    private init(candidates: IMKCandidates) {
        self.candidates = candidates
        super.init()
        YPCatch {
            candidates.setDelegate(self)
            candidates.setSortingModes(Self.sortingModes)
        }
        applyFontSize()
    }

    /// Candidate text size, shared with macOS Pinyin's own "Font size" setting.
    private static var systemFontSize: CGFloat {
        let size = UserDefaults(suiteName: "com.apple.inputmethod.CoreChineseEngineFramework")?.double(forKey: "fontSize") ?? 0
        return size >= 12 && size <= 36 ? size : 16
    }

    /// As -[CIMBaseEngine updateCandidateController:]: the size, and the Chinese UI system font.
    private func applyFontSize() {
        let size = Self.systemFontSize
        let font = CTFontCreateUIFontForLanguage(.system, size, "zh-Hans" as CFString) as NSFont? ?? .systemFont(ofSize: size)
        YPCatch {
            candidates.setFontSize(Double(size))
            candidates.setTitleAttributes([.font: font])
        }
    }

    var debugState: String { "visible=\(candidates.isVisible()) expanded=\(candidates.isExpanded())" }
    var frame: NSRect { candidates.candidateFrame() }

    var isExpanded: Bool {
        var expanded = false
        YPCatch { expanded = candidates.isVisible() && candidates.isExpanded() }
        return expanded
    }

    /// Shows `list` under the composition. A list already on screen keeps its highlight and scroll.
    func show(_ list: CandidateList, inlineText: String, client: (any IMKTextInput)?) {
        guard list.id != shownListID || !candidates.isVisible() else { return }
        if !candidates.isVisible() { applyFontSize() }
        if !isExpanded { pinnedTopLeft = nil }
        let groups = list.groups.map { YPMakeCandidates($0.items.map(\.text)) as [AnyObject] }
        objects = groups.flatMap { $0 }
        shownListID = list.id
        let dictionary: Any = list.groups.contains { $0.title != nil }
            ? YPMakeGroupedCandidateListDictionary(list.groups.map { $0.title ?? "" }, groups)
            : YPMakeCandidateListDictionary(objects)
        let shown = YPCatch {
            // Same level IMKCandidateBasedInputController uses: the client window's own.
            if let client { candidates.setWindowLevel(UInt64(max(0, client.windowLevel()))) }
            candidates.setInlineText(NSAttributedString(string: inlineText))
            candidates.setCandidateListDictionary(dictionary)
            candidates.setSelectedSortingMode(list.mode.rawValue, userInitiated: false)
            candidates.show(kIMKLocateCandidatesBelowHint)
        }
        if !shown { hide() }
    }

    func hide() {
        shownListID = nil
        pinnedTopLeft = nil
        guard candidates.isVisible() else { return }
        YPCatch { candidates.hide() }
    }

    /// Runs a navigation command. `caret` is the client's line rect, used to tell whether the window
    /// hangs below the text (then it grows downward from a fixed top).
    func perform(_ command: CandidateCommand, caret: NSRect) {
        if pinnedTopLeft == nil, command != .left, command != .right {
            pinTopIfBelow(caret: caret)
        }
        YPCatch {
            switch command {
            case .number(let n): _ = candidates.numberKeyPressed(UInt(n))
            case .lineDown: candidates.moveDown(nil)
            case .lineUp: candidates.moveUp(nil)
            case .left: candidates.moveLeft(nil)
            case .right: candidates.moveRight(nil)
            case .pageDown: candidates.pageDown(nil)
            case .pageUp: candidates.pageUp(nil)
            case .nextSortingMode(let reverse):
                if reverse { candidates.selectPreviousSortingMethod() } else { candidates.selectNextSortingMethod() }
            }
        }
    }

    private func pinTopIfBelow(caret: NSRect) {
        let frame = candidates.candidateFrame()
        guard candidates.isVisible(), caret != .zero, frame.maxY <= caret.minY + 2 else { return }
        let screen = NSScreen.screens.first { $0.frame.intersects(frame) } ?? NSScreen.main
        // Leave IMK to flip the window above the text when the grid would not fit below.
        let roomNeeded = Self.systemFontSize * 14
        guard let screen, frame.maxY - screen.visibleFrame.minY >= roomNeeded else { return }
        pinnedTopLeft = NSPoint(x: frame.minX, y: frame.maxY)
    }

    /// Smoke test hook: pin as if the window hung below text whose line ends at `topLeft.y`.
    func pin(topLeft: NSPoint) { pinnedTopLeft = topLeft }

    override func responds(to selector: Selector!) -> Bool {
        if selector == #selector(YPCandidatesDelegate.windowPosition(forController:proposedSize:)) {
            return pinnedTopLeft != nil
        }
        return super.responds(to: selector)
    }

    func windowPosition(forController controller: Any, proposedSize size: NSSize) -> NSPoint {
        pinnedTopLeft ?? .zero
    }

    private func index(of candidate: Any?) -> Int? {
        guard let candidate = candidate as AnyObject? else { return nil }
        return objects.firstIndex { $0 === candidate }
    }

    // MARK: YPCandidatesDelegate

    func candidateSelectionChanged(_ candidate: Any, candidateController controller: Any) {
        if let index = index(of: candidate) { delegate?.candidateWindow(didHighlight: index) }
    }

    func candidateSelected(_ candidate: Any, candidateController controller: Any) {
        if let index = index(of: candidate) { delegate?.candidateWindow(didSelect: index) }
    }

    func selectedCandidate(forProposedCandidate candidate: Any?, candidateController controller: Any) -> Any? {
        candidate ?? objects.first
    }

    func firstVisibleLine(forCandidateController controller: Any) -> UInt { 0 }
    func didSelectSortingMode(_ mode: String, candidateController controller: Any) {
        if let mode = SortingMode(rawValue: mode) { delegate?.candidateWindow(didSelectSortingMode: mode) }
    }
    func didFinishInteracting(_ sender: Any) {}
    func didHideCandidates(_ controller: Any) {}
    func didShowCandidates(_ controller: Any) {}
    func didUpdateCandidates(_ controller: Any) {}
}

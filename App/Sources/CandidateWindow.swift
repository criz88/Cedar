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
        YPInstallTopAnchoredPanelResize()
        instance = CandidateWindow(candidates: candidates)
        return instance
    }

    /// The sorting bar's labels, in the script of the active input mode (as the system's Simplified
    /// and Traditional Pinyin label it). Labels are also how IMK names the selected mode.
    private static let traditionalLabels: [SortingMode: String] = [
        .frequency: "詞頻", .radical: "部首", .stroke: "筆畫", .emoji: "表情", .chaizi: "拆字",
    ]
    private var traditional = false
    private func label(_ mode: SortingMode) -> String { traditional ? Self.traditionalLabels[mode] ?? mode.rawValue : mode.rawValue }

    weak var delegate: CandidateWindowDelegate?

    private let candidates: IMKCandidates
    private var objects: [AnyObject] = []
    private var shownListID: UInt64?

    private init(candidates: IMKCandidates) {
        self.candidates = candidates
        super.init()
        YPCatch {
            candidates.setDelegate(self)
            candidates.setSortingModes(SortingMode.allCases.map(label))
        }
        applyFontSize()
    }

    /// Switches labels and font to the Traditional (or back to the Simplified) input mode.
    func setTraditional(_ traditional: Bool) {
        guard traditional != self.traditional else { return }
        self.traditional = traditional
        YPCatch { candidates.setSortingModes(SortingMode.allCases.map(label)) }
        applyFontSize()
    }

    /// As -[CIMBaseEngine updateCandidateController:]: the size, and the Chinese UI system font.
    private func applyFontSize() {
        let size = CGFloat(EngineHost.shared.preferences.candidateFontSize)
        let language = (traditional ? "zh-Hant" : "zh-Hans") as CFString
        let font = CTFontCreateUIFontForLanguage(.system, size, language) as NSFont? ?? .systemFont(ofSize: size)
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
            candidates.setSelectedSortingMode(label(list.mode), userInitiated: false)
            candidates.show(kIMKLocateCandidatesBelowHint)
        }
        if !shown { hide() }
    }

    func hide() {
        shownListID = nil
        guard candidates.isVisible() else { return }
        YPCatch { candidates.hide() }
    }

    func perform(_ command: CandidateCommand) {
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
        if let mode = SortingMode.allCases.first(where: { label($0) == mode }) { delegate?.candidateWindow(didSelectSortingMode: mode) }
    }
    func didFinishInteracting(_ sender: Any) {}
    func didHideCandidates(_ controller: Any) {}
    func didShowCandidates(_ controller: Any) {}
    func didUpdateCandidates(_ controller: Any) {}
}

import AppKit
import YuanpinCore

protocol CandidatePanelDelegate: AnyObject {
    func candidatePanel(didSelectRow row: Int, column: Int)
    /// +1 for the next row, -1 for the previous one.
    func candidatePanel(didScroll direction: Int)
    func candidatePanelDidToggleExpansion()
}

/// The candidate window: a borderless, non-activating panel drawn to match the system Pinyin
/// candidate bar (single row with an expand chevron; expands into an aligned grid).
final class CandidatePanel {
    static let shared = CandidatePanel()

    weak var delegate: CandidatePanelDelegate?

    private let panel: NSPanel
    private let candidateView = CandidateView()
    private let background: NSView

    private init() {
        panel = NonActivatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 30),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.animationBehavior = .none

        let radius = CandidateView.Metrics.panelCornerRadius
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = radius
            glass.contentView = candidateView
            background = glass
        } else {
            let effect = NSVisualEffectView()
            effect.material = .popover
            effect.state = .active
            effect.blendingMode = .behindWindow
            effect.wantsLayer = true
            effect.layer?.cornerRadius = radius
            effect.layer?.cornerCurve = .continuous
            effect.layer?.masksToBounds = true
            effect.addSubview(candidateView)
            background = effect
        }
        panel.contentView = background
        candidateView.onSelect = { [weak self] row, column in self?.delegate?.candidatePanel(didSelectRow: row, column: column) }
        candidateView.onToggleExpansion = { [weak self] in self?.delegate?.candidatePanelDidToggleExpansion() }
        candidateView.onScroll = { [weak self] direction in self?.delegate?.candidatePanel(didScroll: direction) }
    }

    func show(_ window: CandidateWindow, below caret: NSRect) {
        candidateView.model = window
        let size = candidateView.fittingSize
        candidateView.frame = NSRect(origin: .zero, size: size)
        panel.setFrame(frame(for: size, caret: caret), display: false)
        // A level above Spotlight and full-screen apps, but not so high that games misbehave.
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)
        candidateView.needsDisplay = true
        if !panel.isVisible { panel.orderFrontRegardless() }
        panel.invalidateShadow()
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
    }

    private func frame(for size: NSSize, caret: NSRect) -> NSRect {
        var anchor = caret
        if anchor == .zero { anchor = NSRect(origin: NSEvent.mouseLocation, size: .zero) }
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor.insetBy(dx: -1, dy: -1)) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .infinite
        let gap: CGFloat = 4
        // Align the first candidate's text with the start of the inline composition.
        var origin = NSPoint(x: anchor.minX - CandidateView.Metrics.textLeadingInset, y: anchor.minY - gap - size.height)
        if origin.y < visible.minY { origin.y = anchor.maxY + gap }
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
        return NSRect(origin: origin, size: size)
    }
}

private final class NonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Draws the rows of candidates. Layout is computed once per model change and reused for hit testing.
final class CandidateView: NSView {
    enum Metrics {
        static let fontSize: CGFloat = 16
        static let labelFontSize: CGFloat = 12
        static let outerPadding: CGFloat = 5
        static let cellHorizontalInset: CGFloat = 7
        static let cellVerticalInset: CGFloat = 4
        static let labelGap: CGFloat = 4
        static let cellSpacing: CGFloat = 2
        static let rowSpacing: CGFloat = 2
        static let highlightRadius: CGFloat = 7
        /// Concentric with the highlight so corners nest evenly.
        static let panelCornerRadius: CGFloat = highlightRadius + outerPadding
        static let chevronWidth: CGFloat = 26
        static let textLeadingInset: CGFloat = outerPadding + cellHorizontalInset
    }

    var model: CandidateWindow? { didSet { layoutCells() } }
    var onSelect: ((Int, Int) -> Void)?
    var onToggleExpansion: (() -> Void)?
    var onScroll: ((Int) -> Void)?
    private var scrollAccumulator: CGFloat = 0

    private struct Cell {
        var row: Int
        var column: Int
        var frame: NSRect
        var label: NSAttributedString
        var word: NSAttributedString
        var highlighted: Bool
    }

    private var cells: [Cell] = []
    private var chevronFrame = NSRect.zero
    private var contentSize = NSSize.zero

    private let wordFont = NSFont.systemFont(ofSize: Metrics.fontSize)
    private let labelFont = NSFont.monospacedDigitSystemFont(ofSize: Metrics.labelFontSize, weight: .regular)

    override var isFlipped: Bool { true }
    override var fittingSize: NSSize { contentSize }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var cellHeight: CGFloat {
        ceil(wordFont.ascender - wordFont.descender + wordFont.leading) + Metrics.cellVerticalInset * 2
    }

    private func layoutCells() {
        cells = []
        guard let model else { contentSize = .zero; return }
        let height = cellHeight
        let labelWidth = ceil(NSAttributedString(string: "8", attributes: [.font: labelFont]).size().width)

        // Expanded rows share column widths so the grid lines up; a single row uses natural widths.
        var columnWidths: [CGFloat] = []
        var measured: [[(NSAttributedString, NSAttributedString, CGFloat)]] = []
        for (r, row) in model.rows.enumerated() {
            let isCurrent = r == model.highlightedRow
            var measuredRow: [(NSAttributedString, NSAttributedString, CGFloat)] = []
            for (c, word) in row.enumerated() {
                let showLabel = !model.isExpanded || isCurrent
                let label = NSAttributedString(string: showLabel ? "\(c + 1)" : "", attributes: [.font: labelFont])
                let text = NSAttributedString(string: word, attributes: [.font: wordFont])
                let width = Metrics.cellHorizontalInset * 2 + labelWidth + Metrics.labelGap + ceil(text.size().width)
                measuredRow.append((label, text, width))
                if columnWidths.count <= c { columnWidths.append(0) }
                columnWidths[c] = max(columnWidths[c], width)
            }
            measured.append(measuredRow)
        }

        var maxX: CGFloat = 0
        var y = Metrics.outerPadding
        for (r, row) in measured.enumerated() {
            var x = Metrics.outerPadding
            for (c, entry) in row.enumerated() {
                let width = model.isExpanded ? columnWidths[c] : entry.2
                let highlighted = r == model.highlightedRow && c == model.highlightedColumn
                cells.append(Cell(row: r, column: c, frame: NSRect(x: x, y: y, width: width, height: height),
                                  label: entry.0, word: entry.1, highlighted: highlighted))
                x += width + Metrics.cellSpacing
            }
            maxX = max(maxX, x - Metrics.cellSpacing)
            y += height + Metrics.rowSpacing
        }
        let gridHeight = y - Metrics.rowSpacing
        chevronFrame = NSRect(x: maxX + Metrics.cellSpacing, y: Metrics.outerPadding, width: Metrics.chevronWidth, height: height)
        contentSize = NSSize(width: chevronFrame.maxX + Metrics.outerPadding, height: gridHeight + Metrics.outerPadding)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let model else { return }
        let labelOffset = wordFont.ascender - labelFont.ascender
        let accent = NSColor.controlAccentColor
        for cell in cells {
            let wordColor: NSColor
            let labelColor: NSColor
            if cell.highlighted {
                accent.setFill()
                NSBezierPath(roundedRect: cell.frame, xRadius: Metrics.highlightRadius, yRadius: Metrics.highlightRadius).fill()
                wordColor = .white
                labelColor = NSColor.white.withAlphaComponent(0.8)
            } else {
                wordColor = .labelColor
                labelColor = .secondaryLabelColor
            }
            let textY = cell.frame.minY + Metrics.cellVerticalInset
            var x = cell.frame.minX + Metrics.cellHorizontalInset
            if cell.label.length > 0 {
                recolored(cell.label, labelColor).draw(at: NSPoint(x: x, y: textY + labelOffset))
            }
            x += ceil(NSAttributedString(string: "8", attributes: [.font: labelFont]).size().width) + Metrics.labelGap
            recolored(cell.word, wordColor).draw(at: NSPoint(x: x, y: textY))
        }
        drawChevron(expanded: model.isExpanded)
    }

    private func drawChevron(expanded: Bool) {
        let divider = NSRect(x: chevronFrame.minX, y: chevronFrame.minY + 5, width: 1, height: chevronFrame.height - 10)
        NSColor.separatorColor.setFill()
        divider.fill()
        let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
            .applying(.init(hierarchicalColor: .secondaryLabelColor))
        guard let image = NSImage(systemSymbolName: expanded ? "chevron.up" : "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return }
        let size = image.size
        let rect = NSRect(x: chevronFrame.midX - size.width / 2 + 0.5, y: chevronFrame.midY - size.height / 2, width: size.width, height: size.height)
        image.draw(in: rect)
    }

    private func recolored(_ string: NSAttributedString, _ color: NSColor) -> NSAttributedString {
        let copy = NSMutableAttributedString(attributedString: string)
        copy.addAttribute(.foregroundColor, value: color, range: NSRange(location: 0, length: copy.length))
        return copy
    }

    override func scrollWheel(with event: NSEvent) {
        // Trackpads deliver many small deltas; step one row per notch-sized movement.
        if event.phase == .began { scrollAccumulator = 0 }
        scrollAccumulator += event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 24 : event.scrollingDeltaY
        while abs(scrollAccumulator) >= 1 {
            let direction: CGFloat = scrollAccumulator > 0 ? -1 : 1
            onScroll?(Int(direction))
            scrollAccumulator += direction
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if chevronFrame.insetBy(dx: 0, dy: -Metrics.outerPadding).contains(point) {
            onToggleExpansion?()
        } else if let cell = cells.first(where: { $0.frame.contains(point) }) {
            onSelect?(cell.row, cell.column)
        }
    }
}

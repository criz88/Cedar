import AppKit
import YuanpinCore

/// `Yuanpin --snapshot <dir>` renders the candidate view for sample models in light and dark
/// appearance, so visual changes can be reviewed without typing into a real client.
enum Snapshot {
    static func render(into directory: URL) throws {
        let words = ["你好", "拟好", "你还", "泥蚶", "你", "呢", "拟", "尼", "倪"]
        let collapsed = CandidateWindow(rows: [words], firstRow: 0, highlightedRow: 0, highlightedColumn: 0,
                                        isExpanded: false, canPageUp: false, canPageDown: true)
        let grid = (0..<InputSession.expandedRowCount).map { r in words.map { r == 0 ? $0 : $0 + String(repeating: "啊", count: (r + $0.count) % 3) } }
        let expanded = CandidateWindow(rows: grid, firstRow: 0, highlightedRow: 1, highlightedColumn: 2,
                                       isExpanded: true, canPageUp: true, canPageDown: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (name, model) in [("collapsed", collapsed), ("expanded", expanded)] {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let view = CandidateView()
                view.model = model
                view.frame = NSRect(origin: .zero, size: view.fittingSize)
                let container = NSVisualEffectView(frame: view.frame.insetBy(dx: -20, dy: -20))
                container.material = .popover
                container.state = .active
                container.blendingMode = .withinWindow
                container.appearance = NSAppearance(named: appearance)
                view.frame.origin = NSPoint(x: 20, y: 20)
                container.addSubview(view)
                let rep = container.bitmapImageRepForCachingDisplay(in: container.bounds)!
                container.cacheDisplay(in: container.bounds, to: rep)
                let suffix = appearance == .aqua ? "light" : "dark"
                try rep.representation(using: .png, properties: [:])!
                    .write(to: directory.appendingPathComponent("\(name)-\(suffix).png"))
            }
        }
    }
}

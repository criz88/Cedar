import AppKit
import InputMethodKit
import YuanpinCore

/// `Yuanpin --candidate-smoke` drives the real `CandidateWindow` against this macOS's
/// InputMethodKit without a text client: show, move, expand, collapse, pick, replace the list.
/// Run it after OS updates; it exits non-zero if the private API moved or behaves differently.
enum CandidateSmokeTest {
    private final class Recorder: CandidateWindowDelegate {
        var highlighted: [Int] = []
        var selected: [Int] = []
        func candidateWindow(didHighlight index: Int) { highlighted.append(index) }
        func candidateWindow(didSelect index: Int) { selected.append(index) }
        func candidateWindow(didSelectSortingMode mode: SortingMode) {}
    }

    static func run() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        guard let server = IMKServer(name: "app.yuanpin.smoke_\(getpid())", bundleIdentifier: "app.yuanpin.smoke"),
              let window = CandidateWindow.shared(server: server) else {
            print("FAIL: system candidate window API unavailable")
            exit(1)
        }
        let recorder = Recorder()
        window.delegate = recorder
        let words = (0..<60).map { "候选\($0)" }
        var failures: [String] = []
        func check(_ ok: Bool, _ what: String) {
            print(ok ? "ok  " : "FAIL", what)
            if !ok { failures.append(what) }
        }
        var panel: NSWindow? { NSApp.windows.first { $0.isVisible && $0.className == "IMKUIPanel" } }
        func view(_ name: String, in root: NSView?) -> NSView? {
            guard let root else { return nil }
            if root.className == name { return root }
            return root.subviews.lazy.compactMap { view(name, in: $0) }.first
        }
        /// Top edge of the first candidate line in screen coordinates.
        func firstLineTop() -> CGFloat? {
            guard let panel, let line = view("IMKUICandidateBarView", in: panel.contentView) else { return nil }
            return panel.convertToScreen(line.convert(line.bounds, to: nil)).maxY
        }
        var samples: [(window: NSRect, line: CGFloat)] = []
        /// Records the panel frame and first line on every display frame while IMK animates.
        func sample() {
            samples = []
            let timer = Timer(timeInterval: 1.0 / 240, repeats: true) { _ in
                guard let panel, let line = firstLineTop() else { return }
                if samples.last.map({ $0.window != panel.frame || $0.line != line }) ?? true { samples.append((panel.frame, line)) }
            }
            RunLoop.main.add(timer, forMode: .common)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.38) { timer.invalidate() }
        }
        func lineStayed(at top: CGFloat) -> Bool {
            print("     frames:", samples.map { "win \(Int($0.window.minY))-\(Int($0.window.maxY)) line \(Int($0.line))" }.joined(separator: " | "))
            // The first sample can predate IMK applying the pinned position.
            return samples.count > 3 && samples.dropFirst().allSatisfy { abs($0.window.maxY - top) <= 1 && abs($0.line - top) <= 1 }
        }
        let steps: [(String, () -> Void, () -> Void)] = [
            ("show", { window.show(CandidateList(id: 1, groups: [CandidateGroup(title: nil, items: words.map { CandidateItem(text: $0, engineIndex: nil) })]), inlineText: "hou xuan", client: nil) },
             { check(recorder.highlighted.last == 0, "first candidate highlighted on show") }),
            ("right", { window.perform(.right, caret: .zero) }, { check(recorder.highlighted.last == 1, "Right moves to the second candidate") }),
            ("down", { window.perform(.lineDown, caret: .zero) }, { check(window.isExpanded, "Down expands the window") }),
            ("down", { window.perform(.lineDown, caret: .zero) }, { check((recorder.highlighted.last ?? 0) > 1, "Down moves to the next line") }),
            ("up", { window.perform(.lineUp, caret: .zero) }, {}),
            ("up", { window.perform(.lineUp, caret: .zero) }, { check(!window.isExpanded, "Up on the first line collapses") }),
            ("number", { window.perform(.number(2), caret: .zero) }, { check(!recorder.selected.isEmpty, "number key picks a candidate") }),
            ("replace", { window.show(CandidateList(id: 2, groups: [CandidateGroup(title: nil, items: words.reversed().map { CandidateItem(text: $0, engineIndex: nil) })]), inlineText: "x", client: nil) },
             { check(recorder.highlighted.last == 0, "new list highlights its first candidate") }),
            // Without a text client IMK parks the window at the screen bottom; pinning moves it up first.
            ("pin", { window.pin(topLeft: NSPoint(x: 300, y: 800)); window.perform(.lineDown, caret: .zero) }, {}),
            ("pin", { window.perform(.lineUp, caret: .zero) }, {}),
            ("pinned expand", { window.perform(.lineDown, caret: .zero); sample() },
             { check(lineStayed(at: 800), "growing downward keeps the first line in place") }),
            ("sorting bar", {}, {
                let bar = view("IMKUICandidateSortingBarView", in: panel?.contentView)
                let inside = bar.map { panel!.contentView!.bounds.contains($0.frame) } ?? false
                check(inside, "sorting bar lies fully inside the expanded window")
            }),
            ("pinned collapse", { window.perform(.lineUp, caret: .zero); sample() },
             { check(lineStayed(at: 800), "shrinking back keeps the first line in place") }),
            ("grouped", {
                let groups = [CandidateGroup(title: "人", items: [CandidateItem(text: "你", engineIndex: 0)]),
                              CandidateGroup(title: "女", items: [CandidateItem(text: "妮", engineIndex: 1), CandidateItem(text: "奶", engineIndex: 2)])]
                window.show(CandidateList(id: 3, mode: .radical, groups: groups), inlineText: "ni", client: nil)
            }, { check(recorder.highlighted.last == 0, "grouped list shows and highlights") }),
            ("hide", { window.hide() }, {}),
        ]
        func step(_ i: Int) {
            guard i < steps.count else {
                print(failures.isEmpty ? "PASS" : "FAILED: \(failures.count)")
                exit(failures.isEmpty ? 0 : 1)
            }
            steps[i].1()
            // Let IMK finish its animations before checking.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                print("  [\(steps[i].0)]", window.debugState); steps[i].2()
                step(i + 1)
            }
        }
        DispatchQueue.main.async { step(0) }
        app.run()
        exit(1)
    }
}

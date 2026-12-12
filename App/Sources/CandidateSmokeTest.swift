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
        /// Prints the panel frames IMK animates through, to compare against the system Pinyin.
        func sampleFrames(_ label: String) {
            var frames: [NSRect] = []
            let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { _ in
                if let panel = NSApp.windows.first(where: { $0.isVisible && $0.className == "IMKUIPanel" }),
                   frames.last != panel.frame { frames.append(panel.frame) }
            }
            RunLoop.main.add(timer, forMode: .common)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                timer.invalidate()
                print("     \(label): \(frames.count) frames", frames.map { "\(Int($0.minY)),\(Int($0.height))" }.joined(separator: " "))
            }
        }
        let steps: [(String, () -> Void, () -> Void)] = [
            ("show", { window.show(CandidateList(id: 1, words: words), inlineText: "hou xuan", client: nil) },
             { check(recorder.highlighted.last == 0, "first candidate highlighted on show") }),
            ("right", { window.perform(.right) }, { check(recorder.highlighted.last == 1, "Right moves to the second candidate") }),
            ("down", { window.perform(.lineDown); sampleFrames("expand") }, { check(window.isExpanded, "Down expands the window") }),
            ("down", { window.perform(.lineDown) }, { check((recorder.highlighted.last ?? 0) > 1, "Down moves to the next line") }),
            ("up", { window.perform(.lineUp) }, {}),
            ("up", { window.perform(.lineUp); sampleFrames("collapse") }, { check(!window.isExpanded, "Up on the first line collapses") }),
            ("number", { window.perform(.number(2)) }, { check(!recorder.selected.isEmpty, "number key picks a candidate") }),
            ("replace", { window.show(CandidateList(id: 2, words: Array(words.reversed())), inlineText: "x", client: nil) },
             { check(recorder.highlighted.last == 0, "new list highlights its first candidate") }),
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

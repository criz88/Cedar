import AppKit
import InputMethodKit
import ScreenCaptureKit
import YuanpinCore

/// `Yuanpin --candidate-smoke` drives the real `CandidateWindow` against this macOS's
/// InputMethodKit, with a stand-in text client: show, move, expand, collapse, pick, replace the
/// list, group. With Screen Recording permission it also films the expand/collapse animation and
/// checks that the first line never moves on screen. Exits non-zero on any failure.
enum CandidateSmokeTest {
    private final class Recorder: CandidateWindowDelegate {
        var highlighted: [Int] = []
        var selected: [Int] = []
        func candidateWindow(didHighlight index: Int) { highlighted.append(index) }
        func candidateWindow(didSelect index: Int) { selected.append(index) }
        func candidateWindow(didSelectSortingMode mode: SortingMode) {}
    }

    /// A text field whose marked text sits on a fixed line in the upper half of the main screen,
    /// so IMK places the candidate window below it.
    private final class FakeClient: NSObject, IMKTextInput {
        let line: NSRect = {
            let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            return NSRect(x: screen.minX + 300, y: screen.maxY - 220, width: 2, height: 18)
        }()
        func insertText(_ string: Any!, replacementRange: NSRange) {}
        func setMarkedText(_ string: Any!, selectionRange: NSRange, replacementRange: NSRange) {}
        func selectedRange() -> NSRange { NSRange(location: 6, length: 0) }
        func markedRange() -> NSRange { NSRange(location: 0, length: 6) }
        func attributedSubstring(from range: NSRange) -> NSAttributedString! { NSAttributedString(string: "ni hao") }
        func length() -> Int { 6 }
        func characterIndex(for point: NSPoint, tracking mappingMode: IMKLocationToOffsetMappingMode,
                            inMarkedRange: UnsafeMutablePointer<ObjCBool>!) -> Int { 0 }
        func attributes(forCharacterIndex index: Int, lineHeightRectangle lineRect: UnsafeMutablePointer<NSRect>!) -> [AnyHashable: Any]! {
            lineRect?.pointee = line.offsetBy(dx: CGFloat(index) * 9, dy: 0)
            return [NSAttributedString.Key.font: NSFont.systemFont(ofSize: 14)]
        }
        func validAttributesForMarkedText() -> [Any]! { [] }
        func overrideKeyboard(withKeyboardNamed keyboardUniqueName: String!) {}
        func selectMode(_ modeIdentifier: String!) {}
        func supportsUnicode() -> Bool { true }
        func bundleIdentifier() -> String! { "app.yuanpin.smoke.client" }
        func windowLevel() -> CGWindowLevel { 0 }
        func supportsProperty(_ property: TSMDocumentPropertyTag) -> Bool { false }
        func uniqueClientIdentifierString() -> String! { "smoke" }
        func string(from range: NSRange, actualRange: NSRangePointer!) -> String! { "ni hao" }
        func firstRect(forCharacterRange aRange: NSRange, actualRange: NSRangePointer!) -> NSRect { line }
    }

    /// Makes IMK position the window against `client`, as if it were the focused text field.
    private static func install(_ client: FakeClient) {
        let block: @convention(block) (AnyObject) -> AnyObject = { _ in client }
        for name in ["IMKServer", "_IMKServerLegacy", "_IMKServerModern"] {
            if let cls = NSClassFromString(name), let method = class_getInstanceMethod(cls, NSSelectorFromString("_currentClient")) {
                method_setImplementation(method, imp_implementationWithBlock(block))
            }
        }
    }

    static func run() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let client = FakeClient()
        install(client)
        guard let server = IMKServer(name: "app.yuanpin.smoke_\(getpid())", bundleIdentifier: "app.yuanpin.smoke"),
              let window = CandidateWindow.shared(server: server) else {
            print("FAIL: system candidate window API unavailable")
            exit(1)
        }
        let recorder = Recorder()
        window.delegate = recorder
        let words = (0..<60).map { "候选\($0)" }
        func list(_ id: UInt64, _ words: [String]) -> CandidateList {
            CandidateList(id: id, groups: [CandidateGroup(title: nil, items: words.map { CandidateItem(text: $0, engineIndex: nil) })])
        }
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
        let film = AnimationFilm()

        let steps: [(String, () -> Void, () -> Void)] = [
            ("show", { window.show(list(1, words), inlineText: "hou xuan", client: client) }, {
                check(recorder.highlighted.last == 0, "first candidate highlighted on show")
                check(panel.map { $0.frame.maxY <= client.line.minY + 1 } ?? false, "window sits below the text")
            }),
            ("film", { if let panel { film.start(around: panel.frame) } }, {}),
            ("expand", { film.mark(); window.perform(.lineDown) }, {
                check(window.isExpanded, "Down expands the window")
                film.check("expanding keeps the first line still", check)
            }),
            ("sorting bar", {}, {
                let bar = view("IMKUICandidateSortingBarView", in: panel?.contentView)
                check(bar.map { panel!.contentView!.bounds.contains($0.frame) } ?? false, "sorting bar lies inside the expanded window")
            }),
            ("right", { window.perform(.right) }, { check(recorder.highlighted.last == 1, "Right moves to the second candidate") }),
            ("down", { window.perform(.lineDown) }, { check((recorder.highlighted.last ?? 0) > 1, "Down moves to the next line") }),
            ("up", { window.perform(.lineUp) }, {}),
            ("first", { window.perform(.left) }, {}),
            ("collapse", { film.mark(); window.perform(.lineUp) }, {
                check(!window.isExpanded, "Up on the first line collapses")
                film.check("collapsing keeps the first line still", check)
                film.stop()
            }),
            ("number", { window.perform(.number(2)) }, { check(!recorder.selected.isEmpty, "number key picks a candidate") }),
            ("replace", { window.show(list(2, words.reversed()), inlineText: "x", client: client) },
             { check(recorder.highlighted.last == 0, "new list highlights its first candidate") }),
            ("grouped", {
                let groups = [CandidateGroup(title: "人", items: [CandidateItem(text: "你", engineIndex: 0)]),
                              CandidateGroup(title: "女", items: [CandidateItem(text: "妮", engineIndex: 1), CandidateItem(text: "奶", engineIndex: 2)])]
                window.show(CandidateList(id: 3, mode: .radical, groups: groups), inlineText: "ni", client: client)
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
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                steps[i].2()
                step(i + 1)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { step(0) }
        app.run()
        exit(1)
    }
}

/// Films this process's windows at display rate and tracks the top edge of the highlighted
/// (accent-coloured) candidate on every frame actually composited, which is where a sliding first
/// line shows up even when view frames look right.
private final class AnimationFilm: NSObject, SCStreamOutput {
    private var stream: SCStream?
    private var tops: [CGFloat?] = []
    private var markIndex = 0
    private var available = false
    private let lock = NSLock()
    private var scale: CGFloat = 2
    private let accent: (r: Int, g: Int, b: Int) = {
        let c = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        return (Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }()

    func start(around frame: NSRect) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(frame) }),
              let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return }
        // ScreenCaptureKit regions are in points from the display's top-left corner.
        let region = CGRect(x: frame.minX - screen.frame.minX - 10, y: screen.frame.maxY - frame.maxY - 10, width: 420, height: 280)
        scale = screen.backingScaleFactor
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let display = content.displays.first(where: { $0.displayID == displayID }),
                      let me = content.applications.first(where: { $0.processID == getpid() }) else { return }
                let config = SCStreamConfiguration()
                config.sourceRect = region
                config.width = Int(region.width * scale)
                config.height = Int(region.height * scale)
                config.minimumFrameInterval = CMTime(value: 1, timescale: 120)
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.showsCursor = false
                config.colorSpaceName = CGColorSpace.sRGB
                let stream = SCStream(filter: SCContentFilter(display: display, including: [me], exceptingWindows: []),
                                      configuration: config, delegate: nil)
                try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: DispatchQueue(label: "film"))
                try await stream.startCapture()
                self.stream = stream
                available = true
            } catch {
                print("skip animation film (needs Screen Recording permission): \(error.localizedDescription)")
            }
        }
    }

    func stop() {
        stream?.stopCapture { _ in }
        stream = nil
    }

    func mark() {
        lock.lock(); markIndex = tops.count; lock.unlock()
    }

    func check(_ what: String, _ check: (Bool, String) -> Void) {
        guard available else { return }
        lock.lock()
        let reference = tops[..<markIndex].last { $0 != nil } ?? nil
        let filmed = tops[markIndex...].compactMap { $0 }
        lock.unlock()
        guard let reference, filmed.count > 10 else {
            return check(false, "\(what) (filmed \(tops.count) frames, \(filmed.count) with a highlight; accent \(accent))")
        }
        let worst = filmed.map { abs($0 - reference) }.max() ?? 0
        check(worst <= 1, "\(what) (worst \(String(format: "%.0f", worst))pt over \(filmed.count) frames)")
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let pixels = CMSampleBufferGetImageBuffer(buffer) else { return }
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to: UInt8.self) else { return }
        let width = CVPixelBufferGetWidth(pixels), height = CVPixelBufferGetHeight(pixels)
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        var top: Int?
        for y in 0..<height where top == nil {
            let row = base + y * stride
            var hits = 0
            for x in Swift.stride(from: 0, to: min(width, Int(140 * scale)), by: 2) {
                let b = Int(row[x * 4]), g = Int(row[x * 4 + 1]), r = Int(row[x * 4 + 2])
                if abs(r - accent.r) < 50, abs(g - accent.g) < 50, abs(b - accent.b) < 50 { hits += 1 }
            }
            if hits > 6 { top = y }
        }
        lock.lock(); tops.append(top.map { CGFloat($0) / scale }); lock.unlock()
    }
}

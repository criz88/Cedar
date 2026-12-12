// Interactive probe for engine behaviour: feeds a script of keys and prints state after each step.
// Usage: swift run yuanpin-probe "nihao" "<space>" "<punct:,>" ...
import Foundation
import YuanpinCore

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("yuanpin-probe")
let paths = Engine.Paths(
    resources: root.appendingPathComponent("Vendor/data"),
    userData: tmp.appendingPathComponent("user"),
    cache: tmp.appendingPathComponent("cache")
)

do {
    let engine = try Engine(paths: paths, contentID: "probe", options: EngineOptions.make(Preferences()))
    print("engine", Engine.version)
    for token in CommandLine.arguments.dropFirst() {
        var r: Engine.Result?
        switch token {
        case "<space>": let s = engine.state(); r = engine.select(0, revision: s.revision)
        case "<enter>": r = engine.command(.commitRaw)
        case "<bs>": r = engine.command(.backspace)
        case "<esc>": r = engine.command(.cancel)
        case "<left>": r = engine.command(.moveLeft)
        case "<expand>": print("grew", engine.expandCandidates())
        case let t where t.hasPrefix("<punct:"): r = engine.keyPunct(t.utf8.dropFirst(7).first!)
        case let t where t.hasPrefix("<sel:"): r = engine.select(Int(t.dropFirst(5).dropLast())!, revision: engine.state().revision)
        case let t where t.hasPrefix("<shift:"): r = engine.keyChar(t.utf8.dropFirst(7).first!, shiftOnly: true)
        default:
            for b in token.utf8 { r = engine.keyChar(b) }
        }
        let s = engine.state()
        let cands = (0..<min(s.candidateCount, 9)).compactMap { engine.candidate($0, revision: s.revision)?.word }
        print("\(token) -> handled=\(r?.handled ?? false) commit=\(r?.commit.map { "\"\($0)\"" } ?? "nil")")
        print("   preedit=\"\(s.preedit)\" editing=\"\(s.editingText)\" caret=\(s.caretByte) conv=\"\(s.conversion)\" sym=\"\(s.spellingSymbols)\" count=\(s.candidateCount) pred=\(s.isPrediction)")
        print("   \(cands.joined(separator: " "))")
    }
} catch {
    print("error:", error)
    exit(1)
}

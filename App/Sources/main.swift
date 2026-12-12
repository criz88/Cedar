import AppKit
import InputMethodKit

let connectionName = Bundle.main.object(forInfoDictionaryKey: "InputMethodConnectionName") as! String

if CommandLine.arguments.contains("--version") {
    print(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "")
    exit(0)
}

if CommandLine.arguments.contains("--candidate-smoke") {
    CandidateSmokeTest.run()
}

let app = NSApplication.shared

// `Yuanpin --settings` opens just the settings window, for working on it without switching input source.
if let flag = CommandLine.arguments.firstIndex(of: "--settings") {
    app.setActivationPolicy(.regular)
    let pane = CommandLine.arguments.dropFirst(flag + 1).first.flatMap { Int($0) }
    DispatchQueue.main.async { SettingsWindowController.shared.show(pane: pane) }
    // `--settings-tour` walks through every pane once a second, for watching the resize animation;
    // `--settings-tour fuzzy` instead turns fuzzy pinyin on and off again on its pane.
    if let tour = CommandLine.arguments.firstIndex(of: "--settings-tour") {
        let fuzzy = CommandLine.arguments.dropFirst(tour + 1).first == "fuzzy"
        let original = EngineHost.shared.preferences.fuzzyPinyinEnabled
        let steps: [() -> Void] = fuzzy
            ? [{ SettingsWindowController.shared.show(pane: 2) },
               { EngineHost.shared.preferences.fuzzyPinyinEnabled = !original },
               { EngineHost.shared.preferences.fuzzyPinyinEnabled = original }]
            : [1, 2, 3, 4, 0].map { pane in { SettingsWindowController.shared.show(pane: pane) } }
        for (index, step) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 + Double(index), execute: step)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5 + Double(steps.count)) { exit(0) }
    }
    app.run()
    exit(0)
}
let delegate = AppDelegate()
app.delegate = delegate

guard let server = IMKServer(name: connectionName, bundleIdentifier: Bundle.main.bundleIdentifier) else {
    NSLog("Yuanpin: failed to create IMKServer \(connectionName)")
    exit(1)
}
withExtendedLifetime(server) {
    app.run()
}

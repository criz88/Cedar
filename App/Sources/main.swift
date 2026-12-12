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

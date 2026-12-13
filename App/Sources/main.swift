import AppKit
import Carbon
import InputMethodKit

let connectionName = Bundle.main.object(forInfoDictionaryKey: "InputMethodConnectionName") as! String

if CommandLine.arguments.contains("--version") {
    print(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "")
    exit(0)
}

if CommandLine.arguments.contains("--prepare") {
    do {
        try EngineHost.shared.prepare()
        exit(0)
    } catch {
        fputs("prepare failed: \(error)\n", stderr)
        exit(1)
    }
}

// `Yuanpin --register` makes the input sources known to macOS (the installer runs it). It does not
// enable them: like Apple's input methods, users add Simplified or Traditional in System Settings.
if CommandLine.arguments.contains("--register") {
    let status = TISRegisterInputSource(Bundle.main.bundleURL as CFURL)
    print(status == noErr ? "registered" : "register failed: \(status)")
    exit(status == noErr ? 0 : 1)
}

if CommandLine.arguments.contains("--candidate-smoke") {
    CandidateSmokeTest.run()
}

let app = NSApplication.shared

// `Yuanpin --settings [section]` is the Settings app: a separate process of this bundle, so its
// text fields can be typed in with Yuanpin itself. The input menu launches it.
if let flag = CommandLine.arguments.firstIndex(of: "--settings") {
    let section = CommandLine.arguments.dropFirst(flag + 1).first.flatMap { Int($0) }
    let settingsDelegate = SettingsAppDelegate()
    app.delegate = settingsDelegate
    DispatchQueue.main.async { SettingsWindowController.shared.show(section: section) }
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

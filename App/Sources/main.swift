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
let delegate = AppDelegate()
app.delegate = delegate

guard let server = IMKServer(name: connectionName, bundleIdentifier: Bundle.main.bundleIdentifier) else {
    NSLog("Yuanpin: failed to create IMKServer \(connectionName)")
    exit(1)
}
withExtendedLifetime(server) {
    app.run()
}

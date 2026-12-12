import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        EngineHost.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        EngineHost.shared.shutdown()
    }
}

import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        EngineHost.shared.start()
        UpdateManager.shared.startBackgroundChecks()
    }

    func applicationWillTerminate(_ notification: Notification) {
        EngineHost.shared.shutdown()
    }
}

/// The Settings process: quits with its window, comes back when its Dock icon is clicked.
final class SettingsAppDelegate: NSObject, NSApplicationDelegate {
    private let initialSection: Int?
    private var showObserver: NSObjectProtocol?

    init(initialSection: Int? = nil) {
        self.initialSection = initialSection
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        SettingsLauncher.startInputMethodIfNeeded()
        SettingsWindowController.shared.show(section: initialSection)
        UpdateManager.shared.checkOnSettingsOpen()
        showObserver = DistributedNotificationCenter.default().addObserver(
            forName: SettingsLauncher.showNotification, object: nil, queue: .main
        ) { _ in
            SettingsWindowController.shared.show()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return true
    }
}

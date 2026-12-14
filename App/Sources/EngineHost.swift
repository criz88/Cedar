import AppKit
import OSLog
import CedarCore

let log = Logger(subsystem: EngineHost.bundleID, category: "ime")

extension Notification.Name {
    static let preferencesDidChange = Notification.Name("\(EngineHost.bundleID).preferencesDidChange")
}

/// Owns the persisted preferences and, in the input method process, the engine session shared
/// by every client.
///
/// Settings runs as a second process of the same app (so typing in its fields can use Cedar
/// itself). Both share the preferences domain and talk through distributed notifications:
/// preference changes are announced both ways, and a dictionary edit that finds the data busy
/// asks the input method to release its sessions for the moment.
final class EngineHost {
    static let bundleID = Bundle.main.bundleIdentifier ?? InputMode.bundleID
    static let isDev = bundleID != InputMode.bundleID
    static let shared = EngineHost()

    private enum Signal: String, CaseIterable {
        /// Preferences were saved by the other process.
        case preferences
        /// Settings needs the dictionary to itself; the input method closes its sessions…
        case release
        /// …and says so.
        case released
        /// The dictionary changed or is free again: reopen sessions (and reload quick phrases).
        case reload

        var name: Notification.Name { Notification.Name("\(EngineHost.bundleID).\(rawValue)") }
    }

    private static let preferencesKey = "preferences"
    private(set) var session: InputSession?
    private lazy var tables: SortingTables? = {
        guard let directory = Bundle.main.resourceURL?.appendingPathComponent("Tables") else { return nil }
        do { return try SortingTables(directory: directory) } catch {
            log.error("sorting tables failed to load: \(String(describing: error), privacy: .public)")
            return nil
        }
    }()

    let paths: Engine.Paths
    let contentID: String
    private lazy var converter = Bundle.main.resourceURL.map { ChineseConverter(directory: $0.appendingPathComponent("OpenCC")) }

    /// The input source the user picked: it sets the engine scheme, and Traditional pinyin and
    /// shuangpin convert what is shown and committed. The session is shared, so this is too (only
    /// one input source is active at a time anyway).
    var mode: InputMode = .pinyinSimplified {
        didSet { if mode != oldValue { applyMode() } }
    }
    /// True in the input method process once IMK activates it; Settings never opens sessions.
    private var servesInput = false
    private var applyingRemoteChange = false
    private var releaseAcknowledged = false
    private var reacquireTimer: Timer?
    private let sender = String(getpid())

    var preferences: Preferences {
        didSet {
            guard preferences != oldValue else { return }
            if !applyingRemoteChange {
                if let data = try? JSONEncoder().encode(preferences) {
                    UserDefaults.standard.set(data, forKey: Self.preferencesKey)
                }
                post(.preferences)
            }
            if servesInput { rebuild() }
            NotificationCenter.default.post(name: .preferencesDidChange, object: self)
        }
    }

    private init() {
        preferences = Self.savedPreferences()
        let fm = FileManager.default
        let dictionary = Bundle.main.resourceURL!.appendingPathComponent("Dictionary")
        contentID = (try? String(contentsOf: dictionary.appendingPathComponent("content-id"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "default"
        paths = Engine.Paths(
            resources: dictionary,
            userData: fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent(Self.isDev ? "Cedar-Dev" : "Cedar"),
            cache: fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(Self.bundleID)
        )
        for signal in Signal.allCases {
            DistributedNotificationCenter.default().addObserver(forName: signal.name, object: nil, queue: .main) { [weak self] note in
                guard let self, note.object as? String != self.sender else { return }
                self.received(signal)
            }
        }
    }

    private static func savedPreferences() -> Preferences {
        UserDefaults.standard.data(forKey: preferencesKey)
            .flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) } ?? Preferences()
    }

    func start() {
        servesInput = true
        if session == nil { rebuild() }
    }

    func prepare() throws {
        try Engine.prepare(paths: paths, contentID: contentID)
    }

    func shutdown() {
        session = nil
    }

    // MARK: Cross-process signals

    private func post(_ signal: Signal) {
        DistributedNotificationCenter.default().postNotificationName(signal.name, object: sender, userInfo: nil, deliverImmediately: true)
    }

    private func received(_ signal: Signal) {
        switch signal {
        case .preferences:
            applyingRemoteChange = true
            preferences = Self.savedPreferences()
            applyingRemoteChange = false
        case .release:
            guard servesInput else { return }
            session = nil
            Engine.flushLearning()
            post(.released)
            // If Settings never says it is done (it quit mid-edit), take the data back anyway.
            reacquireTimer?.invalidate()
            reacquireTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in self?.rebuild() }
        case .released:
            releaseAcknowledged = true
        case .reload:
            guard servesInput else { return }
            rebuild()
        }
    }

    // MARK: Personal dictionary

    func userWords() throws -> [Engine.UserWord] {
        try Engine.userWords(paths: paths, contentID: contentID)
    }

    func edit(_ edits: [Engine.Edit]) throws {
        try maintain { try Engine.edit(edits, paths: paths, contentID: contentID) }
    }

    func resetLearning() throws {
        try maintain { try Engine.resetLearning(paths: paths, contentID: contentID) }
    }

    /// Dictionary maintenance needs the data to itself. In the input method process the sessions
    /// close around it; from Settings, a busy answer asks the input method to let go first.
    private func maintain(_ body: () throws -> Void) throws {
        if servesInput {
            session = nil
            Engine.flushLearning()
            defer { rebuild() }
            return try body()
        }
        defer { post(.reload) }
        do {
            try body()
        } catch let failure as Engine.Failure where failure.isBusy {
            releaseAcknowledged = false
            post(.release)
            let deadline = Date().addingTimeInterval(2)
            while !releaseAcknowledged, Date() < deadline {
                RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
            }
            try body()
        }
    }

    private func rebuild() {
        reacquireTimer?.invalidate()
        session = nil
        do {
            let start = Date()
            let engine = try Engine(paths: paths, contentID: contentID, options: EngineOptions.make(preferences, scheme: mode.scheme))
            let session = InputSession(engine: engine, preferences: preferences, scheme: mode.scheme)
            session.tables = tables
            session.chaizi = try? ChaiziLookup(paths: paths, contentID: contentID)
            session.quickPhrases = quickPhrases()
            session.converter = converter
            self.session = session
            applyMode()
            log.info("engine \(Engine.version, privacy: .public) ready in \(Date().timeIntervalSince(start), privacy: .public)s")
        } catch {
            log.error("engine failed to start: \(String(describing: error), privacy: .public)")
        }
    }

    private func applyMode() {
        guard let session else { return }
        do { try session.switchScheme(mode.scheme) } catch {
            log.error("switching to \(self.mode.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        }
        session.traditional = mode.needsConversion ? InputMode.traditionalVariant() : nil
    }

    private func quickPhrases() -> [String: [String]] {
        let words = (try? userWords()) ?? []
        return Dictionary(grouping: words.filter { $0.kind == "quick_phrase" }, by: \.key).mapValues { $0.map(\.value) }
    }
}

/// Opens Settings as its own process (`--settings`), or brings an open one forward.
enum SettingsLauncher {
    static let showNotification = Notification.Name("\(EngineHost.bundleID).showSettings")

    private static var otherInstanceIsRunning: Bool {
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: EngineHost.bundleID)
            .contains { $0.processIdentifier != me }
    }

    static func open() {
        if otherInstanceIsRunning {
            DistributedNotificationCenter.default().postNotificationName(
                showNotification, object: nil, userInfo: nil, deliverImmediately: true
            )
            return
        }
        launch(arguments: ["--settings"], activates: true)
    }

    /// While Settings runs, imklaunchagent finds this bundle running and never starts the input
    /// method, so Settings starts it (after an install, `postinstall` reopens only Settings).
    static func startInputMethodIfNeeded() {
        guard Bundle.main.bundleURL.deletingLastPathComponent().lastPathComponent == "Input Methods",
              !otherInstanceIsRunning else { return }
        launch(arguments: [], activates: false)
    }

    private static func launch(arguments: [String], activates: Bool) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.arguments = arguments
        configuration.createsNewApplicationInstance = true
        configuration.activates = activates
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            if let error { log.error("\(arguments.isEmpty ? "input method" : "settings", privacy: .public) failed to open: \(String(describing: error), privacy: .public)") }
        }
    }
}

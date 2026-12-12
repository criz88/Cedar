import Foundation
import OSLog
import YuanpinCore

let log = Logger(subsystem: "app.yuanpin.inputmethod.Yuanpin", category: "ime")

extension Notification.Name {
    static let preferencesDidChange = Notification.Name("app.yuanpin.preferencesDidChange")
}

/// Owns the single engine session shared by every client, and the persisted preferences.
final class EngineHost {
    static let shared = EngineHost()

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

    var preferences: Preferences {
        didSet {
            guard preferences != oldValue else { return }
            if let data = try? JSONEncoder().encode(preferences) {
                UserDefaults.standard.set(data, forKey: Self.preferencesKey)
            }
            rebuild()
            NotificationCenter.default.post(name: .preferencesDidChange, object: self)
        }
    }

    private init() {
        preferences = UserDefaults.standard.data(forKey: Self.preferencesKey)
            .flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) } ?? Preferences()
        let fm = FileManager.default
        let dictionary = Bundle.main.resourceURL!.appendingPathComponent("Dictionary")
        contentID = (try? String(contentsOf: dictionary.appendingPathComponent("content-id"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "default"
        paths = Engine.Paths(
            resources: dictionary,
            userData: fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Yuanpin"),
            cache: fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("app.yuanpin.inputmethod.Yuanpin")
        )
    }

    func start() {
        if session == nil { rebuild() }
    }

    func shutdown() {
        session = nil
    }

    // MARK: Personal dictionary

    func userWords() throws -> [Engine.UserWord] {
        try Engine.userWords(paths: paths, contentID: contentID)
    }

    func remove(_ word: Engine.UserWord) throws {
        try withSessionsClosed { try Engine.remove(word, paths: paths, contentID: contentID) }
    }

    func resetLearning() throws {
        try withSessionsClosed { try Engine.resetLearning(paths: paths, contentID: contentID) }
    }

    /// Dictionary maintenance needs exclusive access, so the sessions close around it.
    private func withSessionsClosed(_ body: () throws -> Void) throws {
        session = nil
        Engine.flushLearning()
        defer { rebuild() }
        try body()
    }

    private func rebuild() {
        session = nil
        do {
            let start = Date()
            let engine = try Engine(paths: paths, contentID: contentID, options: EngineOptions.make(preferences))
            let session = InputSession(engine: engine, preferences: preferences)
            session.tables = tables
            session.chaizi = try? ChaiziLookup(paths: paths, contentID: contentID)
            self.session = session
            log.info("engine \(Engine.version, privacy: .public) ready in \(Date().timeIntervalSince(start), privacy: .public)s")
        } catch {
            log.error("engine failed to start: \(String(describing: error), privacy: .public)")
        }
    }
}

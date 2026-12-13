import AppKit
import CryptoKit
import Foundation
import Security
import CedarCore

/// Checks GitHub Releases for newer versions of Cedar, verifies the `.pkg` SHA-256 checksum, and
/// installs it silently into the user's home folder via `/usr/sbin/installer` (reusing `postinstall`).
final class UpdateManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = UpdateManager()

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(AppUpdate)
        case downloading(AppUpdate, progress: Double)
        case verifying(AppUpdate)
        case installing(AppUpdate)
        case failed(String, AppUpdate?)

        var isBusy: Bool {
            switch self {
            case .checking, .downloading, .verifying, .installing: true
            default: false
            }
        }
    }

    private static let lastCheckKey = "lastUpdateCheck"
    private static let availableVersionKey = "availableUpdateVersion"
    private static let checkInterval: TimeInterval = 24 * 60 * 60

    static var currentVersionString: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    static var currentVersion: SemanticVersion {
        SemanticVersion(currentVersionString) ?? SemanticVersion(major: 0, minor: 0, patch: 0)
    }

    /// Cached newer version found by a previous check, cleared automatically once installed.
    static var availableUpdateVersion: String? {
        guard let stored = UserDefaults.standard.string(forKey: availableVersionKey),
              let version = SemanticVersion(stored),
              version > currentVersion else {
            return nil
        }
        return version.description
    }

    @Published private(set) var state: State = .idle

    private lazy var downloadSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    private var activeDownloadTask: URLSessionDownloadTask?
    private var activeUpdate: AppUpdate?
    private var activeTempDir: URL?
    private var backgroundTimer: Timer?

    private override init() {
        super.init()
    }

    /// Starts periodic background checks (at most once every 24h) in the IMK process when enabled.
    func startBackgroundChecks() {
        guard !EngineHost.isDev else { return }
        backgroundTimer?.invalidate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            self?.checkAutomaticallyIfDue()
        }
        backgroundTimer = Timer.scheduledTimer(withTimeInterval: 6 * 60 * 60, repeats: true) { [weak self] _ in
            self?.checkAutomaticallyIfDue()
        }
    }

    /// Called when the Settings window opens: refreshes if an update was cached or a daily check is due.
    func checkOnSettingsOpen() {
        if Self.availableUpdateVersion != nil {
            checkForUpdates(userInitiated: false)
        } else {
            checkAutomaticallyIfDue()
        }
    }

    private func checkAutomaticallyIfDue() {
        guard EngineHost.shared.preferences.automaticallyCheckForUpdates else { return }
        if let last = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date,
           Date().timeIntervalSince(last) < Self.checkInterval {
            return
        }
        checkForUpdates(userInitiated: false)
    }

    func checkForUpdates(userInitiated: Bool) {
        guard !state.isBusy else { return }
        if userInitiated { state = .checking }

        var request = URLRequest(url: AppUpdate.releasesAPIURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Cedar/\(Self.currentVersionString)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        let includePre = EngineHost.shared.preferences.effectiveIncludePrereleases(currentVersion: Self.currentVersion)
        let current = Self.currentVersion

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            if let error {
                log.error("update check failed: \(error.localizedDescription, privacy: .public)")
                if userInitiated {
                    DispatchQueue.main.async { self.state = .failed(error.localizedDescription, nil) }
                }
                return
            }
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard statusCode == 200, let data else {
                let message = statusCode == 403
                    ? String(localized: "GitHub API rate limit reached. Try again later.")
                    : String(localized: "Could not reach GitHub Releases (HTTP \(statusCode)).")
                log.error("update check HTTP \(statusCode, privacy: .public)")
                if userInitiated {
                    DispatchQueue.main.async { self.state = .failed(message, nil) }
                }
                return
            }
            do {
                let releases = try JSONDecoder().decode([GitHubRelease].self, from: data)
                let update = AppUpdate.select(from: releases, currentVersion: current, includePrereleases: includePre)
                DispatchQueue.main.async {
                    UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)
                    if let update {
                        UserDefaults.standard.set(update.version.description, forKey: Self.availableVersionKey)
                        self.state = .available(update)
                    } else {
                        UserDefaults.standard.removeObject(forKey: Self.availableVersionKey)
                        if userInitiated || self.isShowingAvailable {
                            self.state = .upToDate
                        }
                    }
                }
            } catch {
                log.error("update decode failed: \(error.localizedDescription, privacy: .public)")
                if userInitiated {
                    DispatchQueue.main.async {
                        self.state = .failed(String(localized: "Could not read release information from GitHub."), nil)
                    }
                }
            }
        }.resume()
    }

    private var isShowingAvailable: Bool {
        if case .available = state { return true }
        return false
    }

    func install(_ update: AppUpdate) {
        guard !state.isBusy else { return }
        guard update.packageAsset.browserDownloadURL.scheme == "https" else {
            state = .failed(String(localized: "Update download URL must use HTTPS."), update)
            return
        }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CedarUpdate-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        } catch {
            state = .failed(error.localizedDescription, update)
            return
        }
        activeUpdate = update
        activeTempDir = tempDir
        state = .downloading(update, progress: 0)

        var request = URLRequest(url: update.packageAsset.browserDownloadURL)
        request.setValue("Cedar/\(Self.currentVersionString)", forHTTPHeaderField: "User-Agent")
        let task = downloadSession.downloadTask(with: request)
        activeDownloadTask = task
        task.resume()
    }

    func cancelDownload() {
        guard let update = activeUpdate else { return }
        activeDownloadTask?.cancel()
        activeDownloadTask = nil
        cleanupTempDir()
        activeUpdate = nil
        state = .available(update)
    }

    // MARK: URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let update = activeUpdate else { return }
        let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : Int64(update.packageAsset.size)
        let progress = expected > 0 ? min(max(Double(totalBytesWritten) / Double(expected), 0), 1) : 0
        DispatchQueue.main.async {
            if case .downloading = self.state {
                self.state = .downloading(update, progress: progress)
            }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let update = activeUpdate, let tempDir = activeTempDir else { return }
        let statusCode = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        guard statusCode == 200 else {
            fail(String(localized: "Failed to download installer (HTTP \(statusCode))."), update: update)
            return
        }
        let safeName = URL(fileURLWithPath: update.packageAsset.name).lastPathComponent
        let dest = tempDir.appendingPathComponent(safeName)
        do {
            try FileManager.default.moveItem(at: location, to: dest)
        } catch {
            fail(error.localizedDescription, update: update)
            return
        }
        DispatchQueue.main.async { self.state = .verifying(update) }
        verifyAndInstall(packageURL: dest, tempDir: tempDir, update: update)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        guard let update = activeUpdate else { return }
        fail(error.localizedDescription, update: update)
    }

    // MARK: Verification & silent home-folder install

    private func verifyAndInstall(packageURL: URL, tempDir: URL, update: AppUpdate) {
        fetchChecksums(for: update) { [weak self] checksumsText in
            guard let self else { return }
            guard let expected = AppUpdate.expectedSHA256(for: update.packageAsset, checksumsText: checksumsText) else {
                self.fail(String(localized: "Could not find a SHA-256 checksum for this update."), update: update)
                return
            }
            do {
                let actual = try Self.sha256Hex(of: packageURL)
                guard actual == expected else {
                    log.error("update checksum mismatch: expected \(expected, privacy: .public), got \(actual, privacy: .public)")
                    self.fail(String(localized: "The downloaded installer failed checksum verification."), update: update)
                    return
                }
            } catch {
                self.fail(error.localizedDescription, update: update)
                return
            }

            if Self.currentTeamID != nil, !Self.verifyNotarizedPackage(at: packageURL) {
                log.error("update package failed spctl signature/notarization check")
                self.fail(String(localized: "The downloaded installer failed Apple signature verification."), update: update)
                return
            }

            DispatchQueue.main.async {
                self.state = .installing(update)
                self.runSilentInstaller(packageURL: packageURL, tempDir: tempDir, update: update)
            }
        }
    }

    private func fetchChecksums(for update: AppUpdate, completion: @escaping (String?) -> Void) {
        guard let asset = update.checksumsAsset else {
            completion(nil)
            return
        }
        var request = URLRequest(url: asset.browserDownloadURL)
        request.setValue("Cedar/\(Self.currentVersionString)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            completion(ok ? data.flatMap { String(data: $0, encoding: .utf8) } : nil)
        }.resume()
    }

    private func runSilentInstaller(packageURL: URL, tempDir: URL, update: AppUpdate) {
        // Redirect output to a log file instead of a Pipe: `postinstall` kills all `Cedar` processes
        // (including this Settings process) before reopening Settings, and an open Pipe would send
        // SIGPIPE to `installer`. On success the shell removes `tempDir`; on failure before
        // `postinstall`, this process stays alive and reports the error.
        let logURL = tempDir.appendingPathComponent("install.log")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            """
            trap '' HUP
            /usr/sbin/installer -pkg "$1" -target CurrentUserHomeDirectory > "$2" 2>&1
            status=$?
            if [ "$status" -eq 0 ]; then rm -rf "$3"; fi
            exit "$status"
            """,
            "cedar-updater",
            packageURL.path,
            logURL.path,
            tempDir.path,
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] proc in
            guard let self else { return }
            if proc.terminationStatus != 0 {
                let details = (try? String(contentsOf: logURL, encoding: .utf8))?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                log.error("silent installer failed (\(proc.terminationStatus)): \(details ?? "", privacy: .public)")
                let message = details?.isEmpty == false
                    ? details!
                    : String(localized: "Installation failed (exit code \(proc.terminationStatus)).")
                self.fail(message, update: update)
            }
        }
        do {
            try process.run()
            // Clear cached badge so the relaunched Settings starts clean.
            UserDefaults.standard.removeObject(forKey: Self.availableVersionKey)
        } catch {
            fail(error.localizedDescription, update: update)
        }
    }

    private func fail(_ message: String, update: AppUpdate) {
        DispatchQueue.main.async {
            self.activeDownloadTask = nil
            self.cleanupTempDir()
            self.activeUpdate = nil
            self.state = .failed(message, update)
        }
    }

    private func cleanupTempDir() {
        if let dir = activeTempDir {
            try? FileManager.default.removeItem(at: dir)
            activeTempDir = nil
        }
    }

    private static var currentTeamID: String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return nil }
        let team = dict[kSecCodeInfoTeamIdentifier as String] as? String
        return team?.isEmpty == false ? team : nil
    }

    private static func verifyNotarizedPackage(at packageURL: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/spctl")
        process.arguments = ["--assess", "--type", "install", packageURL.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    private static func sha256Hex(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 1024 * 1024)
            guard !chunk.isEmpty else { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

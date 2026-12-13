import Foundation

/// SemVer 2.0.0 version parsed from a bundle version or GitHub release tag (with optional leading `v`).
public struct SemanticVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public enum Identifier: Comparable, Hashable, Sendable, CustomStringConvertible {
        case number(Int)
        case text(String)

        public static func < (lhs: Self, rhs: Self) -> Bool {
            switch (lhs, rhs) {
            case let (.number(a), .number(b)): a < b
            case let (.text(a), .text(b)): a < b
            case (.number, .text): true
            case (.text, .number): false
            }
        }

        public var description: String {
            switch self {
            case let .number(n): String(n)
            case let .text(s): s
            }
        }
    }

    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: [Identifier]

    public var isPrerelease: Bool { !prerelease.isEmpty }

    public init(major: Int, minor: Int, patch: Int, prerelease: [Identifier] = []) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    public init?(_ raw: String) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.first == "v" || s.first == "V" { s.removeFirst() }
        if let plus = s.firstIndex(of: "+") { s = String(s[..<plus]) }
        guard !s.isEmpty else { return nil }

        let coreString: String
        let prereleaseString: String?
        if let dash = s.firstIndex(of: "-") {
            coreString = String(s[..<dash])
            prereleaseString = String(s[s.index(after: dash)...])
            if prereleaseString?.isEmpty == true { return nil }
        } else {
            coreString = s
            prereleaseString = nil
        }

        let parts = coreString.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        let nums = parts.compactMap { part -> Int? in
            guard !part.isEmpty, part.allSatisfy(\.isASCII), part.allSatisfy(\.isNumber) else { return nil }
            return Int(part)
        }
        guard nums.count == parts.count else { return nil }

        var ids: [Identifier] = []
        if let pre = prereleaseString {
            for part in pre.split(separator: ".", omittingEmptySubsequences: false) {
                guard !part.isEmpty else { return nil }
                if part.allSatisfy(\.isASCII), part.allSatisfy(\.isNumber), let n = Int(part) {
                    ids.append(.number(n))
                } else {
                    ids.append(.text(String(part)))
                }
            }
        }

        self.major = nums[0]
        self.minor = nums[1]
        self.patch = nums.count == 3 ? nums[2] : 0
        self.prerelease = ids
    }

    public var description: String {
        let core = "\(major).\(minor).\(patch)"
        if prerelease.isEmpty { return core }
        return "\(core)-\(prerelease.map(\.description).joined(separator: "."))"
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        if (lhs.major, lhs.minor, lhs.patch) != (rhs.major, rhs.minor, rhs.patch) {
            return (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
        }
        switch (lhs.prerelease.isEmpty, rhs.prerelease.isEmpty) {
        case (true, true): return false
        case (true, false): return false
        case (false, true): return true
        case (false, false):
            for (a, b) in zip(lhs.prerelease, rhs.prerelease) where a != b {
                return a < b
            }
            return lhs.prerelease.count < rhs.prerelease.count
        }
    }
}

/// Subset of the GitHub Releases REST API payload used for update checks.
public struct GitHubRelease: Decodable, Equatable, Sendable {
    public struct Asset: Decodable, Equatable, Sendable {
        public let name: String
        public let browserDownloadURL: URL
        public let size: Int
        public let digest: String?

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
            case size
            case digest
        }

        public init(name: String, browserDownloadURL: URL, size: Int, digest: String? = nil) {
            self.name = name
            self.browserDownloadURL = browserDownloadURL
            self.size = size
            self.digest = digest
        }
    }

    public let tagName: String
    public let name: String?
    public let body: String?
    public let htmlURL: URL
    public let draft: Bool
    public let prerelease: Bool
    public let publishedAt: String?
    public let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case draft
        case prerelease
        case publishedAt = "published_at"
        case assets
    }

    public init(
        tagName: String,
        name: String? = nil,
        body: String? = nil,
        htmlURL: URL,
        draft: Bool = false,
        prerelease: Bool = false,
        publishedAt: String? = nil,
        assets: [Asset] = []
    ) {
        self.tagName = tagName
        self.name = name
        self.body = body
        self.htmlURL = htmlURL
        self.draft = draft
        self.prerelease = prerelease
        self.publishedAt = publishedAt
        self.assets = assets
    }
}

/// A validated update candidate selected from GitHub Releases.
public struct AppUpdate: Equatable, Sendable {
    public static let repository = "criz88/Cedar"
    public static let releasesAPIURL = URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=20")!
    public static let releasesPageURL = URL(string: "https://github.com/\(repository)/releases")!

    public let version: SemanticVersion
    public let tagName: String
    public let title: String
    public let notes: String
    public let releaseURL: URL
    public let packageAsset: GitHubRelease.Asset
    public let checksumsAsset: GitHubRelease.Asset?
    public let isPrerelease: Bool
    public let publishedAt: String?

    /// Picks the highest release strictly newer than `currentVersion` that has an HTTPS `.pkg` asset.
    public static func select(
        from releases: [GitHubRelease],
        currentVersion: SemanticVersion,
        includePrereleases: Bool
    ) -> AppUpdate? {
        var best: AppUpdate?
        for release in releases where !release.draft {
            guard let version = SemanticVersion(release.tagName) else { continue }
            let isPre = release.prerelease || version.isPrerelease
            if isPre && !includePrereleases { continue }
            guard version > currentVersion else { continue }
            let pkgAssets = release.assets.filter {
                $0.name.lowercased().hasSuffix(".pkg") && $0.browserDownloadURL.scheme == "https"
            }
            guard let pkg = pkgAssets.first(where: { $0.name.lowercased().hasPrefix("cedar-") }) ?? pkgAssets.first else {
                continue
            }
            let checksums = release.assets.first {
                let lower = $0.name.lowercased()
                return (lower == "sha256sums.txt" || lower == "sha256sums") && $0.browserDownloadURL.scheme == "https"
            }
            let title = release.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let candidate = AppUpdate(
                version: version,
                tagName: release.tagName,
                title: (title?.isEmpty == false ? title! : release.tagName),
                notes: (release.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                releaseURL: release.htmlURL,
                packageAsset: pkg,
                checksumsAsset: checksums,
                isPrerelease: isPre,
                publishedAt: release.publishedAt
            )
            if best == nil || candidate.version > best!.version {
                best = candidate
            }
        }
        return best
    }

    /// Parses a `shasum -a 256` file and returns the lowercased 64-char hex digest for `filename`.
    public static func parseSHA256(from text: String, for filename: String) -> String? {
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.count > 65 else { continue }
            let digestEnd = line.index(line.startIndex, offsetBy: 64)
            let digest = String(line[..<digestEnd])
            guard isHex64(digest) else { continue }
            let rest = line[digestEnd...]
            guard rest.first?.isWhitespace == true else { continue }
            var name = rest.trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("*") { name.removeFirst() }
            if name.hasPrefix("./") { name.removeFirst(2) }
            if name == filename { return digest.lowercased() }
        }
        return nil
    }

    /// Resolves the expected SHA-256 hex digest from `SHA256SUMS.txt` first, falling back to GitHub's `asset.digest`.
    public static func expectedSHA256(for asset: GitHubRelease.Asset, checksumsText: String?) -> String? {
        if let checksumsText, let parsed = parseSHA256(from: checksumsText, for: asset.name) {
            return parsed
        }
        if let digest = asset.digest {
            let lower = digest.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lower.hasPrefix("sha256:") {
                let hex = String(lower.dropFirst("sha256:".count))
                if isHex64(hex) { return hex }
            }
        }
        return nil
    }

    private static func isHex64(_ value: String) -> Bool {
        value.count == 64 && value.utf8.allSatisfy {
            ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 70) || ($0 >= 97 && $0 <= 102)
        }
    }
}

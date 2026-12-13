import Foundation
import Testing
@testable import CedarCore

@Suite
struct AppUpdateTests {
    @Test func semanticVersionParsingAndOrdering() {
        #expect(SemanticVersion("v0.1.0-alpha.1")?.description == "0.1.0-alpha.1")
        #expect(SemanticVersion("0.2") == SemanticVersion(major: 0, minor: 2, patch: 0))
        #expect(SemanticVersion("1.2.3+build.45") == SemanticVersion(major: 1, minor: 2, patch: 3))
        #expect(SemanticVersion("not-a-version") == nil)
        #expect(SemanticVersion("1.2.3-") == nil)

        let ordered = [
            "0.1.0-alpha.1",
            "0.1.0-alpha.2",
            "0.1.0-alpha.10",
            "0.1.0-beta.1",
            "0.1.0-rc.1",
            "0.1.0",
            "0.1.1-alpha.1",
            "0.1.1",
            "0.2.0",
        ].compactMap(SemanticVersion.init)

        #expect(ordered.count == 9)
        for i in 0..<(ordered.count - 1) {
            #expect(ordered[i] < ordered[i + 1])
        }
    }

    @Test func selectRespectsChannelDraftsAndAssets() {
        let url = URL(string: "https://github.com/criz88/Cedar/releases/tag/v0.1.0")!
        let pkg = { (name: String) in
            GitHubRelease.Asset(name: name, browserDownloadURL: URL(string: "https://github.com/criz88/Cedar/releases/download/tag/\(name)")!, size: 100)
        }
        let releases = [
            GitHubRelease(tagName: "v0.3.0", htmlURL: url, draft: true, assets: [pkg("Cedar-0.3.0.pkg")]),
            GitHubRelease(tagName: "v0.2.0-beta.1", htmlURL: url, prerelease: true, assets: [pkg("Cedar-0.2.0-beta.1.pkg"), pkg("SHA256SUMS.txt")]),
            GitHubRelease(tagName: "v0.1.1", htmlURL: url, prerelease: false, assets: [pkg("Cedar-0.1.1.pkg")]),
            GitHubRelease(tagName: "v0.1.2", htmlURL: url, prerelease: false, assets: []),
        ]

        let current = SemanticVersion("0.1.0-alpha.1")!
        let stableOnly = AppUpdate.select(from: releases, currentVersion: current, includePrereleases: false)
        #expect(stableOnly?.version == SemanticVersion("0.1.1"))

        let withPre = AppUpdate.select(from: releases, currentVersion: current, includePrereleases: true)
        #expect(withPre?.version == SemanticVersion("0.2.0-beta.1"))
        #expect(withPre?.checksumsAsset?.name == "SHA256SUMS.txt")

        let upToDate = AppUpdate.select(from: releases, currentVersion: SemanticVersion("0.2.0-beta.1")!, includePrereleases: true)
        #expect(upToDate == nil)
    }

    @Test func parseSHA256HandlesStandardAndFallbackDigest() {
        let digest = String(repeating: "a", count: 64)
        let other = String(repeating: "b", count: 64)
        let sums = """
        \(other)  other.pkg
        \(digest.uppercased())  ./Cedar-0.1.0-alpha.1.pkg
        """
        #expect(AppUpdate.parseSHA256(from: sums, for: "Cedar-0.1.0-alpha.1.pkg") == digest)
        #expect(AppUpdate.parseSHA256(from: sums, for: "missing.pkg") == nil)

        let assetWithDigest = GitHubRelease.Asset(
            name: "Cedar-0.1.0.pkg",
            browserDownloadURL: URL(string: "https://example.com/Cedar-0.1.0.pkg")!,
            size: 10,
            digest: "sha256:\(other)"
        )
        #expect(AppUpdate.expectedSHA256(for: assetWithDigest, checksumsText: nil) == other)
    }

    @Test func preferencesPrereleaseDefaultFollowsCurrentVersion() throws {
        let legacyJSON = Data("{}".utf8)
        let prefs = try JSONDecoder().decode(Preferences.self, from: legacyJSON)
        #expect(prefs.automaticallyCheckForUpdates == true)
        #expect(prefs.includePrereleaseUpdates == nil)
        #expect(prefs.effectiveIncludePrereleases(currentVersion: SemanticVersion("0.1.0-alpha.1")!) == true)
        #expect(prefs.effectiveIncludePrereleases(currentVersion: SemanticVersion("0.1.0")!) == false)
    }
}

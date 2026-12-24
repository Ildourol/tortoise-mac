import Foundation
import Testing
@testable import TortoiseCore

@Suite("SafeFS, OctoIsolation, and LogRedactor")
struct SafeFSAndIsolationTests {
    @Test("Rejects traversal, absolute paths, state dir, and Windows reserved names")
    func unsafePathsRejected() {
        let badPaths = [
            "",
            "/etc/passwd",
            "../WoW.exe",
            "Data/../../secret",
            "Data\\patch.mpq",
            "C:/Windows/win.ini",
            ".tortoise/import-manifest.json",
            "Data/CON.mpq",
            "Data/nul",
            "Data/trailing.",
            "Data/trailing ",
        ]
        for path in badPaths {
            #expect(throws: SafeFSError.self) {
                _ = try SafeFS.validatedComponents(path)
            }
        }
    }

    @Test("Staging keys do not collide for a/b vs a__b")
    func stagingKeyNoCollision() {
        let key1 = SafeFS.stagingKey(for: "a/b")
        let key2 = SafeFS.stagingKey(for: "a__b")
        #expect(key1 != key2)
        #expect(key1.count == 64)
    }

    @Test("Blocks symlink escaping client root")
    func symlinkRejected() throws {
        let root = try TestSupport.makeTempDirectory()
        let outside = try TestSupport.makeTempDirectory()
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: outside)
        }
        let secret = try TestSupport.writeFile("secret.txt", content: Data("no".utf8), in: outside)
        let link = root.appending(path: "Data/escape.mpq")
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: secret)

        #expect(throws: SafeFSError.symlinkDetected("Data/escape.mpq")) {
            _ = try SafeFS.containedURL(for: "Data/escape.mpq", in: root)
        }
    }

    @Test("Blocks OctoWoW game endpoints and non-HTTPS downloads")
    func octoIsolation() {
        let blocked = [
            "https://dl.octowow.st/download/client.torrent",
            "https://play.octowow.st/",
            "https://play.octowow.st./",
            "https://dl.octowow.st./download/client.torrent",
            "https://octowow.st/forum/octonews.php",
            "https://gitlab.com/api/v4/projects/noinstances%2Foctomac/releases/permalink/latest",
            "http://example.com/file.zip",
            "https://user:pass@example.com/file.zip",
            "https:///file.zip",
        ]
        for raw in blocked {
            let url = URL(string: raw)!
            #expect(!OctoIsolation.isAllowedHTTPSDownload(url))
        }
        #expect(OctoIsolation.isBlockedGameHost("play.octowow.st."))
        #expect(OctoIsolation.isBlockedGameHost("dl.octowow.st.."))
        #expect(!OctoIsolation.isBlockedGameHost("."))
        #expect(OctoIsolation.isLocalOrPrivateHost("localhost."))
        #expect(!OctoIsolation.isLocalOrPrivateHost("."))
        #expect(OctoIsolation.isAllowedHTTPSDownload(URL(string: "https://example.com/release.zip")!))
    }

    @Test("Status endpoint requires HTTPS unless opted in for local/LAN host")
    func statusEndpointPolicy() {
        let lan = URL(string: "http://192.168.1.50:8080/status")!
        let remote = URL(string: "http://example.com/status")!
        let remoteHTTPS = URL(string: "https://example.com/status")!
        let octo = URL(string: "https://octowow.st/status")!
        let octoDot = URL(string: "https://play.octowow.st./status")!
        let creds = URL(string: "https://user:pass@example.com/status")!
        let emptyHost = URL(string: "https:///status")!

        #expect(!OctoIsolation.isAllowedStatusEndpoint(lan, allowInsecureLocal: false))
        #expect(OctoIsolation.isAllowedStatusEndpoint(lan, allowInsecureLocal: true))
        #expect(!OctoIsolation.isAllowedStatusEndpoint(remote, allowInsecureLocal: true))
        #expect(OctoIsolation.isAllowedStatusEndpoint(remoteHTTPS, allowInsecureLocal: false))
        #expect(!OctoIsolation.isAllowedStatusEndpoint(octo, allowInsecureLocal: true))
        #expect(!OctoIsolation.isAllowedStatusEndpoint(octoDot, allowInsecureLocal: true))
        #expect(!OctoIsolation.isAllowedStatusEndpoint(creds, allowInsecureLocal: true))
        #expect(!OctoIsolation.isAllowedStatusEndpoint(emptyHost, allowInsecureLocal: true))
    }

    @Test("LogRedactor strips IPs, usernames, account names, emails, and tokens")
    func logRedaction() {
        let sample = """
        SET accountName "SecretUser"
        Connecting from /Users/alice/Games/WoW to 203.0.113.42
        Authorization: Bearer supersecret123456
        Contact: alice@example.com
        Character Thrall logged in
        """
        let redacted = LogRedactor.redact(sample, namesToRedact: ["Thrall"])
        #expect(!redacted.contains("SecretUser"))
        #expect(!redacted.contains("/Users/alice"))
        #expect(!redacted.contains("203.0.113.42"))
        #expect(!redacted.contains("supersecret123456"))
        #expect(!redacted.contains("alice@example.com"))
        #expect(!redacted.contains("Thrall"))
    }

    @Test("SelfUpdatePolicy parses GitHub HTTPS releases and rejects HTTP/Octo")
    func selfUpdateGitHubParsing() throws {
        let good = """
        {
          "tag_name": "v0.2.0",
          "name": "Tortoise 0.2.0",
          "html_url": "https://github.com/example/tortoise/releases/tag/v0.2.0",
          "assets": [
            {"name": "Tortoise-0.2.0-macOS-arm64.zip", "browser_download_url": "https://github.com/example/tortoise/releases/download/v0.2.0/Tortoise-0.2.0-macOS-arm64.zip"},
            {"name": "Tortoise-0.2.0-macOS-arm64.zip.sha256", "browser_download_url": "https://github.com/example/tortoise/releases/download/v0.2.0/Tortoise-0.2.0-macOS-arm64.zip.sha256"}
          ]
        }
        """.data(using: .utf8)!
        let info = try SelfUpdatePolicy.parseGitHubRelease(fromJSON: good)
        #expect(info.tag == "v0.2.0")
        #expect(info.archiveURL.scheme == "https")

        let badFeed = URL(string: "https://gitlab.com/api/v4/projects/noinstances%2Foctomac/releases/permalink/latest")!
        #expect(throws: SelfUpdatePolicyError.self) {
            try SelfUpdatePolicy.validateFeedURL(badFeed)
        }
    }
}

@Test("Update checks compare stable versions numerically and reject previews")
func stableUpdates() throws {
    #expect(try SelfUpdatePolicy.isNewer("v0.10.0", than: "0.9.9"))
    #expect(try !SelfUpdatePolicy.isNewer("v0.4.0", than: "0.4.1"))
    #expect(try !SelfUpdatePolicy.isNewer("v0.4.1", than: "0.4.1"))
    #expect(throws: SelfUpdatePolicyError.self) { _ = try SelfUpdatePolicy.isNewer("v1.0.0-beta") }
}

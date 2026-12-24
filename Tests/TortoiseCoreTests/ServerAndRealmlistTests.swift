import Foundation
import Testing
@testable import TortoiseCore

@Suite("ServerProfile and RealmlistManager")
struct ServerAndRealmlistTests {
    @Test("DLL entries preserve Windows and Unix line endings", arguments: ["\r\n", "\n"])
    func dllLineEndings(newline: String) {
        let data = Data(["# comment", "one.dll", "two.dll", ""].joined(separator: newline).utf8)
        let parsed = DllsTxt.parse(data)
        #expect(parsed.activeEntries == ["one.dll", "two.dll"])
        #expect(parsed.encode() == data)
    }

    @Test("ServerProfile rejects OctoWoW hosts and invalid ports")
    func profileValidation() {
        let root = URL(fileURLWithPath: "/tmp/client")
        let octo = ServerProfile(name: "Bad", host: "play.octowow.st", clientDirectory: root)
        #expect(throws: ServerProfileError.blockedOctoHost("play.octowow.st")) {
            try octo.validate()
        }
        let badPort = ServerProfile(name: "BadPort", host: "server.example.invalid", authPort: 70_000, clientDirectory: root)
        #expect(throws: ServerProfileError.invalidPort(70_000)) {
            try badPort.validate()
        }
        let good = ServerProfile(name: "Local", host: "127.0.0.1", authPort: 3724, clientDirectory: root)
        #expect(good.formattedAddress == "127.0.0.1:3724")
        #expect(throws: Never.self) { try good.validate() }

        let ipv6 = ServerProfile(name: "IPv6", host: "::1", clientDirectory: root)
        #expect(throws: Never.self) { try ipv6.validate() }

        let hostWithPort = ServerProfile(name: "HostPort", host: "play.octowow.st:3724", clientDirectory: root)
        #expect(throws: ServerProfileError.invalidHost("play.octowow.st:3724")) {
            try hostWithPort.validate()
        }
        let ipv4WithPort = ServerProfile(name: "IPv4Port", host: "127.0.0.1:3724", clientDirectory: root)
        #expect(throws: ServerProfileError.invalidHost("127.0.0.1:3724")) {
            try ipv4WithPort.validate()
        }
        let untrimmed = ServerProfile(name: "Untrimmed", host: "server.example.invalid\n", clientDirectory: root)
        #expect(throws: ServerProfileError.invalidHost("server.example.invalid\n")) {
            try untrimmed.validate()
        }
    }

    @Test("RealmlistManager backs up originals once, updates both files, comments patchlist, and restores exact bytes")
    func realmlistLifecycle() throws {
        let root = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let originalRL = "set realmlist original.invalid\r\nset patchlist patch.octowow.st\r\n"
        let originalCfg = "SET gxResolution \"1024x768\"\r\nSET realmList \"original.invalid\"\r\n"
        _ = try TestSupport.writeFile("realmlist.wtf", content: Data(originalRL.utf8), in: root)
        _ = try TestSupport.writeFile("WTF/Config.wtf", content: Data(originalCfg.utf8), in: root)

        let p1 = ServerProfile(name: "First", host: "first.example.invalid", clientDirectory: root)
        let r1 = try RealmlistManager.apply(p1, to: root, clearPatchlists: true)
        #expect(r1.backedUpOriginalRealmlist)
        #expect(r1.backedUpOriginalConfig)
        #expect(r1.updatedRealmlist)
        #expect(r1.updatedConfigRealmList)
        #expect(r1.commentedOutPatchlists == ["set patchlist patch.octowow.st"])

        let rlAfter = try String(contentsOf: root.appending(path: "realmlist.wtf"), encoding: .utf8)
        #expect(rlAfter.contains("set realmlist first.example.invalid\r\n"))
        #expect(rlAfter.contains("; disabled-by-tortoise: set patchlist patch.octowow.st"))
        #expect(ConfigWtf.value(of: "realmList", in: root) == "first.example.invalid")

        // Second apply must NOT overwrite .original backup.
        let p2 = ServerProfile(name: "Second", host: "second.example.invalid", clientDirectory: root)
        let r2 = try RealmlistManager.apply(p2, to: root)
        #expect(!r2.backedUpOriginalRealmlist)
        #expect(!r2.backedUpOriginalConfig)

        // Restore returns exact original bytes.
        #expect(try RealmlistManager.restoreOriginalBackups(in: root))
        let restoredRL = try String(contentsOf: root.appending(path: "realmlist.wtf"), encoding: .utf8)
        let restoredCfg = try String(contentsOf: root.appending(path: "WTF/Config.wtf"), encoding: .utf8)
        #expect(restoredRL == originalRL)
        #expect(restoredCfg == originalCfg)
    }
}

@Test("Realm status requires an explicit online flag and plausible counts")
func statusDocument() throws {
    let report = try RealmSnapshot.decode(Data(#"{"online":true,"players":42,"announcement":"Welcome"}"#.utf8))
    #expect(report.online && report.players == 42)
    #expect(throws: URLError.self) { try RealmSnapshot.decode(Data(#"{"online":true,"players":-1}"#.utf8)) }
    let tooLong = String(repeating: "a", count: 501)
    #expect(throws: URLError.self) {
        try RealmSnapshot.decode(Data(#"{"online":true,"announcement":"\#(tooLong)"}"#.utf8))
    }
    #expect(throws: DecodingError.self) {
        try RealmSnapshot.decode(Data(#"{"players":42}"#.utf8))
    }
    #expect(throws: URLError.self) { try RealmSnapshot.decode(Data(repeating: 0, count: 65537)) }
}

@Test("RealmSnapshot.fetch rejects embedded credentials before making any network request")
func statusFetchRejectsEmbeddedCredentials() async {
    let profile = ServerProfile(
        name: "Creds",
        host: "server.example.invalid",
        clientDirectory: URL(fileURLWithPath: "/tmp/client"),
        statusEndpoint: URL(string: "https://user:pass@server.example.invalid/status.json")!
    )
    await #expect(throws: ServerProfileError.invalidStatusEndpoint("server.example.invalid")) {
        _ = try await RealmSnapshot.fetch(profile)
    }
}

@Test("ConfigWtf preserves CRLF line endings, trailing newline state, and returns false on no-op")
func configWtfCRLFAndNoOp() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let initial = "SET gxResolution \"1920x1080\"\r\nSET gxVSync \"0\"\r\n"
    let configURL = try TestSupport.writeFile("WTF/Config.wtf", content: Data(initial.utf8), in: root)

    // No-op when value already matches
    let noOp = try ConfigWtf.set("gxVSync", to: "0", in: root)
    #expect(!noOp)
    #expect(try String(contentsOf: configURL, encoding: .utf8) == initial)

    // Update existing key preserves CRLF and trailing newline
    let updated = try ConfigWtf.set("gxVSync", to: "1", in: root)
    #expect(updated)
    #expect(try String(contentsOf: configURL, encoding: .utf8) == "SET gxResolution \"1920x1080\"\r\nSET gxVSync \"1\"\r\n")

    // Add new key preserves CRLF and trailing newline
    let added = try ConfigWtf.set("hardwareCursor", to: "1", in: root)
    #expect(added)
    #expect(try String(contentsOf: configURL, encoding: .utf8) == "SET gxResolution \"1920x1080\"\r\nSET gxVSync \"1\"\r\nSET hardwareCursor \"1\"\r\n")

    // File without trailing newline preserves absence of trailing newline
    let noTrailing = "SET gxVSync \"0\"\r\nSET gxWindow \"1\""
    _ = try TestSupport.writeFile("WTF/Config.wtf", content: Data(noTrailing.utf8), in: root)
    #expect(try ConfigWtf.set("gxWindow", to: "0", in: root))
    #expect(try String(contentsOf: configURL, encoding: .utf8) == "SET gxVSync \"0\"\r\nSET gxWindow \"0\"")

    // UTF-8 BOM on line 1 is recognized, not duplicated, and preserved
    let withBOM = "\u{FEFF}SET realmList \"old.example.invalid\"\r\nSET gxVSync \"1\"\r\n"
    _ = try TestSupport.writeFile("WTF/Config.wtf", content: Data(withBOM.utf8), in: root)
    #expect(ConfigWtf.value(of: "realmList", in: root) == "old.example.invalid")
    #expect(try ConfigWtf.set("realmList", to: "new.example.invalid", in: root))
    #expect(try Data(contentsOf: configURL) == Data("\u{FEFF}SET realmList \"new.example.invalid\"\r\nSET gxVSync \"1\"\r\n".utf8))
}

@Test("RealmlistManager handles tab-separated directives, Latin-1 comments, and Config.wtf patchlist in matchesProfile")
func realmlistTabsLatin1AndPatchlistAudit() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    // Latin-1 bytes (0xE9 = 'é') + tab-separated directives
    let latin1Prefix = Data("# caf".utf8) + Data([0xE9]) + Data("\r\nset\trealmlist\t  old.example.invalid\r\nSET\tPatchList\tpatch.octowow.st\r\n".utf8)
    _ = try TestSupport.writeFile("realmlist.wtf", content: latin1Prefix, in: root)
    _ = try TestSupport.writeFile("WTF/Config.wtf", content: Data("SET realmList \"old.example.invalid\"\r\nSET patchlist \"patch.octowow.st\"\r\n".utf8), in: root)

    let preAudit = try RealmlistManager.audit(in: root)
    #expect(preAudit.realmlistValue == "old.example.invalid")
    #expect(preAudit.patchlistDirectives == ["SET\tPatchList\tpatch.octowow.st"])
    #expect(preAudit.hasOctoOverride)

    let profile = ServerProfile(name: "Custom", host: "custom.example.invalid", clientDirectory: root)
    let result = try RealmlistManager.apply(profile, to: root, clearPatchlists: true)
    #expect(result.commentedOutPatchlists == ["SET\tPatchList\tpatch.octowow.st"])

    let rlAfter = try String(contentsOf: root.appending(path: "realmlist.wtf"), encoding: .isoLatin1)
    #expect(rlAfter.contains("# café"))
    #expect(rlAfter.contains("set realmlist custom.example.invalid"))

    let applied = try RealmlistManager.audit(in: root, expectedProfile: profile)
    #expect(applied.matchesProfile == true)
    #expect(applied.configPatchlistValue == "")
    // A separate patch host remains visible without changing the realm match.
    try ConfigWtf.set("patchlist", to: "other.example.invalid", in: root)
    let midAudit = try RealmlistManager.audit(in: root, expectedProfile: profile)
    #expect(midAudit.matchesProfile == true)
    #expect(midAudit.configPatchlistValue == "other.example.invalid")

    // Removing the patchlist also preserves the realm match.
    _ = try ConfigWtf.set("patchlist", to: "", in: root)
    let cleanAudit = try RealmlistManager.audit(in: root, expectedProfile: profile)
    #expect(cleanAudit.matchesProfile == true)
}

@Test("Applying a profile preserves realmlist BOM and legacy Config bytes while correcting duplicate directives")
func profileCorrectsDuplicateOverrides() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let profile = ServerProfile(name: "Custom", host: "custom.example.invalid", clientDirectory: root)
    let original = "\u{FEFF}set patchlist old.example.invalid\r\nset realmlist old.example.invalid\r\n"
    let realm = try TestSupport.writeFile("realmlist.wtf", content: Data(original.utf8), in: root)
    let comment = Data("# caf".utf8) + Data([0xE9]) + Data("\r\n".utf8)
    let config = try TestSupport.writeFile("WTF/Config.wtf", content: comment + Data(
        "SET realmList \"custom.example.invalid\"\r\nSET REALMLIST \"other.invalid\"\r\nSET patchlist \"\"\r\nSET PATCHLIST \"override.invalid\"".utf8
    ), in: root)
    let before = try RealmlistManager.audit(in: root)
    #expect(before.patchlistDirectives == ["set patchlist old.example.invalid"])
    #expect(before.configRealmListValue == "other.invalid")
    #expect(ConfigWtf.allValues(in: root).count == 2)
    _ = try RealmlistManager.apply(profile, to: root, clearPatchlists: true)
    let after = try RealmlistManager.audit(in: root, expectedProfile: profile)
    #expect(after.matchesProfile == true)
    #expect(try Data(contentsOf: realm).starts(with: "\u{FEFF}; disabled-by-tortoise: ".utf8))
    let expected = comment + Data("SET realmList \"custom.example.invalid\"\r\nSET realmList \"custom.example.invalid\"\r\nSET patchlist \"\"\r\nSET patchlist \"\"".utf8)
    #expect(try Data(contentsOf: config) == expected)
}

@Test("Normal launches preserve patch hosts and explicit repairs back up both files")
func preservePatchHosts() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    try TestSupport.makeSyntheticClient(in: root, realmlist: "set realmlist example.invalid\r\nset patchlist updates.example.invalid\r\n")
    try ConfigWtf.set("patchlist", to: "updates.example.invalid", in: root)
    let profile = ServerProfile(name: "Server", host: "server.example.invalid", clientDirectory: root)
    let launcher = GameLauncher(paths: LauncherPaths(root: root))
    _ = try launcher.prepareClient(root, options: LaunchOptions(serverProfile: profile))
    let result = try RealmlistManager.audit(in: root, expectedProfile: profile)
    #expect(result.matchesProfile == true)
    #expect(result.patchlistDirectives == ["set patchlist updates.example.invalid"])
    #expect(result.configPatchlistValue == "updates.example.invalid")
    _ = try RealmlistManager.apply(profile, to: root, clearPatchlists: true)
    #expect(try RealmlistManager.audit(in: root).patchlistDirectives.isEmpty)
    #expect(try RealmlistManager.restoreOriginalBackups(in: root))
    #expect(ConfigWtf.value(of: "patchlist", in: root) == "updates.example.invalid")
    try ConfigWtf.set("patchlist", to: "patch.octowow.st", in: root)
    #expect(throws: RuntimeError.self) { _ = try launcher.prepareClient(root) }
}

@Test("Refuse to restore symlinked backups before writing either target")
func rejectBackupLinks() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    try TestSupport.makeSyntheticClient(in: root)
    try RealmlistManager.ensureOriginalBackups(in: root)
    let file = RealmlistManager.originalConfigBackupURL(in: root)
    try FileManager.default.removeItem(at: file)
    try FileManager.default.createSymbolicLink(at: file, withDestinationURL: root.appending(path: "WoW.exe"))
    #expect(throws: SafeFSError.self) { _ = try RealmlistManager.restoreOriginalBackups(in: root) }
}

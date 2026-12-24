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
        let r1 = try RealmlistManager.apply(p1, to: root)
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
    await #expect(throws: URLError.self) {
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
}

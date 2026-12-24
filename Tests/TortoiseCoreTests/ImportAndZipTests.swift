import Foundation
import Testing
@testable import TortoiseCore

@Suite("Folder Import, IntegrityManifest, ZipInstaller, and Uninstall")
struct ImportAndZipTests {
    @Test("Reject out-of-range ZIP64 locators in memory and on disk")
    func invalidLocator() throws {
        var bytes = [UInt8](repeating: 0, count: 42)
        TestSupport.putU32(&bytes, 0, 0x0706_4B50)
        for index in 8..<16 { bytes[index] = 0xff }
        TestSupport.putU32(&bytes, 20, 0x0605_4B50)
        TestSupport.putU16(&bytes, 30, 0xffff)
        let root = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = try TestSupport.writeFile("invalid.zip", content: Data(bytes), in: root)
        #expect(throws: ZipInstaller.ZipError.truncatedCentralDirectory) {
            try ZipInstaller.preflight(data: bytes)
        }
        #expect(throws: ZipInstaller.ZipError.truncatedCentralDirectory) {
            try ZipInstaller.preflight(archiveURL: url)
        }
    }

    @Test("Reject ZIP64 EOCD when cdOffset + cdSize overflows UInt64")
    func zip64CentralDirectoryOverflow() throws {
        var bytes = [UInt8](repeating: 0, count: 98)
        // Zip64 EOCD record at offset 0 (56 bytes)
        TestSupport.putU32(&bytes, 0, 0x0606_4B50)
        TestSupport.putU32(&bytes, 32, 1)           // total entries = 1
        TestSupport.putU32(&bytes, 40, 46)          // cdSize = 46
        TestSupport.putU32(&bytes, 48, 0xFFFF_FFF0) // cdOffset low 32
        TestSupport.putU32(&bytes, 52, 0xFFFF_FFFF) // cdOffset high 32 (cdOffset + cdSize overflows UInt64)
        // Zip64 EOCD locator at offset 56 (20 bytes, z64Off = 0)
        TestSupport.putU32(&bytes, 56, 0x0706_4B50)
        // Standard EOCD at offset 76 (22 bytes) with sentinels
        TestSupport.putU32(&bytes, 76, 0x0605_4B50)
        TestSupport.putU16(&bytes, 86, 0xFFFF)
        TestSupport.putU32(&bytes, 88, 0xFFFF_FFFF)
        TestSupport.putU32(&bytes, 92, 0xFFFF_FFFF)

        let root = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = try TestSupport.writeFile("zip64-overflow.zip", content: Data(bytes), in: root)
        #expect(throws: ZipInstaller.ZipError.truncatedCentralDirectory) {
            try ZipInstaller.preflight(data: bytes)
        }
        #expect(throws: ZipInstaller.ZipError.truncatedCentralDirectory) {
            try ZipInstaller.preflight(archiveURL: url)
        }
    }

    @Test("A zero compressed size produces a printable error")
    func infiniteRatioDiagnostic() {
        let error = ZipInstaller.ZipError.suspiciousCompressionRatio("payload", .infinity)
        #expect(error.localizedDescription.contains("payload"))
    }

    @Test("Folder copy leaves source untouched, verifies copy, and reports unexpected files")
    func folderCopyAndVerify() throws {
        let src = try TestSupport.makeTempDirectory(prefix: "tortoise-src")
        let dst = try TestSupport.makeTempDirectory(prefix: "tortoise-dst")
        defer {
            try? FileManager.default.removeItem(at: src)
            try? FileManager.default.removeItem(at: dst)
        }
        try TestSupport.makeSyntheticClient(in: src)
        let copyResult = try ClientImporter.copyClient(from: src, to: dst)
        #expect(copyResult.copiedFiles >= 5)
        // Source never receives .tortoise state dir on copy.
        #expect(!FileManager.default.fileExists(atPath: src.appending(path: ".tortoise").path(percentEncoded: false)))

        // Add unexpected file in destination — verify reports it without deleting it.
        let extra = try TestSupport.writeFile("Data/unexpected.mpq", content: Data("user".utf8), in: dst)
        let report = try copyResult.manifest.verify(in: dst)
        #expect(report.baseIntegrityOK)
        #expect(report.unexpectedFiles == ["Data/unexpected.mpq"])
        #expect(FileManager.default.fileExists(atPath: extra.path(percentEncoded: false)))
    }

    #if os(macOS)
    @Test("An incomplete ZIP cannot borrow an existing client's files or replace its realmlist")
    func incompleteZipLeavesDestinationUntouched() throws {
        let root = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let client = root.appending(path: "client")
        try TestSupport.makeSyntheticClient(in: client)
        let realmlist = client.appending(path: "realmlist.wtf")
        let original = try Data(contentsOf: realmlist)
        _ = try TestSupport.writeFile("realmlist.wtf", content: Data("replacement".utf8), in: root)
        let archive = root.appending(path: "partial.zip")
        let zip = Process()
        zip.currentDirectoryURL = root
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.arguments = ["-q", "partial.zip", "realmlist.wtf"]
        try zip.run()
        zip.waitUntilExit()
        try #require(zip.terminationStatus == 0)

        #expect(throws: ClientInspectorError.missingWoWExe) {
            _ = try ZipInstaller.install(archiveURL: archive, to: client)
        }
        #expect(try Data(contentsOf: realmlist) == original)
    }
    #endif

    @Test("ZipInstaller pre-flight accepts valid archive and detects single wrapper folder")
    func zipPreflightValid() throws {
        let cd = TestSupport.makeSyntheticZipCD([
            .init(name: "TurtleWoW/WoW.exe", compressedSize: 100, uncompressedSize: 200, creatorOS: 3, unixMode: 0x8000),
            .init(name: "TurtleWoW/Data/base.MPQ", compressedSize: 50, uncompressedSize: 100, creatorOS: 3, unixMode: 0x8000),
        ])
        let report = try ZipInstaller.preflight(data: cd)
        #expect(report.entries.count == 2)
        #expect(report.totalUncompressedBytes == 300)
        #expect(report.strippedWrapperFolder == "TurtleWoW")
    }

    @Test("ZipInstaller blocks Zip Slip, symlinks, and zip bombs")
    func zipPreflightSecurity() {
        let traversal = TestSupport.makeSyntheticZipCD([
            .init(name: "../evil.exe", compressedSize: 10, uncompressedSize: 20, creatorOS: 3, unixMode: 0x8000),
        ])
        #expect(throws: ZipInstaller.ZipError.unsafeEntryPath("../evil.exe")) {
            _ = try ZipInstaller.preflight(data: traversal)
        }

        let symlink = TestSupport.makeSyntheticZipCD([
            .init(name: "WoW/link", compressedSize: 10, uncompressedSize: 10, creatorOS: 3, unixMode: 0xA000),
        ])
        #expect(throws: ZipInstaller.ZipError.symlinkEntryNotAllowed("WoW/link")) {
            _ = try ZipInstaller.preflight(data: symlink)
        }

        let bomb = TestSupport.makeSyntheticZipCD([
            .init(name: "WoW/huge.bin", compressedSize: 100, uncompressedSize: 200_000_000, creatorOS: 3, unixMode: 0x8000),
        ])
        #expect(throws: ZipInstaller.ZipError.self) {
            _ = try ZipInstaller.preflight(data: bomb)
        }
    }

    @Test("Clean uninstall removes launcher data and preserves game client")
    func uninstallPreservesClient() throws {
        let client = try TestSupport.makeTempDirectory(prefix: "tortoise-client")
        let appSupport = try TestSupport.makeTempDirectory(prefix: "tortoise-support")
        defer {
            try? FileManager.default.removeItem(at: client)
            try? FileManager.default.removeItem(at: appSupport)
        }
        try TestSupport.makeSyntheticClient(in: client)
        _ = try ClientImporter.importInPlace(sourceFolder: client)
        try Data("{}".utf8).write(to: appSupport.appending(path: "servers.json"))

        let result = try ClientImporter.uninstallLauncherData(
            paths: LauncherPaths(root: appSupport),
            clientRoot: client,
            deleteGameClient: false
        )
        #expect(!FileManager.default.fileExists(atPath: appSupport.path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: client.appending(path: ".tortoise").path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: client.appending(path: "WoW.exe").path(percentEncoded: false)))
        #expect(result.skippedPaths.count == 1)
    }
}

@Test("Copy refuses overlapping or occupied destinations without replacing files")
func copySafety() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let source = root.appending(path: "game")
    try TestSupport.makeSyntheticClient(in: source)
    let other = root.appending(path: "other")
    let marker = try TestSupport.writeFile("WoW.exe", content: Data([7]), in: other)
    let alias = root.appending(path: "alias")
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: source)
    for target in [root, source, source.appending(path: "copy"), alias.appending(path: "nested/new"), other] {
        #expect(throws: ClientImporterError.invalidDestination) { _ = try ClientImporter.copyClient(from: source, to: target) }
    }
    #expect(!FileManager.default.fileExists(atPath: source.appending(path: "copy").path))
    #expect(try Data(contentsOf: marker) == Data([7]))
}

import Foundation
import Testing
@testable import TortoiseCore

@Suite("Folder Import, IntegrityManifest, ZipInstaller, and Uninstall")
struct ImportAndZipTests {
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

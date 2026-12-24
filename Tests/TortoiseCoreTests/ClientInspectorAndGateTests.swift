import Foundation
import Testing
@testable import TortoiseCore

@Suite("ClientInspector, PEInspector, and ExeSignatureGate")
struct ClientInspectorAndGateTests {
    @Test("PEInspector parses synthetic PE32 GUI executable")
    func parsePE32() throws {
        let bytes = TestSupport.makeSyntheticPE32Exe()
        let info = try PEInspector.parse(bytes, sha256: "abc")
        #expect(info.architecture == .x86)
        #expect(!info.isPE32Plus)
        #expect(!info.isDLL)
        #expect(info.isWindowsGUI32)
        #expect(info.imageBase == 0x0040_0000)
    }

    @Test("ExeSignatureGate requires exact whole-file SHA-256 and disables unverified patches")
    func signatureGateStrict() {
        let turtleSHA = "6c511221c8e6a685cb2bb660ee0d5dc2b7a24ccd75f27ce03d8b81e4d4b6ee0d"
        let decision = ExeSignatureGate.evaluate(sha256: turtleSHA, fileSize: 4_907_008)
        guard case .matchedProfile(let profile) = decision else {
            Issue.record("Expected matched Turtle WoW 1.18.1-7272 profile")
            return
        }
        #expect(profile.versionLabel == "1.18.1")
        #expect(profile.buildNumber == "7272")
        #expect(!profile.binaryPatchesAllowed)
        #expect(!ExeSignatureGate.allowsBinaryPatching(sha256: turtleSHA, fileSize: 4_907_008))

        // Different hash or size MUST NOT match even if string offsets match.
        #expect(!ExeSignatureGate.allowsBinaryPatching(sha256: "deadbeef", fileSize: 4_907_008))
        #expect(!ExeSignatureGate.allowsBinaryPatching(sha256: turtleSHA, fileSize: 4_907_009))
    }

    @Test("ClientInspector preserves patch-6/7 and warns on OctoLogin without deleting")
    func inspectorWarnsNeverDeletes() throws {
        let root = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try TestSupport.makeSyntheticClient(in: root)
        let octoLogin = try TestSupport.writeFile("mods/OctoLogin.dll", content: Data("fake".utf8), in: root)

        let report = try ClientInspector.inspect(clientRoot: root)
        #expect(report.dataArchives.contains("patch-6.mpq"))
        #expect(report.dataArchives.contains("patch-7.mpq"))
        #expect(FileManager.default.fileExists(atPath: octoLogin.path(percentEncoded: false)))
        #expect(report.warnings.contains(where: { $0.contains("OctoLogin.dll") }))
        #expect(!report.binaryPatchesAllowed)
    }
}

@Test("A local baseline identifies changed files without conferring publisher trust")
func baselineStatus() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    try TestSupport.makeSyntheticClient(in: root)
    _ = try TestSupport.writeFile("transmogfix.dll", content: Data([1]), in: root)
    _ = try ClientImporter.importInPlace(sourceFolder: root)
    let report = try ClientInspector.inspect(clientRoot: root)
    #expect(report.executableBaseline == "Matches local import")
    #expect(!report.binaryPatchesAllowed)
    #expect(report.modStatus("transmogfix") == "Present · not listed")
    #expect(!report.warnings.contains { $0.contains("transmogfix") })
    let exe = root.appending(path: "WoW.exe")
    var bytes = try Data(contentsOf: exe)
    bytes.append(42)
    try bytes.write(to: exe)
    #expect(try ClientInspector.inspect(clientRoot: root).executableBaseline == "Changed since import")
}

@Test("DLL conflicts are checked again before launch and before changing client files")
func conflictPreflight() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    try TestSupport.makeSyntheticClient(in: root)
    _ = try TestSupport.writeFile("VanillaFixes.exe", content: Data([1]), in: root)
    _ = try TestSupport.writeFile("dlls.txt", content: Data("mods/libSiliconPatch.dll\r\nNampower.dll ; test\r\n".utf8), in: root)
    let report = try ClientInspector.inspect(clientRoot: root)
    #expect(report.warnings.contains { $0.contains("conflicts") })
    #expect(ClientInspector.conflicts(in: ["x.dll", "mods/X"]).count == 1)
    #expect(ClientInspector.conflicts(in: ["unitxp_sp3.dll", "mods/wow_turbo.dll"]).count == 1)
    let launcher = GameLauncher(paths: LauncherPaths(root: root))
    #expect(throws: RuntimeError.self) {
        _ = try launcher.prepareClient(root, options: LaunchOptions(useVanillaFixesIfPresent: true))
    }
    #expect(try launcher.prepareClient(root).executable == "WoW.exe")
}

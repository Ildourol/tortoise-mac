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

@Test("Local DLL controls preserve the exact list and reject stale edits")
func localDLLControls() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let bytes = Data([0xef, 0xbb, 0xbf]) + Data("#a.dll\r\n  mods\\a.dll ; note\r\nb.dll".utf8)
    let list = try TestSupport.writeFile("dlls.txt", content: bytes, in: root)
    _ = try TestSupport.writeFile("mods/a.dll", content: Data(TestSupport.makeSyntheticPE32Exe(isDLL: true)), in: root)
    let scan = DLLCompatibility.scan(in: root)
    #expect(scan.issues.contains { $0.contains("line 2") })
    #expect(scan.issues.contains { $0.contains("BOM") })
    #expect(scan.rows[0].problem == nil)
    #expect(scan.rows[1].problem == "Missing")
    try scan.toggle(scan.rows[0], in: root)
    #expect(throws: CommunityError.unsafeList) { try scan.toggle(scan.rows[1], in: root) }
    let changed = DLLCompatibility.scan(in: root)
    #expect(changed.entries == ["b.dll"])
    let row = try #require(changed.rows.first { $0.id == "a" })
    try changed.toggle(row, in: root)
    #expect(try Data(contentsOf: list) == bytes)
    let backups = try FileManager.default.contentsOfDirectory(at: root.appending(path: ".tortoise/backups/mods"), includingPropertiesForKeys: nil)
    #expect(backups.count == 2)
}

@Test("FEX distinguishes invalid, unverified, missing and conflicting files")
func localDLLGates() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let dll = Data(TestSupport.makeSyntheticPE32Exe(isDLL: true))
    _ = try TestSupport.writeFile("VanillaHelpers.dll", content: dll, in: root)
    _ = try TestSupport.writeFile("wrong.dll", content: Data(TestSupport.makeSyntheticPE32Exe()), in: root)
    _ = try TestSupport.writeFile("dlls.txt", content: Data("VanillaHelpers.dll\nwrong.dll\n../unsafe.dll\nnampower.dll".utf8), in: root)
    let scan = DLLCompatibility.scan(in: root)
    #expect(!scan.experimentalHelper)
    #expect(scan.issues.contains { $0.contains("Unrecognized VanillaHelpers") })
    #expect(scan.issues.contains { $0.contains("VfPatcher.dll") })
    #expect(scan.rows[1].problem != nil)
    #expect(!scan.rows[2].present)
    #expect(scan.runtimeIssues(in: root).count == 4)
    #expect(DLLCompatibility.release("vanillahelpers", digest: "1e74ddf6484c23482550d5f9e5f9d291085c4ac538d3b3ed9d87155521841196") == "1.1.2")
    #expect(DLLCompatibility.release("nampower", digest: "unknown") == nil)
    #expect(ClientInspector.conflicts(in: ["VanillaHelpers.dll"]).isEmpty)
}

@Test("All eight client mods appear in load order, without trusting their filenames")
func inspectLocalLoadOrder() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let names = ["nampower", "SuperWoWhook", "UnitXP_SP3", "VanillaHelpers",
                 "comfyatmos", "transmogfix", "twow-voice-bridge", "ClassicAPI"]
    let entries = names.map { $0 + ".dll" }
    let list = (["#nampower.dll", "#SuperWoWhook.dll", ""] + entries).joined(separator: "\r\n")
    _ = try TestSupport.writeFile("dlls.txt", content: Data(list.utf8), in: root)
    let dll = Data(TestSupport.makeSyntheticPE32Exe(isDLL: true))
    for file in entries { _ = try TestSupport.writeFile(file, content: dll, in: root) }
    let scan = DLLCompatibility.scan(in: root)
    #expect(scan.rows.filter(\.listed).map(\.path) == entries)
    #expect(scan.rows.filter(\.listed).allSatisfy { $0.present && $0.version == nil })
    #expect(scan.issues.count == 3)
    let helper = scan.rows[3]
    try scan.toggle(helper, in: root)
    let updated = DLLCompatibility.scan(in: root)
    #expect(updated.entries == entries.filter { $0 != helper.path })
    #expect(updated.issues.count == 2)
    let disabled = try #require(updated.rows.first { $0.id == helper.id })
    #expect(throws: CommunityError.integrity) { try updated.toggle(disabled, in: root) }
}

@Test("Session observations bind to exact executable, DLL contents and load order")
func localSessionHistory() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    try TestSupport.makeSyntheticClient(in: root)
    let list = try TestSupport.writeFile("dlls.txt", content: Data("a.dll\nb.dll".utf8), in: root)
    let dll = Data(TestSupport.makeSyntheticPE32Exe(isDLL: true))
    let a = try TestSupport.writeFile("a.dll", content: dll, in: root)
    _ = try TestSupport.writeFile("b.dll", content: dll, in: root)
    func current() throws -> ModSession { ModSession(try ClientInspector.inspect(clientRoot: root)) }
    let initial = try current()
    var history = ModHistory()
    history.record(initial, outcome: .exited)
    #expect(history.working.isEmpty)
    history.record(initial, outcome: .confirmed)
    history = try JSONDecoder().decode(ModHistory.self, from: JSONEncoder().encode(history))
    #expect(!history.requiresTrial(initial))
    try Data("b.dll\na.dll".utf8).write(to: list)
    let reversed = try current()
    #expect(history.requiresTrial(reversed))
    #expect(reversed.changes(from: initial) == ["DLL load order changed"])
    try (dll + Data([1])).write(to: a)
    let updated = try current()
    #expect(updated.changes(from: reversed) == ["a.dll changed"])
    let exe = root.appending(path: "WoW.exe")
    try (Data(contentsOf: exe) + Data([2])).write(to: exe)
    #expect(try current().changes(from: updated) == ["WoW.exe changed"])
    history.record(initial, outcome: .failed)
    #expect(history.requiresTrial(initial))
    #expect(history.working.isEmpty)
}

@Test("Import reader bounds PE32 descriptors and refuses invalid name pointers")
func dllImportNames() throws {
    var bytes = TestSupport.makeSyntheticPE32Exe(isDLL: true)
    TestSupport.putU32(&bytes, 0x98 + 92, 16)
    TestSupport.putU32(&bytes, 0x98 + 104, 0x1000)
    TestSupport.putU32(&bytes, 0x98 + 108, 40)
    TestSupport.putU32(&bytes, 0x178 + 12, 0x1000)
    TestSupport.putU32(&bytes, 0x178 + 16, 512)
    TestSupport.putU32(&bytes, 0x178 + 20, 512)
    TestSupport.putU32(&bytes, 512 + 12, 0x1040)
    bytes.replaceSubrange(576..<584, with: "Test.DLL".utf8)
    #expect(try PEInspector.parse(bytes).importedModules == ["test.dll"])
    TestSupport.putU32(&bytes, 512 + 12, .max)
    #expect(try PEInspector.parse(bytes).importedModules == nil)
}

@Test("Official VanillaFixes 1.5.3 FEX preflight, without executing any game or loader",
      .enabled(if: ProcessInfo.processInfo.environment["TORTOISE_LIVE_COMMUNITY"] == "1"))
func liveCommunityVanillaFixes() async throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    try TestSupport.makeSyntheticClient(in: root)
    let archive = root.appending(path: "vf.zip")
    let url = URL(string: "https://github.com/hannesmann/vanillafixes/releases/download/v1.5.3/vanillafixes-1.5.3.zip")!
    try await HTTPDownloader().download(url, to: archive, expectedSize: 74766)
    try #require(try SafeFS.sha256(ofFileAt: archive) == "72ea02aa34b61675d6f9ffc99fc64bc3d0c3e68e139f3f885eb04cac5167bc07")
    let result = try await ToolRunner.run(URL(filePath: "/usr/bin/ditto"),
        ["-x", "-k", archive.path, root.path], timeout: .seconds(30))
    try #require(result.succeeded)
    let scan = DLLCompatibility.scan(in: root)
    #expect(scan.loader.version == "1.5.3")
    #expect(scan.patcher.version == "1.5.3")
    #expect(scan.issues.contains { $0.contains("VanillaMultiMonitorFix") })
    let launcher = GameLauncher(paths: LauncherPaths(root: root), runtime: .fex)
    var options = LaunchOptions(useVanillaFixesIfPresent: true)
    #expect(throws: RuntimeError.self) { _ = try launcher.prepareClient(root, options: options, dryRun: true) }
    try Data("#VanillaMultiMonitorFix.dll\r\ntest.dll".utf8).write(to: root.appending(path: "dlls.txt"))
    let file = try TestSupport.writeFile("test.dll", content: Data(TestSupport.makeSyntheticPE32Exe(isDLL: true)), in: root)
    options.expectedMods = ModSession(try ClientInspector.inspect(clientRoot: root))
    let prepared = try launcher.prepareClient(root, options: options, dryRun: true)
    #expect(prepared.viaVanillaFixes)
    #expect(prepared.modSession == options.expectedMods)
    #expect(launcher.plan(for: root, client: prepared, x87: .none).arguments == ["VanillaFixes.exe"])
    try (Data(contentsOf: file) + Data([1])).write(to: file)
    #expect(throws: RuntimeError.self) { _ = try launcher.prepareClient(root, options: options, dryRun: true) }
}

@Test("Tweaked 7272 and VanillaFixes 1.5.3 require exact distinct file identities")
func tweakedClientAndLoader() {
    let game = "23c3aa49675dd71e30ab759c1d88f574dfa2721134aae8002399ff6af0dcb577"
    let loader = "228d7bb5e3b5b0c2062d6c5f40c38c2a173e4c80d8a5d9e4077be800431b48a3"
    #expect(ExeSignatureGate.evaluate(sha256: game, fileSize: 4_907_008) == .matchedProfile(ExeSignatureGate.tweaked7272))
    #expect(!ExeSignatureGate.allowsBinaryPatching(sha256: game, fileSize: 4_907_008))
    #expect(ExeSignatureGate.evaluate(sha256: game, fileSize: 4_907_009) == .unknownBinary(sha256: game, size: 4_907_009))
    let changed = String(game.dropLast()) + "8"
    #expect(ExeSignatureGate.evaluate(sha256: changed, fileSize: 4_907_008) == .unknownBinary(sha256: changed, size: 4_907_008))
    #expect(DLLCompatibility.release("vanillafixes", digest: loader, fileSize: 88_576) == "1.5.3")
    #expect(DLLCompatibility.release("vanillafixes", digest: loader, fileSize: 88_575) == nil)
    #expect(DLLCompatibility.release("vanillafixes", digest: game, fileSize: 88_576) == nil)
}

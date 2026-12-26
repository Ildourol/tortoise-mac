import Foundation
import Testing
@testable import TortoiseCore

@Suite("Phase 3 — Runtime, Display & Clean Vanilla Launch")
struct RuntimeAndLaunchTests {

    @Test("All pinned downloads are HTTPS-only, non-OctoWoW, and have 64-hex SHA-256")
    func pinnedDownloadsSafeAndClean() {
        let all: [PinnedDownload] = [.wineRuntime, .fexRuntime, .payloadDMG]
        for pin in all {
            #expect(OctoIsolation.isAllowedHTTPSDownload(pin.url))
            #expect(!OctoIsolation.isBlockedGameURL(pin.url))
            #expect(pin.mirrors.isEmpty)
            #expect(pin.sha256.count == 64)
            #expect(pin.sha256.allSatisfy { $0.isHexDigit })
            #expect(pin.size > 0)
        }
        // LGPL guardrail: FEX arm64 runtime must NEVER carry mirrors without full corresponding source.
        #expect(PinnedDownload.fexRuntime.mirrors.isEmpty)
        for kit in KitFile.all {
            #expect(kit.sha256.count == 64)
            #expect(kit.sha256.allSatisfy { $0.isHexDigit })
        }
    }

    @Test("Rosetta 2 and FEX use separate Wine directories and prefixes")
    func separateRuntimeAndPrefixDirectories() throws {
        let root = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = LauncherPaths(root: root)
        #expect(paths.wineDirectory(for: .rosetta) != paths.wineDirectory(for: .fex))
        #expect(paths.prefixDirectory(for: .rosetta) != paths.prefixDirectory(for: .fex))
        #expect(paths.wineDirectory(for: .rosetta).lastPathComponent == "wine-r17")
        #expect(paths.wineDirectory(for: .fex).lastPathComponent == "wine-fex-r18")
    }

    @Test("validateHost enforces Apple Silicon and macOS 26.5+ for FEX")
    func validateHostCapabilities() {
        let intel = HostPlatform.CapabilityReport(isAppleSilicon: false, macOSVersion: "15.4.0", rosettaInstalled: false, fexSupported: false)
        #expect(throws: RuntimeError.notAppleSilicon) {
            try RuntimeInstaller.validateHost(for: .rosetta, capabilities: intel)
        }
        let noRosetta = HostPlatform.CapabilityReport(isAppleSilicon: true, macOSVersion: "15.4.0", rosettaInstalled: false, fexSupported: false)
        #expect(throws: RuntimeError.rosettaMissing) {
            try RuntimeInstaller.validateHost(for: .rosetta, capabilities: noRosetta)
        }
        #expect(throws: RuntimeError.fexUnsupported("15.4.0")) {
            try RuntimeInstaller.validateHost(for: .fex, capabilities: noRosetta)
        }
        let modern = HostPlatform.CapabilityReport(isAppleSilicon: true, macOSVersion: "26.5.0", rosettaInstalled: false, fexSupported: true)
        #expect(throws: Never.self) {
            try RuntimeInstaller.validateHost(for: .fex, capabilities: modern)
        }
    }

    @Test("DisplayOptions defaults, Retina plan, window modes, battery FPS limit, and Codable compat")
    func displayOptionsBehavior() throws {
        let retina = DisplayInfo(pixelWidth: 2560, pixelHeight: 1664, pointWidth: 1280, pointHeight: 832)
        let std = DisplayInfo(pixelWidth: 1920, pixelHeight: 1080, pointWidth: 1920, pointHeight: 1080)
        var opts = DisplayOptions()
        #expect(opts.usesRetina(on: retina))
        #expect(!opts.usesRetina(on: std))
        #expect(opts.matchedResolution(for: retina) == "2560x1664")
        #expect(opts.matchedResolution(for: std) == "1920x1080")

        opts.windowMode = .windowed
        let plan = opts.plan(for: retina)
        #expect(plan.retina == true)
        #expect(plan.config.contains { $0.name == "gxResolution" && $0.value == "2560x1664" })
        #expect(plan.config.contains { $0.name == "gxWindow" && $0.value == "1" })
        #expect(plan.config.contains { $0.name == "gxMaximize" && $0.value == "0" })

        opts.frameRateLimit = 60
        opts.limitOnBatteryOnly = true
        #expect(opts.frameRateLimit(onBattery: false) == 0)
        #expect(opts.frameRateLimit(onBattery: true) == 60)

        #expect(DisplayOptions.Colors.accurate.mtld3dColorSpace == "accurate")
        #expect(DisplayOptions.Colors.vivid.mtld3dColorSpace == "passthrough")
        #expect(DisplayOptions.HUDPosition.topCenter.rawValue == "topcenter")

        let legacyJSON = Data(#"{"windowMode":"game","resolution":"matchDisplay","retina":"automatic"}"#.utf8)
        let decoded = try JSONDecoder().decode(DisplayOptions.self, from: legacyJSON)
        #expect(decoded.colors == .vivid)
        #expect(decoded.hudPosition == .topCenter)
        #expect(decoded.frameRateLimit == 0)
        #expect(decoded.limitOnBatteryOnly == false)
    }

    @Test("Clean vanilla preparation launches WoW.exe untouched without Octo artifacts")
    func cleanVanillaPrepareClient() throws {
        let client = try TestSupport.makeTempDirectory()
        let home = try TestSupport.makeTempDirectory()
        defer {
            try? FileManager.default.removeItem(at: client)
            try? FileManager.default.removeItem(at: home)
        }
        try TestSupport.makeSyntheticClient(in: client)
        _ = try TestSupport.writeFile("dlls.txt", content: Data("twdiscord.dll".utf8), in: client)
        _ = try TestSupport.writeFile("WDB/itemcache.wdb", content: Data("stale".utf8), in: client)

        let launcher = GameLauncher(paths: LauncherPaths(root: home), runtime: .rosetta)
        let prepared = try launcher.prepareClient(client, options: LaunchOptions())

        #expect(prepared.executable == "WoW.exe")
        #expect(prepared.renderer == .mtld3d)
        #expect(!prepared.viaVanillaFixes)
        #expect(prepared.cache == .skipped)
        #expect(SafeFileInfo(lstatAt: client.appending(path: "WDB/itemcache.wdb"))?.isRegularFile == true)
        #expect(GameLauncher.clearCache(in: client) == .cleared)
        #expect(!FileManager.default.fileExists(atPath: client.appending(path: "WoW_Octo.exe").path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: client.appending(path: "d3d9.dll").path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: client.appending(path: "mods/winerosetta.dll").path(percentEncoded: false)))
        #expect(DllsTxt.load(from: client).activeEntries == ["twdiscord.dll"])
    }

    @Test("prepareClient applies ServerProfile with realmlist + Config.wtf backups before launch")
    func prepareClientProtectsRealmlist() throws {
        let client = try TestSupport.makeTempDirectory()
        let home = try TestSupport.makeTempDirectory()
        defer {
            try? FileManager.default.removeItem(at: client)
            try? FileManager.default.removeItem(at: home)
        }
        try TestSupport.makeSyntheticClient(in: client, realmlist: "set realmlist example.invalid\r\nset patchlist patch.example.invalid\r\n")
        let profile = ServerProfile(name: "Local Test", host: "192.0.2.10", authPort: 3724, clientDirectory: client)
        let launcher = GameLauncher(paths: LauncherPaths(root: home), runtime: .rosetta)
        let prepared = try launcher.prepareClient(client, options: LaunchOptions(serverProfile: profile))

        #expect(prepared.executable == "WoW.exe")
        let audit = try RealmlistManager.audit(in: client, expectedProfile: profile)
        #expect(audit.matchesProfile == true)
        #expect(!audit.hasOctoOverride)
        #expect(FileManager.default.fileExists(atPath: RealmlistManager.originalRealmlistBackupURL(in: client).path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: RealmlistManager.originalConfigBackupURL(in: client).path(percentEncoded: false)))
    }

    @Test("FEX defaults to MTLd3D and strips DYLD_FALLBACK_LIBRARY_PATH / X87_SIDECAR_PATH")
    func launchPlanEnvRosettaVsFEX() throws {
        let client = try TestSupport.makeTempDirectory()
        let home = try TestSupport.makeTempDirectory()
        defer {
            try? FileManager.default.removeItem(at: client)
            try? FileManager.default.removeItem(at: home)
        }
        let paths = LauncherPaths(root: home)
        let display = DisplayOptions(colors: .accurate, hudPosition: .bottomLeft, frameRateLimit: 60)

        let rosetta = GameLauncher(paths: paths, runtime: .rosetta)
        let cleanBase = rosetta.baseEnvironment(from: ["DXVK_ASYNC": "99", "MTLD3D_CONFIG": "bad", "FEX_HOSTFEATURES": "bad", "PATH": "/usr/bin"])
        #expect(cleanBase["DXVK_ASYNC"] == nil)
        #expect(cleanBase["MTLD3D_CONFIG"] == nil)
        #expect(cleanBase["FEX_HOSTFEATURES"] == nil)
        #expect(cleanBase["DYLD_FALLBACK_LIBRARY_PATH"] != nil)

        let mtlPlan = rosetta.plan(for: client, client: PreparedClient(renderer: .mtld3d), x87: .sidecar, metalHUD: true, display: display)
        #expect(mtlPlan.environment["WINEDLLOVERRIDES"] == "d3d9=b;mshtml=;mscoree=")
        #expect(mtlPlan.environment["MTLD3D_CONFIG"] == "color.space=accurate;present.maxFps=60")
        #expect(mtlPlan.environment["MTL_HUD_ENABLED"] == "1")
        #expect(mtlPlan.environment["MTL_HUD_ALIGNMENT"] == "bottomleft")
        #expect(mtlPlan.environment["X87_SIDECAR_PATH"] != nil)
        #expect(mtlPlan.arguments == ["WoW.exe"])

        let dxvkPlan = rosetta.plan(for: client, client: PreparedClient(renderer: .dxvk), x87: .none, metalHUD: false, display: display)
        #expect(dxvkPlan.environment["WINEDLLOVERRIDES"] == "d3d9=n,b;mshtml=;mscoree=")
        #expect(dxvkPlan.environment["DXVK_ASYNC"] == "1")
        #expect(dxvkPlan.environment["DXVK_FRAME_RATE"] == "60")
        #expect(dxvkPlan.environment["VK_DRIVER_FILES"]?.hasSuffix("MoltenVK_icd.json") == true)
        #expect(dxvkPlan.environment["X87_SIDECAR_PATH"] == nil)

        let fex = GameLauncher(paths: paths, runtime: .fex)
        let fexBase = fex.baseEnvironment(from: ["PATH": "/usr/bin"])
        #expect(fexBase["DYLD_FALLBACK_LIBRARY_PATH"] == nil)
        let fexPlan = fex.plan(for: client, client: PreparedClient(renderer: .mtld3d), x87: .sidecar, metalHUD: false, display: display)
        #expect(fexPlan.environment["FEX_HOSTFEATURES"] == "disableafp")
        #expect(fexPlan.environment["X87_SIDECAR_PATH"] == nil)
    }

    @Test("VanillaFixes is strictly opt-in even when present")
    func vanillaFixesOptIn() throws {
        let client = try TestSupport.makeTempDirectory()
        let home = try TestSupport.makeTempDirectory()
        defer {
            try? FileManager.default.removeItem(at: client)
            try? FileManager.default.removeItem(at: home)
        }
        try TestSupport.makeSyntheticClient(in: client)
        _ = try TestSupport.writeFile("VanillaFixes.exe", content: Data("vf".utf8), in: client)
        _ = try TestSupport.writeFile("dlls.txt", content: Data("twdiscord.dll\r\n".utf8), in: client)

        let launcher = GameLauncher(paths: LauncherPaths(root: home), runtime: .rosetta)
        let defaultPrep = try launcher.prepareClient(client, options: LaunchOptions(useVanillaFixesIfPresent: false))
        #expect(!defaultPrep.viaVanillaFixes)
        #expect(launcher.plan(for: client, client: defaultPrep, x87: .none).arguments == ["WoW.exe"])

        let optedIn = try launcher.prepareClient(client, options: LaunchOptions(useVanillaFixesIfPresent: true))
        #expect(optedIn.viaVanillaFixes)
        #expect(optedIn.vanillaFixesWillAsk)
        #expect(launcher.plan(for: client, client: optedIn, x87: .none).arguments == ["VanillaFixes.exe", "WoW.exe"])
    }

    @Test("runtimesRunning, crashSummary, and MacCrashReport parsing")
    func diagnosticsAndCrashParsing() throws {
        let paths = LauncherPaths(root: URL(filePath: "/tmp/tortoise-test-home"))
        let ps = """
        /tmp/tortoise-test-home/Runtime/wine-r17/bin/wineserver
        /usr/bin/login
        """
        #expect(GameLauncher.runtimesRunning(in: ps, paths: paths) == [.rosetta])

        let err = """
        Program: C:\\WoW\\WoW.exe
        ERROR #132 (0x85100084) Fatal Exception
        Exception: 0xC0000005 (ACCESS_VIOLATION)
        WoWBuild: 5875
        """
        let summary = GameLauncher.crashSummary(err)
        #expect(summary.contains("ERROR #132"))
        #expect(!summary.contains("Program:"))
        #expect(!summary.contains("WoWBuild"))

        let ips = """
        {"bug_type":"309","is_simulated":false}
        {"procPath":"/tmp/tortoise-test-home/Runtime/wine-r17/bin/wine","procName":"wine","exception":{"type":"EXC_BAD_ACCESS","signal":"SIGSEGV"},"faultingThread":0,"threads":[{"name":"main","frames":[{"imageIndex":0}]}],"usedImages":[{"name":"mtld3d.so"}]}
        """
        let parsed = MacCrashReport.parse(Data(ips.utf8), file: "wine.ips", runtime: paths.runtimeDirectory)
        #expect(parsed?.process == "wine")
        #expect(parsed?.image == "mtld3d.so")
        #expect(parsed?.exception == "EXC_BAD_ACCESS (SIGSEGV)")
    }

    @Test("RuntimeInstaller reports downloadSize accurately when missing")
    func runtimeInstallerDownloadSize() throws {
        let home = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        let installer = RuntimeInstaller(paths: LauncherPaths(root: home))
        #expect(!installer.wineInstalled)
        #expect(!installer.fexInstalled)
        #expect(installer.downloadSize(runtime: .rosetta, includeKit: false) == PinnedDownload.wineRuntime.size)
        #expect(installer.downloadSize(runtime: .rosetta, includeKit: true) == PinnedDownload.wineRuntime.size + PinnedDownload.payloadDMG.size)
        #expect(installer.downloadSize(runtime: .fex) == PinnedDownload.fexRuntime.size)
    }
}

@Test("FEX uses KosmicKrisp without a Rosetta sidecar and preserves other DLLs")
func fexGraphics() throws {
    let dir = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    try TestSupport.makeSyntheticClient(in: dir)
    let launcher = GameLauncher(paths: LauncherPaths(root: dir))
    let existing = try TestSupport.writeFile("d3d9.dll", content: Data([42]), in: dir)
    #expect(throws: RuntimeError.self) {
        try launcher.prepareClient(dir, options: LaunchOptions(renderer: .dxvk))
    }
    #expect(try Data(contentsOf: existing) == Data([42]))
    let options = DisplayOptions.recommended(memory: 8 << 30)
    #expect(options.frameRateLimit(onBattery: false) == 60)
    #expect(DisplayOptions.recommended(memory: 16 << 30).frameRateLimit(onBattery: false) == 0)
    let env = launcher.plan(for: dir, client: PreparedClient(renderer: .dxvk), x87: .none, metalHUD: true, display: options).environment
    #expect(env["VK_DRIVER_FILES"]?.hasSuffix("KosmicKrisp_icd.json") == true)
    #expect(env["DXVK_SHADER_CACHE_PATH"] != nil)
    #expect(env["MTL_HUD_ENABLED"] == "1")
    #expect(env["X87_SIDECAR_PATH"] == nil)
}

@Test("Incomplete prefixes and symlinked runtime removal targets fail closed")
func incompletePrefix() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let paths = LauncherPaths(root: root)
    let launcher = GameLauncher(paths: paths)
    _ = try TestSupport.writeFile("Prefix-FEX/system.reg", content: Data([1]), in: root)
    _ = try TestSupport.writeFile("Prefix-FEX/drive_c/example", content: Data([1]), in: root)
    #expect(!launcher.prefixReady)
    try FileManager.default.createSymbolicLink(at: paths.runtimeDirectory, withDestinationURL: paths.fexPrefixDirectory)
    #expect(throws: SafeFSError.self) {
        try RuntimeInstaller(paths: paths).removeFEX(resetPrefix: false)
    }
}

@Test("A partial download may not be a symbolic link")
func partialSymlink() async throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let victim = try TestSupport.writeFile("existing", content: Data([42]), in: root)
    let file = root.appending(path: "archive")
    let link = file.appendingPathExtension("part")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: victim)
    let size = try #require(SafeFileInfo(lstatAt: link)?.size)
    await #expect(throws: SafeFSError.self) {
        try await HTTPDownloader().download(PinnedDownload.fexRuntime.url, to: file, expectedSize: size)
    }
    #expect(try Data(contentsOf: victim) == Data([42]))
}

@Test("Live FEX first install, corruption repair and Wine boot", .enabled(if: ProcessInfo.processInfo.environment["TORTOISE_LIVE_FEX"] == "1"))
func liveFEXSetup() async throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let paths = LauncherPaths(root: root)
    let installer = RuntimeInstaller(paths: paths)
    try await installer.installFEX()
    try #require(installer.verifiedFEX())
    let library = paths.wineDirectory(for: .fex).appending(path: "lib/wine/aarch64-unix/libwow64fex_macos.so")
    try Data([0]).write(to: library)
    try #require(!installer.verifiedFEX())
    try await installer.installFEX()
    try #require(installer.verifiedFEX())
    let launcher = GameLauncher(paths: paths)
    try await launcher.ensurePrefix()
    #expect(launcher.prefixReady)
    let screen = DisplayInfo(pixelWidth: 1280, pixelHeight: 720, pointWidth: 1280, pointHeight: 720)
    var options = DisplayOptions(resolution: .game)
    for enabled in [false, true] {
        options.rawMouse = enabled
        _ = try await launcher.matchDisplay(screen, options: options, for: root)
        #expect(launcher.macDriverSettings().rawMouse == enabled)
    }
}

@Test("Planning FEX DXVK preserves client files and respects the graphics budget")
func previewRenderer() throws {
    let dir = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    try TestSupport.makeSyntheticClient(in: dir)
    let cache = try TestSupport.writeFile("WDB/test.wdb", content: Data([1]), in: dir)
    let launcher = GameLauncher(paths: LauncherPaths(root: dir))
    let options = LaunchOptions(renderer: .dxvk, clearWDBBeforeLaunch: true)
    let prepared = try launcher.prepareClient(dir, options: options, dryRun: true)
    #expect(prepared.renderer == .dxvk)
    #expect(SafeFileInfo(lstatAt: dir.appending(path: "d3d9.dll")) == nil)
    #expect(try Data(contentsOf: cache) == Data([1]))
    let display = DisplayOptions.recommended(memory: 16 << 30, graphicsBudget: 5 << 30)
    #expect(display.retina == .off)
}

@Test("DisplayOptions.recommended handles graphicsBudget > 6 GiB, memory <= 8 GiB, and graphicsBudget == 0")
func displayOptionsRecommendedMatrix() {
    let highBudget = DisplayOptions.recommended(memory: 16 << 30, graphicsBudget: 8 << 30)
    #expect(highBudget.limitOnBatteryOnly == true)
    #expect(highBudget.frameRateLimit == 60)
    #expect(highBudget.retina == .automatic)

    let lowMemory = DisplayOptions.recommended(memory: 8 << 30, graphicsBudget: nil)
    #expect(lowMemory.retina == .off)
    #expect(lowMemory.frameRateLimit == 60)
    #expect(lowMemory.limitOnBatteryOnly == false)

    let zeroBudget = DisplayOptions.recommended(memory: 16 << 30, graphicsBudget: 0)
    #expect(zeroBudget.limitOnBatteryOnly == true)
    #expect(zeroBudget.frameRateLimit == 60)
    #expect(zeroBudget.retina == .automatic)
}

@Test("RuntimeInstaller.removeFEX moves Prefix-FEX or Runtime/wine-fex-r18 to Trash")
func removeFEXMovesTargetsToTrash() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let paths = LauncherPaths(root: root)
    let installer = RuntimeInstaller(paths: paths)

    _ = try TestSupport.writeFile("Prefix-FEX/system.reg", content: Data([1]), in: root)
    _ = try TestSupport.writeFile("Runtime/wine-fex-r18/bin/wine", content: Data([2]), in: root)

    try installer.removeFEX(resetPrefix: true)
    #expect(SafeFileInfo(lstatAt: paths.fexPrefixDirectory) == nil)
    #expect(SafeFileInfo(lstatAt: paths.wineDirectory(for: .fex))?.isDirectory == true)

    try installer.removeFEX(resetPrefix: false)
    #expect(SafeFileInfo(lstatAt: paths.wineDirectory(for: .fex)) == nil)

    // Calling again when already absent is a clean no-op.
    #expect(throws: Never.self) {
        try installer.removeFEX(resetPrefix: false)
    }
}

@Test("FEX DXVK prepareClient refuses to overwrite mismatched d3d9.dll and dryRun mutates nothing")
func fexDXVKRefusalAndDryRun() throws {
    let client = try TestSupport.makeTempDirectory()
    let home = try TestSupport.makeTempDirectory()
    defer {
        try? FileManager.default.removeItem(at: client)
        try? FileManager.default.removeItem(at: home)
    }
    try TestSupport.makeSyntheticClient(in: client)
    let launcher = GameLauncher(paths: LauncherPaths(root: home), runtime: .fex)

    // dryRun: true with no d3d9.dll and no dxvk32.dll does not write d3d9.dll
    let dry = try launcher.prepareClient(client, options: LaunchOptions(renderer: .dxvk), dryRun: true)
    #expect(dry.renderer == .dxvk)
    #expect(SafeFileInfo(lstatAt: client.appending(path: "d3d9.dll")) == nil)

    // dryRun: true validates dxvk32.dll if present and mutates nothing on mismatch
    let badDXVK = launcher.wineDirectory.appending(path: "dxvk32.dll")
    try FileManager.default.createDirectory(at: badDXVK.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("bad-dxvk".utf8).write(to: badDXVK)
    #expect(throws: RuntimeError.self) {
        _ = try launcher.prepareClient(client, options: LaunchOptions(renderer: .dxvk), dryRun: true)
    }
    #expect(SafeFileInfo(lstatAt: client.appending(path: "d3d9.dll")) == nil)
    try? FileManager.default.removeItem(at: badDXVK)

    // Existing unrecognized d3d9.dll is never overwritten on dryRun: true or dryRun: false
    let existing = try TestSupport.writeFile("d3d9.dll", content: Data("custom-d3d9".utf8), in: client)
    #expect(throws: RuntimeError.self) {
        _ = try launcher.prepareClient(client, options: LaunchOptions(renderer: .dxvk), dryRun: true)
    }
    #expect(throws: RuntimeError.self) {
        _ = try launcher.prepareClient(client, options: LaunchOptions(renderer: .dxvk), dryRun: false)
    }
    #expect(try Data(contentsOf: existing) == Data("custom-d3d9".utf8))
}

@Test("LaunchOptions defaults clearWDBBeforeLaunch to false and prepareClient respects it")
func clearWDBDefaultAndOptIn() throws {
    let defaults = LaunchOptions()
    #expect(defaults.clearWDBBeforeLaunch == false)

    let client = try TestSupport.makeTempDirectory()
    let home = try TestSupport.makeTempDirectory()
    defer {
        try? FileManager.default.removeItem(at: client)
        try? FileManager.default.removeItem(at: home)
    }
    try TestSupport.makeSyntheticClient(in: client)
    let wdbFile = try TestSupport.writeFile("WDB/itemcache.wdb", content: Data("cache".utf8), in: client)

    let launcher = GameLauncher(paths: LauncherPaths(root: home), runtime: .fex)
    let skipped = try launcher.prepareClient(client, options: defaults, dryRun: false)
    #expect(skipped.cache == .skipped)
    #expect(SafeFileInfo(lstatAt: wdbFile)?.isRegularFile == true)

    let cleared = try launcher.prepareClient(client, options: LaunchOptions(clearWDBBeforeLaunch: true), dryRun: false)
    #expect(cleared.cache == .cleared)
    #expect(SafeFileInfo(lstatAt: client.appending(path: "WDB")) == nil)
}

@Test("DXVK publication preserves a custom DLL created after staging")
func dxvkExclusiveInstall() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let staged = try TestSupport.writeFile("staged.dll", content: Data("new".utf8), in: root)
    let target = try TestSupport.writeFile("d3d9.dll", content: Data("custom".utf8), in: root)
    #expect(throws: (any Error).self) {
        try GameLauncher.installStagedDXVK(from: staged, to: target)
    }
    #expect(try Data(contentsOf: target) == Data("custom".utf8))
    try FileManager.default.removeItem(at: target)
    try GameLauncher.installStagedDXVK(from: staged, to: target)
    #expect(try Data(contentsOf: target) == Data("new".utf8))
}

@Test("Display defaults migrate and DXVK controls stay isolated from Metal")
func graphicsControls() throws {
    let dir = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let launcher = GameLauncher(paths: LauncherPaths(root: dir))
    var display = try JSONDecoder().decode(DisplayOptions.self, from: Data(#"{"frameRateLimit":40,"retina":"on"}"#.utf8))
    #expect(display.rawMouse && display.shaderCache)
    let initial = launcher.plan(for: dir, client: PreparedClient(renderer: .dxvk), x87: .none, display: display).environment
    #expect(initial["DXVK_CONFIG"]?.contains("enlargeHardwareCursor = 2") == true)
    #expect(initial["DXVK_FRAME_RATE"] == "40")
    #expect(initial["DXVK_SHADER_CACHE_PATH"]?.hasPrefix("Z:\\") == true)
    display.shaderCache = false
    display.cursor = .triple
    display.pacing = .smooth
    display.rawMouse = false
    let data = try JSONEncoder().encode(display)
    #expect(try JSONDecoder().decode(DisplayOptions.self, from: data) == display)
    let env = launcher.plan(for: dir, client: PreparedClient(renderer: .dxvk), x87: .none, display: display).environment
    #expect(env["DXVK_SHADER_CACHE"] == "0")
    #expect(env["DXVK_PIPELINE_STATE_CACHE"] == "0")
    #expect(env["DXVK_SHADER_CACHE_PATH"] == nil)
    #expect(env["DXVK_CONFIG"]?.contains("maxFrameLatency = 2") == true)
    #expect(env["DXVK_CONFIG"]?.contains("enlargeHardwareCursor = 3") == true)
    let metal = launcher.plan(for: dir, client: PreparedClient(renderer: .mtld3d), x87: .none, display: display).environment
    #expect(!metal.keys.contains { $0.hasPrefix("DXVK_") })
}

@Test("Hardware defaults respect chip, display and memory limits")
func hardwareDefaults() {
    #expect(DisplayOptions.recommended(memory: 16 << 30, chip: "Apple M1").retina == .off)
    #expect(DisplayOptions.recommended(memory: 16 << 30, chip: "Apple M4", refreshHz: 120).frameRateLimit == 90)
    #expect(DisplayOptions.recommended(memory: 32 << 30, chip: "Apple M3 Pro", refreshHz: 120).frameRateLimit == 120)
    #expect(DisplayOptions.recommended(memory: 32 << 30, chip: "Apple M3 Pro", refreshHz: 60).frameRateLimit == 60)
    #expect(DisplayOptions.recommended(memory: 8 << 30, chip: "Apple M4", refreshHz: 120).retina == .off)
}

@Test("Large launch logs retain complete recent lines within the memory budget")
func boundedLaunchLog() throws {
    let dir = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let launcher = GameLauncher(paths: LauncherPaths(root: dir))
    try FileManager.default.createDirectory(at: launcher.logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try (Data(repeating: 65, count: 300000) + Data("\nlast line\n".utf8)).write(to: launcher.logURL)
    #expect(launcher.logTail() == "last line")
}

@Test("Graphics presets preserve input and cache preferences and respect display limits")
func graphicsPresets() {
    var options = DisplayOptions(resolution: .game, limitOnBatteryOnly: true)
    options.rawMouse = false
    options.shaderCache = false
    options.cursor = .triple
    for preset in DisplayOptions.Preset.allCases {
        let result = options.applying(preset, refreshHz: 60)
        #expect(result.frameRateLimit <= 60)
        #expect(!result.limitOnBatteryOnly)
        #expect(result.cursor == .triple)
        #expect(!result.rawMouse)
        #expect(!result.shaderCache)
        #expect(result.resolution == .matchDisplay)
    }
    #expect(options.applying(.performance, refreshHz: 120).frameRateLimit == 120)
    #expect(options.applying(.ultra, refreshHz: 120).retina == .automatic)
    #expect(options.applying(.battery, refreshHz: 120).frameRateLimit == 30)
}

@Test("Performance summary distinguishes battery-only targets and active renderer")
func performanceLabels() {
    let options = DisplayOptions(frameRateLimit: 60, limitOnBatteryOnly: true)
    let battery = options.performanceSummary(renderer: .dxvk, onBattery: true)
    #expect(battery.contains("60 FPS"))
    #expect(battery.contains("Cache on"))
    let plugged = options.performanceSummary(renderer: .automatic, onBattery: false)
    #expect(plugged.contains("Uncapped"))
    #expect(!plugged.contains("Cache on"))
    #expect(PEInspector.readASCII(at: Int.max, maxLength: 2, in: [65]) == nil)
}

@Test("FEX uses the VanillaFixes module directory and direct mode bypasses the loader")
func vanillaDefaultPath() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let launcher = GameLauncher(paths: LauncherPaths(root: root), runtime: .fex)
    let game = root.appending(path: "Turtle WoW")
    func plan(_ enabled: Bool, _ file: String = "WoW.exe") -> LaunchPlan {
        launcher.plan(for: game, client: PreparedClient(executable: file, renderer: .mtld3d, viaVanillaFixes: enabled), x87: .none)
    }
    #expect(plan(true).arguments == ["VanillaFixes.exe"])
    #expect(plan(true).workingDirectory == game.standardizedFileURL)
    #expect(plan(true).environment["WINEDEBUG"] == "-all,err+all")
    #expect(plan(false).arguments == ["WoW.exe"])
    #expect(plan(false).environment["WINEDEBUG"] == "-all")
    #expect(plan(true, "Alternate.exe").arguments == ["VanillaFixes.exe", "Alternate.exe"])
}

@Test("A blocked launch replaces stale diagnostics and preserves the previous attempt")
func blockedLaunchDiagnostics() throws {
    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let launcher = GameLauncher(paths: LauncherPaths(root: root))
    try launcher.recordBlockedLaunch("old attempt", vanillaFixes: false)
    try launcher.recordBlockedLaunch("missing /Users/sample/Game/test.dll", vanillaFixes: true)
    #expect(launcher.logTail().contains("VanillaFixes requested"))
    #expect(!launcher.logTail().contains("sample"))
    #expect(!launcher.logTail().contains("old attempt"))
    #expect(try String(contentsOf: launcher.earlierLogURLs[0], encoding: .utf8).contains("old attempt"))
    launcher.recordSessionEnd(status: 2, elapsed: 9, userQuit: false, crash: false)
    #expect(launcher.logTail().contains("launcher status 2"))
    #expect(GameLauncher.vanillaExitMessage(status: 2, elapsed: 22)?.contains("cancelled") == true)
    #expect(GameLauncher.vanillaExitMessage(status: 0, elapsed: 6) != nil)
    #expect(GameLauncher.vanillaExitMessage(status: 0, elapsed: 30) == nil)
    #expect(GameLauncher.vanillaExitMessage(status: 1, elapsed: 30) != nil)
}

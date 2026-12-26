#if os(macOS)
import Darwin
#endif
import CryptoKit
import Foundation

public enum Renderer: String, Codable, Sendable, CaseIterable {
    /// Uses D9VK only when a pinned D9VK `d3d9.dll` is present/deployed; otherwise MTLd3D (builtin).
    case automatic
    /// D9VK 1.10.3 over MoltenVK (Rosetta 2 runtime only; falls back to MTLd3D if unavailable).
    case dxvk
    /// MTLd3D: Direct3D 9 translated straight to Metal (builtin in Wine r17 & FEX r18).
    case mtld3d
}

public enum X87Engine: String, Codable, Sendable {
    case sidecar, none
}

/// Controls whether Tortoise places `d3d9.dll` (D9VK 1.10.3) into the client folder (`P3-02`).
public enum D9VKPolicy: String, Codable, Sendable, CaseIterable {
    /// Default for clean vanilla Turtle WoW `1.18.1-7272`: never modify client folder; use builtin MTLd3D.
    case none
    /// Use `d3d9.dll` if the user already has the exact pinned D9VK build in their client folder.
    case useExistingIfPinned
    /// Opt-in: back up any existing `d3d9.dll` and copy the SHA-256-verified D9VK from Tortoise's kit.
    case deployFromKit
}

/// Controls whether Tortoise places `mods/winerosetta.dll` into the client folder (`P3-08`).
public enum WineRosettaPolicy: String, Codable, Sendable, CaseIterable {
    /// Default for clean vanilla Turtle WoW `1.18.1-7272`: do not add `mods/winerosetta.dll` or edit `dlls.txt`.
    case none
    /// Opt-in (Rosetta 2 only): copy SHA-256-verified `winerosetta.dll` to `mods/` and load it first in `dlls.txt`.
    case deployToMods
}

/// Launch configuration for a clean vanilla Turtle WoW `1.18.1-7272` client.
/// All OctoWoW-specific patching (`OctoExe`, `ExeTweaks`, `transmogfix.dll`, `OctoLogin.dll`) is excluded.
public struct LaunchOptions: Sendable, Equatable {
    public var renderer: Renderer
    public var d9vkPolicy: D9VKPolicy
    public var wineRosettaPolicy: WineRosettaPolicy
    /// Off by default because clean Turtle WoW `1.18.1-7272` does NOT ship `VanillaFixes.exe`.
    public var expectedMods: ModSession?
    public var helperTrial: ClientInspectionReport?
    public var useVanillaFixesIfPresent: Bool
    /// Clears `<client>/WDB` before launch to prevent stale server-cache crashes.
    public var clearWDBBeforeLaunch: Bool
    /// Optional server profile applied & verified before launch via `RealmlistManager`.
    public var serverProfile: ServerProfile?

    public init(
        renderer: Renderer = .automatic,
        d9vkPolicy: D9VKPolicy = .none,
        wineRosettaPolicy: WineRosettaPolicy = .none,
        useVanillaFixesIfPresent: Bool = false,
        helperTrial: ClientInspectionReport? = nil,
        expectedMods: ModSession? = nil,
        clearWDBBeforeLaunch: Bool = false,
        serverProfile: ServerProfile? = nil
    ) {
        self.helperTrial = helperTrial
        self.expectedMods = expectedMods
        self.renderer = renderer
        self.d9vkPolicy = d9vkPolicy
        self.wineRosettaPolicy = wineRosettaPolicy
        self.useVanillaFixesIfPresent = useVanillaFixesIfPresent
        self.clearWDBBeforeLaunch = clearWDBBeforeLaunch
        self.serverProfile = serverProfile
    }
}

public struct PreparedClient: Sendable, Equatable {
    public let executable: String
    public let renderer: Renderer
    public let viaVanillaFixes: Bool
    public let exeSignature: ExeSignatureGate.Decision
    public var modSession: ModSession?
    public var notes: [String]
    public var vanillaFixesWillAsk: Bool
    public var cache: Cache

    public enum Cache: Sendable, Equatable {
        case cleared
        case absent
        case skipped
        case notCleared(String)
    }

    public var cacheLine: String {
        switch cache {
        case .cleared: "WDB folder: cleared before this start"
        case .absent: "WDB folder: none to clear"
        case .skipped: "WDB folder: left intact (disabled by option)"
        case .notCleared(let why): "WDB folder: couldn't be cleared (\(why))"
        }
    }

    public init(
        executable: String = "WoW.exe",
        renderer: Renderer,
        viaVanillaFixes: Bool = false,
        exeSignature: ExeSignatureGate.Decision = .unknownBinary(sha256: "", size: 0),
        modSession: ModSession? = nil,
        notes: [String] = [],
        vanillaFixesWillAsk: Bool = false,
        cache: Cache = .absent
    ) {
        self.executable = executable
        self.renderer = renderer
        self.viaVanillaFixes = viaVanillaFixes
        self.exeSignature = exeSignature
        self.modSession = modSession
        self.notes = notes
        self.vanillaFixesWillAsk = vanillaFixesWillAsk
        self.cache = cache
    }
}

public struct LaunchPlan: Sendable, Equatable {
    public let executable: URL
    public let arguments: [String]
    public let environment: [String: String]
    public let workingDirectory: URL

    public init(executable: URL, arguments: [String], environment: [String: String], workingDirectory: URL) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.workingDirectory = workingDirectory
    }
}

/// Launches a clean user-supplied Turtle WoW `1.18.1-7272` client through Wine on Apple Silicon.
/// Derived from `upstream/octomac/Sources/OctoCore/GameLauncher.swift` with zero OctoWoW dependencies:
/// - Launches clean `WoW.exe` directly (never builds `WoW_Octo.exe`, never applies unverified binary patches)
/// - Never strips `transmogfix.dll` or touches `twdiscord.dll` / `twloader.dll` / `TurtleWoW.exe` / `TWPatcher.exe`
/// - Enforces `RealmlistManager` backup + OctoWoW override check when a `ServerProfile` is supplied
/// - Keeps D9VK, `winerosetta.dll`, and `VanillaFixes.exe` strictly opt-in
public struct GameLauncher: Sendable {
    public static let winerosettaEntry = "mods/winerosetta.dll"
    public static let earlierLogs = 4
    public static let maxCrashLogBytes: Int64 = 4 << 20

    public var paths: LauncherPaths
    public var runtime: WineRuntime

    public init(paths: LauncherPaths = LauncherPaths(), runtime: WineRuntime = .fex) {
        self.paths = paths
        self.runtime = runtime
    }

    public var wineDirectory: URL { paths.wineDirectory(for: runtime) }
    public var wineLoader: URL { wineDirectory.appending(path: "bin/wine", directoryHint: .notDirectory) }
    public var wineServer: URL { wineDirectory.appending(path: "bin/wineserver", directoryHint: .notDirectory) }
    public var prefixDirectory: URL { paths.prefixDirectory(for: runtime) }
    public var logURL: URL { paths.launchLogURL }

    public var earlierLogURLs: [URL] {
        (1...Self.earlierLogs).map {
            paths.logsDirectory.appending(path: "last-launch.\($0).log", directoryHint: .notDirectory)
        }
    }

    // MARK: - Environment

    /// Builds a clean Wine environment by stripping steering variables that could hijack Wine,
    /// renderers, or x87 translation.
    public func baseEnvironment(from source: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        let steeringPrefixes = [
            "WINE", "DYLD_", "DXVK_", "MVK_", "VK_", "MTL_", "MTLD3D_",
            "X87_", "ROSETTA_X87", "WOWSILICON_", "FEX_",
        ]
        var environment = source.filter { key, _ in
            !steeringPrefixes.contains { key.hasPrefix($0) }
        }
        environment["HOME"] = paths.wineHomeDirectory.path(percentEncoded: false)
        environment["WINEPREFIX"] = prefixDirectory.path(percentEncoded: false)
        if runtime == .rosetta {
            let lib = wineDirectory.appending(path: "lib", directoryHint: .isDirectory)
            environment["DYLD_FALLBACK_LIBRARY_PATH"] = [
                lib.appending(path: "external").path(percentEncoded: false),
                lib.path(percentEncoded: false),
                "/usr/local/lib",
                "/usr/lib",
            ].joined(separator: ":")
        }
        environment["WINEDEBUG"] = "-all"
        environment["LANG"] = "en_US.UTF-8"
        environment["LC_ALL"] = "en_US.UTF-8"
        return environment
    }

    // MARK: - Prefix

    private var readyMarker: URL { prefixDirectory.appending(path: ".tortoise-ready") }

    private var prefixComplete: Bool {
        guard SafeFileInfo(lstatAt: prefixDirectory)?.isDirectory == true else { return false }
        for path in ["system.reg", "user.reg", "drive_c/windows/system32/kernel32.dll"] {
            guard let file = try? SafeFS.containedURL(for: path, in: prefixDirectory),
                  let info = SafeFileInfo(lstatAt: file), info.isRegularFile, info.size > 0 else { return false }
        }
        return true
    }

    public var prefixReady: Bool {
        prefixComplete && SafeFileInfo(lstatAt: readyMarker)?.isRegularFile == true
            && (try? String(contentsOf: readyMarker, encoding: .utf8)) == runtime.rawValue
    }

    /// Initializes the Wine prefix for the selected runtime (separate prefixes for Rosetta 2 vs FEX).
    public func ensurePrefix() async throws {
        _ = try SafeFS.containedURL(for: prefixDirectory.lastPathComponent, in: paths.root)
        _ = try SafeFS.containedURL(for: "Home", in: paths.root)
        guard !prefixReady else { return }
        try FileManager.default.createDirectory(at: paths.wineHomeDirectory, withIntermediateDirectories: true)
        var environment = baseEnvironment()
        // Suppress Wine Mono and Gecko download prompts.
        environment["WINEDLLOVERRIDES"] = "mshtml=;mscoree="
        let boot = try await ToolRunner.run(wineLoader, ["wineboot", "-u"], environment: environment, timeout: .seconds(300))
        let drained = try await ToolRunner.run(wineServer, ["-w"], environment: environment, timeout: .seconds(120))
        guard boot.succeeded, drained.succeeded, prefixComplete else { throw RuntimeError.prefixFailed(boot.output + drained.output) }
        // Disable automatic proxy lookup so legacy WoW quits promptly instead of timing out.
        let internet = #"HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings"#
        _ = try? await ToolRunner.run(wineLoader, ["reg", "add", internet, "/v", "ProxyEnable", "/t", "REG_DWORD", "/d", "1", "/f"],
                                      environment: environment, timeout: .seconds(60))
        _ = try? await ToolRunner.run(wineLoader, ["reg", "add", internet, "/v", "ProxyServer", "/t", "REG_SZ", "/d", "127.0.0.1:1", "/f"],
                                      environment: environment, timeout: .seconds(60))
        _ = try? await ToolRunner.run(wineServer, ["-k"], environment: environment, timeout: .seconds(30))
        try Data(runtime.rawValue.utf8).write(to: readyMarker, options: .atomic)
    }

    // MARK: - x87 Acceleration Probe

    private struct RuntimeSettings: Codable {
        var x87Engine: X87Engine?
        var x87Fingerprint: String?
        var x87Reason: String?
    }

    /// Probes `x87sidecar --probe` once per Rosetta runtime revision + sidecar SHA-256 and caches the result.
    public func x87Engine() async -> (engine: X87Engine, reason: String) {
        guard runtime == .rosetta else {
            return (.none, "FEX emulates x87 directly")
        }
        let sidecar = paths.kitFile(.x87sidecar)
        guard SafeFileInfo(lstatAt: sidecar)?.isRegularFile == true else {
            return (.none, "x87sidecar not installed")
        }
        guard let rosetta = SafeFileInfo(lstatAt: HostPlatform.rosettaRuntimeURL) else {
            return (.none, "no Rosetta 2 runtime found")
        }
        let fingerprint = "\(rosetta.size).\(rosetta.modifiedNanoseconds)|\(KitFile.x87sidecar.sha256)"
        var settings = (try? Data(contentsOf: paths.runtimeSettingsURL))
            .flatMap { try? JSONDecoder().decode(RuntimeSettings.self, from: $0) } ?? RuntimeSettings()
        if settings.x87Fingerprint == fingerprint, let cached = settings.x87Engine {
            return (cached, settings.x87Reason ?? "cached probe result")
        }
        var env = baseEnvironment()
        env.removeValue(forKey: "WINEPREFIX")
        guard let probe = try? await ToolRunner.run(sidecar, ["--probe"], environment: env, timeout: .seconds(20)) else {
            return (.none, "x87sidecar could not be launched")
        }
        let engine: X87Engine = probe.succeeded ? .sidecar : .none
        let lastLine = probe.output.split(separator: "\n").last.map(String.init) ?? ""
        let reason = probe.succeeded
            ? "x87sidecar --probe passed"
            : (probe.timedOut ? "x87sidecar --probe timed out" : "x87sidecar --probe failed (\(lastLine))")
        if !probe.timedOut {
            settings.x87Engine = engine
            settings.x87Fingerprint = fingerprint
            settings.x87Reason = reason
            try? FileManager.default.createDirectory(at: paths.root, withIntermediateDirectories: true)
            try? JSONEncoder().encode(settings).write(to: paths.runtimeSettingsURL, options: .atomic)
        }
        return (engine, reason)
    }

    // MARK: - Client Preparation (Clean Vanilla Default)

    public func prepareClient(_ clientRoot: URL, options: LaunchOptions = LaunchOptions(), dryRun: Bool = false) throws -> PreparedClient {
        let root = clientRoot.standardizedFileURL
        var notes: [String] = []

        // 1. Validate WoW.exe via SHA-256 signature gate (never patches the binary).
        let wowExeURL = try SafeFS.containedURL(for: "WoW.exe", in: root)
        guard SafeFileInfo(lstatAt: wowExeURL)?.isRegularFile == true else {
            throw ClientInspectorError.missingWoWExe
        }
        let exeSHA = try SafeFS.sha256(ofFileAt: wowExeURL, checkCancellation: false)
        let exeSize = SafeFileInfo(lstatAt: wowExeURL)?.size ?? 0
        let signature = ExeSignatureGate.evaluate(sha256: exeSHA, fileSize: exeSize)
        switch signature {
        case .matchedProfile(let profile):
            notes.append("Verified client binary: \(profile.displayName) (binary patches disabled).")
        case .unknownBinary:
            notes.append("Unrecognized WoW.exe SHA-256; running unmodified with all binary patches disabled.")
        }

        var modSession: ModSession?
        // Re-read the load list at launch, even if inspection is stale.
        let vanillaFixesURL = try SafeFS.containedURL(for: "VanillaFixes.exe", in: root)
        let hasVanillaFixes = SafeFileInfo(lstatAt: vanillaFixesURL)?.isRegularFile == true
        if options.useVanillaFixesIfPresent && hasVanillaFixes {
            let report = try ClientInspector.inspect(clientRoot: root)
            let scan = report.compatibility
            var issues = ClientInspector.conflicts(in: scan.entries)
            if runtime == .fex {
                let session = ModSession(report)
                if let expected = options.expectedMods, session != expected {
                    throw RuntimeError.toolFailed("VanillaFixes", "Files changed since inspection. Rescan in Mods before Play.")
                }
                modSession = session
                notes += scan.dependencyNotes(in: root, wine: wineDirectory)
                issues = scan.issues + scan.runtimeIssues(in: wineDirectory)
                if scan.experimentalHelper {
                    guard let trial = options.helperTrial, trial.root == root,
                          trial.exeInfo.sha256 == exeSHA, report.exeInfo.sha256 == exeSHA,
                          trial.compatibility == scan, report.exeInfo.isWindowsGUI32,
                          report.buildNumberAt0x437BFC == "7272", report.buildStringAt0x437C04 == "1.18.1" else {
                        throw RuntimeError.toolFailed("VanillaHelpers", "Disable it in Mods or confirm a one-launch trial for 1.18.1 build 7272.")
                    }
                    notes.append("Experimental VanillaHelpers 1.1.2 trial. FEX compatibility unverified.")
                }
            } else {
                _ = try CommunityMod.checkedList(root)
            }
            if !issues.isEmpty { throw RuntimeError.toolFailed("VanillaFixes", issues.joined(separator: " ")) }
        }
        if !dryRun, try RealmlistManager.audit(in: root).hasOctoOverride {
            throw RuntimeError.blockedOctoConfiguration("Review Server and apply a clean profile before Play.")
        }

        // 2. Apply and verify server profile (realmlist.wtf + WTF/Config.wtf realmList) with backups.
        if !dryRun, let profile = options.serverProfile {
            let result = try RealmlistManager.apply(profile, to: root)
            if result.backedUpOriginalRealmlist || result.backedUpOriginalConfig {
                notes.append("Backed up original realmlist/Config.wtf into \(LauncherIdentity.clientStateFolderName)/backups/.")
            }
            if !result.commentedOutPatchlists.isEmpty {
                notes.append("Disabled patchlist directive(s): \(result.commentedOutPatchlists.joined(separator: "; ")).")
            }
            let audit = try RealmlistManager.audit(in: root, expectedProfile: profile)
            if audit.hasOctoOverride {
                throw RuntimeError.blockedOctoConfiguration("realmlist.wtf or WTF/Config.wtf still references octowow.st.")
            }
        }

        // 3. Optional WDB cache clear (symlink-safe).
        let cache: PreparedClient.Cache = !dryRun && options.clearWDBBeforeLaunch ? Self.clearCache(in: root) : .skipped
        if case .notCleared(let why) = cache {
            notes.append("WDB cache could not be cleared: \(why)")
        }

        // 4. Optional VanillaFixes opt-in (clean Turtle WoW 1.18.1-7272 has no VanillaFixes.exe).
        let viaVanillaFixes = options.useVanillaFixesIfPresent && hasVanillaFixes
        if options.useVanillaFixesIfPresent && !hasVanillaFixes {
            notes.append("VanillaFixes.exe is not present; launching clean WoW.exe directly.")
        }

        // Only explicit DXVK selection can add a DLL to the client.
        if runtime == .fex {
            if options.renderer == .dxvk {
                let target = try SafeFS.containedURL(for: "d3d9.dll", in: root)
                let source = try SafeFS.containedURL(for: "dxvk32.dll", in: wineDirectory)
                if let targetInfo = SafeFileInfo(lstatAt: target) {
                    guard targetInfo.isRegularFile,
                          targetInfo.size == 20_064_716,
                          try SafeFS.sha256(ofFileAt: target) == RuntimeInstaller.dxvkHash else {
                        throw RuntimeError.toolFailed("DXVK", "Existing d3d9.dll left untouched. Select Metal in Display.")
                    }
                } else if !dryRun || SafeFileInfo(lstatAt: source) != nil {
                    guard let info = SafeFileInfo(lstatAt: source), info.isRegularFile, info.size == 20_064_716 else {
                        throw RuntimeError.checksumMismatch("DXVK 3.1.1")
                    }
                    let data = try Data(contentsOf: source)
                    guard data.count == 20_064_716, SHA256.hash(data: data).hexString == RuntimeInstaller.dxvkHash else {
                        throw RuntimeError.checksumMismatch("DXVK 3.1.1")
                    }
                    if !dryRun {
                        let staged = target.deletingLastPathComponent()
                            .appending(path: ".d3d9.dll.\(UUID().uuidString)", directoryHint: .notDirectory)
                        defer { try? FileManager.default.removeItem(at: staged) }
                        try data.write(to: staged, options: .atomic)
                        try Self.installStagedDXVK(from: staged, to: target)
                    }
                }
                notes.append("DXVK 3.1.1 · KosmicKrisp")
            }
            if options.wineRosettaPolicy == .deployToMods {
                notes.append("winerosetta.dll is skipped under FEX.")
            }
            return PreparedClient(
                executable: "WoW.exe",
                renderer: options.renderer == .dxvk ? .dxvk : .mtld3d,
                viaVanillaFixes: viaVanillaFixes,
                exeSignature: signature,
                modSession: modSession,
                notes: notes,
                vanillaFixesWillAsk: viaVanillaFixes ? Self.vanillaFixesWillAsk(in: root) : false,
                cache: cache
            )
        }

        // 6. Rosetta 2 optional winerosetta.dll deployment (strictly opt-in).
        if options.wineRosettaPolicy == .deployToMods {
            try deployWineRosetta(to: root, notes: &notes)
        }

        // 7. Rosetta 2 renderer & D9VK policy (default `.none` keeps clean client untouched on MTLd3D).
        let hasPinnedD9VK = try resolveD9VK(in: root, policy: options.d9vkPolicy, notes: &notes)
        let resolvedRenderer: Renderer
        switch options.renderer {
        case .mtld3d:
            resolvedRenderer = .mtld3d
        case .automatic:
            resolvedRenderer = hasPinnedD9VK ? .dxvk : .mtld3d
        case .dxvk:
            if hasPinnedD9VK {
                resolvedRenderer = .dxvk
            } else {
                resolvedRenderer = .mtld3d
                notes.append("Pinned D9VK d3d9.dll is not in the client folder; using builtin MTLd3D.")
            }
        }

        return PreparedClient(
            executable: "WoW.exe",
            renderer: resolvedRenderer,
            viaVanillaFixes: viaVanillaFixes,
            exeSignature: signature,
            notes: notes,
            vanillaFixesWillAsk: viaVanillaFixes ? Self.vanillaFixesWillAsk(in: root) : false,
            cache: cache
        )
    }

    /// Never replace a custom DLL that appeared while we were staging DXVK.
    static func installStagedDXVK(from source: URL, to destination: URL) throws {
        #if os(macOS)
        let result: Int32 = source.withUnsafeFileSystemRepresentation { src in
            guard let src else { return -1 }
            return destination.withUnsafeFileSystemRepresentation { dst in
                guard let dst else { return -1 }
                return renamex_np(src, dst, UInt32(RENAME_EXCL)) == 0 ? 0 : errno
            }
        }
        if result == -1 { throw SafeFSError.invalidFileSystemPath }
        if result != 0 { throw SafeFSError.replaceFailed(result) }
        #else
        try FileManager.default.linkItem(at: source, to: destination)
        #endif
    }

    private func resolveD9VK(in clientRoot: URL, policy: D9VKPolicy, notes: inout [String]) throws -> Bool {
        let target = try SafeFS.containedURL(for: "d3d9.dll", in: clientRoot)
        let existingIsPinned = SafeFileInfo(lstatAt: target)?.isRegularFile == true
            && (try? SafeFS.sha256(ofFileAt: target, checkCancellation: false)) == KitFile.d9vk.sha256

        switch policy {
        case .none:
            return false
        case .useExistingIfPinned:
            return existingIsPinned
        case .deployFromKit:
            if existingIsPinned { return true }
            let kitSource = paths.kitFile(.d9vk)
            guard SafeFileInfo(lstatAt: kitSource)?.isRegularFile == true,
                  (try? SafeFS.sha256(ofFileAt: kitSource, checkCancellation: false)) == KitFile.d9vk.sha256
            else {
                throw RuntimeError.kitFileMissing(KitFile.d9vk.name)
            }
            let backupDir = RealmlistManager.backupsDirectory(in: clientRoot)
            let backupURL = backupDir.appending(path: "d3d9.dll.original", directoryHint: .notDirectory)
            let fm = FileManager.default
            if SafeFileInfo(lstatAt: target)?.isRegularFile == true && !fm.fileExists(atPath: backupURL.path(percentEncoded: false)) {
                try fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
                try fm.copyItem(at: target, to: backupURL)
                notes.append("Backed up existing d3d9.dll to \(LauncherIdentity.clientStateFolderName)/backups/d3d9.dll.original.")
            }
            let staged = target.deletingLastPathComponent().appending(path: ".d3d9.dll.\(UUID().uuidString)")
            try fm.copyItem(at: kitSource, to: staged)
            guard (try? SafeFS.sha256(ofFileAt: staged, checkCancellation: false)) == KitFile.d9vk.sha256 else {
                try? fm.removeItem(at: staged)
                throw RuntimeError.checksumMismatch(KitFile.d9vk.name)
            }
            try SafeFS.atomicReplace(from: staged, to: target)
            notes.append("Deployed SHA-256-verified D9VK 1.10.3 d3d9.dll into client root.")
            return true
        }
    }

    /// Removes Tortoise-deployed `d3d9.dll` and restores any backed-up original.
    @discardableResult
    public static func rollbackD9VK(in clientRoot: URL) throws -> Bool {
        let fm = FileManager.default
        let target = try SafeFS.containedURL(for: "d3d9.dll", in: clientRoot)
        let backup = RealmlistManager.backupsDirectory(in: clientRoot)
            .appending(path: "d3d9.dll.original", directoryHint: .notDirectory)
        if fm.fileExists(atPath: backup.path(percentEncoded: false)) {
            let staged = target.deletingLastPathComponent().appending(path: ".d3d9.dll.\(UUID().uuidString)")
            try fm.copyItem(at: backup, to: staged)
            try SafeFS.atomicReplace(from: staged, to: target)
            return true
        }
        if let info = SafeFileInfo(lstatAt: target), info.isRegularFile,
           let hash = try? SafeFS.sha256(ofFileAt: target, checkCancellation: false),
           hash == KitFile.d9vk.sha256 || (info.size == 20_064_716 && hash == RuntimeInstaller.dxvkHash) {
            try SafeFS.moveToTrash(at: target)
            return true
        }
        return false
    }

    private func deployWineRosetta(to clientRoot: URL, notes: inout [String]) throws {
        let target = try SafeFS.containedURL(for: Self.winerosettaEntry, in: clientRoot)
        let fm = FileManager.default
        let alreadyPinned = SafeFileInfo(lstatAt: target)?.isRegularFile == true
            && (try? SafeFS.sha256(ofFileAt: target, checkCancellation: false)) == KitFile.winerosetta.sha256
        if !alreadyPinned {
            let source = paths.kitFile(.winerosetta)
            guard SafeFileInfo(lstatAt: source)?.isRegularFile == true,
                  (try? SafeFS.sha256(ofFileAt: source, checkCancellation: false)) == KitFile.winerosetta.sha256
            else {
                throw RuntimeError.kitFileMissing(KitFile.winerosetta.name)
            }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            let staged = target.deletingLastPathComponent().appending(path: ".winerosetta.dll.\(UUID().uuidString)")
            try fm.copyItem(at: source, to: staged)
            try SafeFS.atomicReplace(from: staged, to: target)
            notes.append("Deployed SHA-256-verified mods/winerosetta.dll.")
        }

        // Back up original dlls.txt once before putting winerosetta first.
        let dllsURL = try SafeFS.containedURL(for: "dlls.txt", in: clientRoot)
        let backupDir = RealmlistManager.backupsDirectory(in: clientRoot)
        let backupURL = backupDir.appending(path: "dlls.txt.original", directoryHint: .notDirectory)
        if SafeFileInfo(lstatAt: dllsURL)?.isRegularFile == true && !fm.fileExists(atPath: backupURL.path(percentEncoded: false)) {
            try fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
            try fm.copyItem(at: dllsURL, to: backupURL)
        }
        var dlls = DllsTxt.load(from: clientRoot)
        let before = dlls
        let targetKey = DllsTxt.key(for: Self.winerosettaEntry)
        dlls.lines.removeAll { DllsTxt.key(for: $0) == targetKey }
        dlls.lines.insert(Self.winerosettaEntry, at: 0)
        if dlls != before {
            try dlls.save(to: clientRoot)
            notes.append("Prepended mods/winerosetta.dll to dlls.txt (original backed up).")
        }
    }

    public static func clearCache(in clientRoot: URL) -> PreparedClient.Cache {
        do {
            let wdb = try SafeFS.containedURL(for: "WDB", in: clientRoot)
            guard let info = SafeFileInfo(lstatAt: wdb) else { return .absent }
            guard info.isDirectory else { return .notCleared("WDB is not a regular directory") }
            try FileManager.default.removeItem(at: wdb)
            return .cleared
        } catch {
            return .notCleared(error.localizedDescription)
        }
    }

    public static func vanillaFixesWillAsk(in clientRoot: URL) -> Bool {
        guard let listURL = try? SafeFS.containedURL(for: "dlls.txt", in: clientRoot),
              let list = SafeFileInfo(lstatAt: listURL),
              list.isRegularFile,
              !DllsTxt.load(from: clientRoot).activeEntries.isEmpty
        else { return false }
        guard let cacheURL = try? SafeFS.containedURL(for: "dlls.txt.cache", in: clientRoot),
              let cache = SafeFileInfo(lstatAt: cacheURL)
        else { return true }
        return list.modifiedNanoseconds > cache.modifiedNanoseconds
    }

    // MARK: - Launch Plan

    public func plan(
        for clientRoot: URL,
        client: PreparedClient,
        x87: X87Engine,
        metalHUD: Bool = false,
        display: DisplayOptions = DisplayOptions(),
        onBattery: Bool = false
    ) -> LaunchPlan {
        var environment = baseEnvironment()
        let frameRateLimit = display.frameRateLimit(onBattery: onBattery)
        switch client.renderer {
        case .dxvk, .automatic:
            environment["WINEDLLOVERRIDES"] = "d3d9=n,b;mshtml=;mscoree="
            environment["VK_DRIVER_FILES"] = wineDirectory
                .appending(path: "lib/vulkan/icd.d/MoltenVK_icd.json", directoryHint: .notDirectory)
                .path(percentEncoded: false)
            if runtime == .fex {
                environment["VK_DRIVER_FILES"] = wineDirectory.appending(path: "lib/vulkan/icd.d/KosmicKrisp_icd.json").path(percentEncoded: false)
                // DXVK is a Windows DLL. Use the prefix's Z: mapping for absolute paths.
                let cache = "Z:" + paths.wineHomeDirectory.path(percentEncoded: false)
                    .replacingOccurrences(of: "/", with: "\\")
                for key in ["DXVK_SHADER_CACHE", "DXVK_PIPELINE_STATE_CACHE"] {
                    environment[key] = display.shaderCache ? "1" : "0"
                    if display.shaderCache { environment[key + "_PATH"] = cache }
                }
                let scale = display.cursor == .automatic ? (display.retina == .on ? 2 : 1) : display.cursor.rawValue
                var config = ["d3d9.enlargeHardwareCursor = \(scale)"]
                switch display.pacing {
                case .responsive: config += ["d3d9.maxFrameLatency = 1"]
                case .smooth: config += ["d3d9.maxFrameLatency = 2", "dxvk.latencySleep = True"]
                case .driver: break
                }
                environment["DXVK_CONFIG"] = config.joined(separator: "; ")
            } else {
                environment["DXVK_ASYNC"] = "1"
            }
            if frameRateLimit > 0 { environment["DXVK_FRAME_RATE"] = "\(frameRateLimit)" }
        case .mtld3d:
            environment["WINEDLLOVERRIDES"] = "d3d9=b;mshtml=;mscoree="
            environment["MTLD3D_CONFIG"] = "color.space=\(display.colors.mtld3dColorSpace)"
                + (frameRateLimit > 0 ? ";present.maxFps=\(frameRateLimit)" : "")
        }
        environment["MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS"] = "1"
        environment["WINE_LARGE_ADDRESS_AWARE"] = "1"
        environment["MTL_HUD_ENABLED"] = metalHUD ? "1" : "0"
        if metalHUD {
            environment["MTL_HUD_ALIGNMENT"] = display.hudPosition.rawValue
        }
        if runtime == .rosetta && x87 == .sidecar {
            environment["X87_SIDECAR_PATH"] = paths.kitFile(.x87sidecar).path(percentEncoded: false)
        }
        environment["WOWSILICON_SPATIAL_AUDIO_MODE"] = "fixed"
        environment["WOWSILICON_NORMALIZE_AUDIO"] = "1"
        environment["WOWSILICON_SPATIAL_AUDIO_CONTROL"] = paths.wineHomeDirectory
            .appending(path: "spatial-audio-mode").path(percentEncoded: false)
        environment["WOWSILICON_NORMALIZE_AUDIO_CONTROL"] = paths.wineHomeDirectory
            .appending(path: "normalize-audio").path(percentEncoded: false)
        if runtime == .fex {
            environment["FEX_HOSTFEATURES"] = "disableafp"
        }

        // VanillaFixes 1.5.3 resolves WoW.exe relative to its own module. A bare
        // WoW.exe argument overrides that absolute path with a relative one.
        var arguments = [client.executable]
        if client.viaVanillaFixes {
            arguments = runtime == .fex && client.executable == "WoW.exe"
                ? ["VanillaFixes.exe"] : ["VanillaFixes.exe", client.executable]
            environment["WINEDEBUG"] = "-all,err+all"
        }
        return LaunchPlan(
            executable: wineLoader,
            arguments: arguments,
            environment: environment,
            workingDirectory: clientRoot.standardizedFileURL
        )
    }

    // MARK: - Process Management & Logs

    public struct StartedGame: Sendable {
        public let viaVanillaFixes: Bool
        public let launcherExit: Task<Int32, Never>

        public static let cancelledStatus: Int32 = 2
        public static let errorStatus: Int32 = 1
    }

    public func keepEarlierLogs() {
        let fm = FileManager.default
        let logs = [logURL] + earlierLogURLs
        try? fm.removeItem(at: logs[logs.count - 1])
        for index in stride(from: logs.count - 2, through: 0, by: -1)
            where fm.fileExists(atPath: logs[index].path(percentEncoded: false)) {
            try? fm.moveItem(at: logs[index], to: logs[index + 1])
        }
    }

    public func recordBlockedLaunch(_ message: String, vanillaFixes: Bool) throws {
        try FileManager.default.createDirectory(at: paths.logsDirectory, withIntermediateDirectories: true)
        keepEarlierLogs()
        let mode = vanillaFixes ? "VanillaFixes requested" : "Direct launch"
        let text = "Tortoise \(LauncherIdentity.version) · \(mode)\nStopped before process launch: \(message)\n"
        try Data(LogRedactor.redact(text).utf8).write(to: logURL, options: .atomic)
    }

    public func recordSessionEnd(status: Int32, elapsed: TimeInterval, userQuit: Bool, crash: Bool) {
        guard SafeFileInfo(lstatAt: logURL)?.isRegularFile == true,
              let file = try? FileHandle(forWritingTo: logURL) else { return }
        defer { try? file.close() }
        guard (try? file.seekToEnd()) != nil else { return }
        let line = "\nSession ended · launcher status \(status) · \(Int(elapsed))s · quit requested \(userQuit) · crash detected \(crash)\n"
        try? file.write(contentsOf: Data(line.utf8))
    }

    public static func vanillaExitMessage(status: Int32, elapsed: TimeInterval) -> String? {
        if status == StartedGame.cancelledStatus {
            return "VanillaFixes was cancelled. Check its DLL confirmation window with Command-Tab on the next launch."
        }
        if status != 0 { return "VanillaFixes exited with status \(status). Review the launch log." }
        if elapsed < 15 {
            return "The VanillaFixes session ended in under 15 seconds. WoW startup could not be confirmed."
        }
        return nil
    }

    public func start(_ plan: LaunchPlan, header: [String]) async throws -> StartedGame {
        _ = try? await ToolRunner.run(wineServer, ["-k"], environment: plan.environment, timeout: .seconds(30))
        try FileManager.default.createDirectory(at: paths.logsDirectory, withIntermediateDirectories: true)
        keepEarlierLogs()
        let headerData = Data((header.joined(separator: "\n") + "\n").utf8)
        try headerData.write(to: logURL, options: .atomic)
        let log = try FileHandle(forWritingTo: logURL)
        try log.seekToEnd()

        let process = Process()
        process.executableURL = plan.executable
        process.arguments = plan.arguments
        process.environment = plan.environment
        process.currentDirectoryURL = plan.workingDirectory
        process.standardOutput = log
        process.standardError = log
        process.standardInput = FileHandle.nullDevice

        let (exited, signal) = AsyncStream<Int32>.makeStream()
        process.terminationHandler = { finished in
            try? log.close()
            signal.yield(finished.terminationStatus)
            signal.finish()
        }
        do { try process.run() } catch {
            try? log.close()
            throw error
        }
        let launcherExit = Task {
            var status: Int32 = -1
            for await code in exited { status = code }
            return status
        }
        return StartedGame(viaVanillaFixes: plan.arguments.first == "VanillaFixes.exe", launcherExit: launcherExit)
    }

    public func stopGame() async {
        _ = try? await ToolRunner.run(wineServer, ["-k"], environment: baseEnvironment(), timeout: .seconds(30))
    }

    public static func runtimesRunning(paths: LauncherPaths = LauncherPaths()) async -> Set<WineRuntime> {
        guard let ps = try? await ToolRunner.run(URL(filePath: "/bin/ps"), ["-wwaxo", "command="], timeout: .seconds(10)) else {
            return []
        }
        return runtimesRunning(in: ps.output, paths: paths)
    }

    public static func runtimesRunning(in psOutput: String, paths: LauncherPaths) -> Set<WineRuntime> {
        let lines = psOutput.lowercased().split(separator: "\n")
        return Set(WineRuntime.allCases.filter { runtime in
            let folder = paths.wineDirectory(for: runtime).path(percentEncoded: false).lowercased()
            return lines.contains { $0.contains(folder) }
        })
    }

    private func recentLog() -> String {
        guard SafeFileInfo(lstatAt: logURL)?.isRegularFile == true,
              let file = try? FileHandle(forReadingFrom: logURL) else { return "" }
        defer { try? file.close() }
        do {
            let end = try file.seekToEnd()
            let limit: UInt64 = 256 * 1024
            try file.seek(toOffset: end > limit ? end - limit : 0)
            let data = try file.read(upToCount: Int(limit)) ?? Data()
            // Discard a partial first line before redaction.
            if end > limit {
                guard let newline = data.firstIndex(of: 10) else { return "" }
                return String(decoding: data.dropFirst(newline + 1), as: UTF8.self)
            }
            return String(decoding: data, as: UTF8.self)
        } catch { return "" }
    }

    public func logTail(lines count: Int = 12) -> String {
        let text = recentLog()
        return text.split(separator: "\n").filter { !Self.isNoise($0) }.suffix(max(0, count)).joined(separator: "\n")
    }

    public static func isNoise(_ line: Substring) -> Bool {
        line.contains("NSEventModifierFlagFunction specified to -setKeyEquivalentModifierMask")
            || (line.contains("[libMTLHud] Metric") && line.contains("already exist"))
    }

    public func crashReport(in clientRoot: URL, since start: Date, macReports: URL = MacCrashReport.folder) -> String? {
        let log = recentLog()
        if let line = log.split(separator: "\n").last(where: { $0.contains("wine: Unhandled") }) {
            return String(line)
        }
        if let errorsURL = try? SafeFS.containedURL(for: "Errors", in: clientRoot),
           SafeFileInfo(lstatAt: errorsURL)?.isDirectory == true {
            let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
            let files = (try? FileManager.default.contentsOfDirectory(at: errorsURL, includingPropertiesForKeys: Array(keys))) ?? []
            let newest = files.compactMap { url -> (URL, Date)? in
                guard url.pathExtension.lowercased() == "txt",
                      let values = try? url.resourceValues(forKeys: keys),
                      values.isRegularFile == true,
                      Int64(values.fileSize ?? Int.max) <= Self.maxCrashLogBytes,
                      let date = values.contentModificationDate, date >= start
                else { return nil }
                return (url, date)
            }.max { $0.1 < $1.1 }
            if let newest, let data = try? Data(contentsOf: newest.0) {
                return "WoW crash report (Errors/\(newest.0.lastPathComponent)):\n"
                    + Self.crashSummary(String(decoding: data, as: UTF8.self))
            }
        }
        return MacCrashReport.newest(in: macReports, since: start, runtime: paths.runtimeDirectory)?.summary
    }

    public static func crashSummary(_ report: String) -> String {
        let lines = report.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let start = lines.firstIndex(where: { $0.hasPrefix("ERROR #") }) else {
            return lines.filter { !$0.isEmpty && !$0.hasPrefix("User:") && !$0.hasPrefix("Computer:") }
                .prefix(8).joined(separator: "\n")
        }
        var summary: [String] = []
        for line in lines[start...] {
            if line.hasPrefix("WoWBuild") || line.hasPrefix("---") || line.hasPrefix("===") || summary.count == 5 {
                break
            }
            guard !line.isEmpty, !line.hasPrefix("Program:") else { continue }
            summary.append(line.replacingOccurrences(of: "\t", with: " "))
        }
        return summary.joined(separator: "\n")
    }
}

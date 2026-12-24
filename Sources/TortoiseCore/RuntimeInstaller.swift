import Foundation

#if canImport(Darwin)
import Darwin
#endif

public struct RuntimeProgress: Sendable, Equatable {
    public let step: String
    public let bytesDone: Int64
    public let bytesTotal: Int64

    public init(step: String, bytesDone: Int64, bytesTotal: Int64) {
        self.step = step
        self.bytesDone = bytesDone
        self.bytesTotal = bytesTotal
    }
}

public enum RuntimeError: Error, Equatable, LocalizedError {
    case checksumMismatch(String)
    case downloadFailed(what: String, file: String, links: [URL], folder: URL, reasons: [String])
    case toolFailed(String, String)
    case missingInPayload(String)
    case notAppleSilicon
    case rosettaMissing
    case fexUnsupported(String)
    case prefixFailed(String)
    case gameDidNotStart(String)
    case blockedOctoConfiguration(String)
    case runtimeNotInstalled(WineRuntime)
    case kitFileMissing(String)

    public var errorDescription: String? {
        switch self {
        case .checksumMismatch(let what):
            "\(what) did not match its pinned SHA-256 checksum and was rejected."
        case .downloadFailed(let what, let file, let links, let folder, let reasons):
            "Couldn't download \(what). \(reasons.joined(separator: " ")) "
                + "You can download \(file) manually ("
                + links.map(\.absoluteString).joined(separator: " or ")
                + "), place it in \(folder.displayPath), and retry."
        case .toolFailed(let what, let output):
            "\(what) failed: \(output.suffix(400))"
        case .missingInPayload(let file):
            "\(file) was not found at the expected path in the WoWSilicon payload archive."
        case .notAppleSilicon:
            "This Wine runtime requires an Apple Silicon (arm64) Mac."
        case .rosettaMissing:
            "Rosetta 2 isn't installed. Install it with: softwareupdate --install-rosetta --agree-to-license"
        case .fexUnsupported(let version):
            "The experimental FEX runtime needs macOS 26.5 or later (detected macOS \(version)). Use Rosetta 2 instead."
        case .prefixFailed(let output):
            "Setting up the Wine prefix failed: \(output.suffix(400))"
        case .gameDidNotStart(let log):
            "The game didn't start.\(log.isEmpty ? "" : " Last log lines:\n\(log)")"
        case .blockedOctoConfiguration(let detail):
            "Blocked OctoWoW configuration before launch: \(detail)"
        case .runtimeNotInstalled(let runtime):
            "\(runtime.displayName) is not installed yet."
        case .kitFileMissing(let name):
            "Optional support file '\(name)' is not installed in Tortoise's kit directory."
        }
    }
}

/// Installs pinned WoWSilicon Wine runtimes and optional kit files (`P3-01`..`P3-04`).
/// Derived from `upstream/octomac/Sources/OctoCore/RuntimeInstaller.swift` with:
/// - Zero `noinstances/octomac` GitLab mirrors
/// - HTTPS-only + redirect-guarded `HTTPDownloader`
/// - Explicit Apple Silicon and macOS 26.5+ FEX gating
/// - `lstat` checks + collision-safe atomic placement
/// - Support for installing Wine alone (for clean vanilla Turtle WoW `1.18.1-7272` MTLd3D tests)
/// - LGPL compliance: FEX runtime is never mirrored
public struct RuntimeInstaller: Sendable {
    public var paths: LauncherPaths
    public var downloader: HTTPDownloader
    public var wineRuntime: PinnedDownload
    public var fexRuntime: PinnedDownload
    public var payloadDMG: PinnedDownload
    public var kitFiles: [KitFile]
    /// Path of the Wine folder inside the WoWSilicon 3.3.0 Preview zip.
    public var fexWineInZip: String

    public init(
        paths: LauncherPaths = LauncherPaths(),
        downloader: HTTPDownloader = HTTPDownloader(),
        wineRuntime: PinnedDownload = .wineRuntime,
        fexRuntime: PinnedDownload = .fexRuntime,
        payloadDMG: PinnedDownload = .payloadDMG,
        kitFiles: [KitFile] = KitFile.all,
        fexWineInZip: String = "WoWSilicon_3.3.0_Preview.app/Contents/Resources/Wine"
    ) {
        self.paths = paths
        self.downloader = downloader
        self.wineRuntime = wineRuntime
        self.fexRuntime = fexRuntime
        self.payloadDMG = payloadDMG
        self.kitFiles = kitFiles
        self.fexWineInZip = fexWineInZip
    }

    private var wineDirectory: URL { paths.wineDirectory(for: .rosetta) }
    private var wineLoader: URL { wineDirectory.appending(path: "bin/wine", directoryHint: .notDirectory) }
    private var wineMarker: URL { wineDirectory.appending(path: ".sha256", directoryHint: .notDirectory) }

    static let dxvkHash = "2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab"
    private var fexDirectory: URL { paths.wineDirectory(for: .fex) }
    private var fexLoader: URL { fexDirectory.appending(path: "bin/wine", directoryHint: .notDirectory) }
    private var fexMarker: URL { fexDirectory.appending(path: ".sha256", directoryHint: .notDirectory) }

    public var wineInstalled: Bool {
        SafeFileInfo(lstatAt: wineLoader) != nil
            && (try? String(contentsOf: wineMarker, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) == wineRuntime.sha256
    }

    public var fexInstalled: Bool {
        SafeFileInfo(lstatAt: fexLoader) != nil && SafeFileInfo(lstatAt: fexDirectory.appending(path: "dxvk32.dll"))?.isRegularFile == true
            && (try? String(contentsOf: fexMarker, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) == fexRuntime.sha256
    }

    public func kitFileInstalled(_ file: KitFile) -> Bool {
        let target = paths.kitFile(file)
        guard SafeFileInfo(lstatAt: target)?.isRegularFile == true else { return false }
        return (try? SafeFS.sha256(ofFileAt: target, checkCancellation: false)) == file.sha256
    }

    public func installedKitFiles() -> [KitFile] {
        kitFiles.filter(kitFileInstalled)
    }

    public func isInstalled(runtime: WineRuntime = .rosetta, requiringKit: Bool = false) -> Bool {
        switch runtime {
        case .rosetta:
            guard wineInstalled else { return false }
            return requiringKit ? kitFiles.allSatisfy(kitFileInstalled) : true
        case .fex:
            return fexInstalled
        }
    }

    /// Bytes still needed to download for the requested runtime and kit selection.
    public func downloadSize(
        runtime: WineRuntime = .rosetta,
        includeKit: Bool = true,
        reusing candidates: [URL] = []
    ) -> Int64 {
        switch runtime {
        case .rosetta:
            var size: Int64 = wineInstalled ? 0 : wineRuntime.size
            if includeKit && !missingKitFiles(reusing: candidates).isEmpty {
                size += payloadDMG.size
            }
            return size
        case .fex:
            return fexInstalled ? 0 : fexRuntime.size
        }
    }

    public func missingKitFiles(reusing candidates: [URL] = []) -> [KitFile] {
        let localHashes = Set(candidates.compactMap { url -> String? in
            guard SafeFileInfo(lstatAt: url)?.isRegularFile == true else { return nil }
            return try? SafeFS.sha256(ofFileAt: url, checkCancellation: false)
        })
        return kitFiles.filter { !kitFileInstalled($0) && !localHashes.contains($0.sha256) }
    }

    /// Installs Rosetta 2 Wine runtime and (optionally) the pinned WoWSilicon 3.2.2 kit files.
    /// `candidates` are local files to reuse if their SHA-256 matches a missing kit file.
    public func install(
        includeKit: Bool = true,
        reusing candidates: [URL] = [],
        progress: @escaping @Sendable (RuntimeProgress) -> Void = { _ in }
    ) async throws {
        try FileManager.default.createDirectory(at: paths.kitDirectory, withIntermediateDirectories: true)
        if !wineInstalled {
            try await installWine(progress: progress)
        }
        if includeKit {
            try reuseLocalCopies(candidates)
            let missing = kitFiles.filter { !kitFileInstalled($0) }
            if !missing.isEmpty {
                try await installFromPayload(missing, progress: progress)
            }
        }
    }

    /// Installs the experimental arm64 Wine + FEX runtime (`macOS 26.5+` on Apple Silicon only).
    /// FEX does not use `winerosetta.dll`, `x87sidecar`, or D9VK.
    public func installFEX(
        enforcePlatformGate: Bool = true,
        progress: @escaping @Sendable (RuntimeProgress) -> Void = { _ in }
    ) async throws {
        if enforcePlatformGate {
            guard HostPlatform.isAppleSilicon else { throw RuntimeError.notAppleSilicon }
            guard HostPlatform.supportsFEX else {
                throw RuntimeError.fexUnsupported(HostPlatform.macOSVersionString)
            }
        }
        guard !fexInstalled else { return }
        let archive = try await fetch(
            fexRuntime,
            what: "the experimental FEX runtime",
            step: "Downloading FEX runtime",
            progress: progress
        )
        let total = fexRuntime.size
        progress(RuntimeProgress(step: "Unpacking FEX runtime", bytesDone: total, bytesTotal: total))
        let staging = paths.runtimeDirectory.appending(path: ".unpack-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        let dll = "WoWSilicon_3.3.0_Preview.app/Contents/Resources/WoWSilicon-swift_WoWSiliconSwift.bundle/Contents/Resources/Patching/dxvk-kosmickrisp/d3d9.dll"
        let unzip = try await ToolRunner.run(
            URL(filePath: "/usr/bin/unzip"),
            ["-q", archive.path(percentEncoded: false), "\(fexWineInZip)/*", dll, "-d", staging.path(percentEncoded: false)],
            timeout: .seconds(600)
        )
        let unpacked = staging.appending(path: fexWineInZip, directoryHint: .isDirectory)
        guard unzip.succeeded, SafeFileInfo(lstatAt: unpacked.appending(path: "bin/wine")) != nil else {
            throw RuntimeError.toolFailed("Unpacking FEX runtime", unzip.output)
        }
        let source = try SafeFS.containedURL(for: dll, in: staging)
        guard SafeFileInfo(lstatAt: source)?.size == 20_064_716,
              try SafeFS.sha256(ofFileAt: source) == Self.dxvkHash else {
            throw RuntimeError.checksumMismatch("DXVK 3.1.1")
        }
        try FileManager.default.moveItem(at: source, to: unpacked.appending(path: "dxvk32.dll"))
        try replaceDirectoryAtomically(from: unpacked, to: fexDirectory)
        try Data(fexRuntime.sha256.utf8).write(to: fexMarker, options: .atomic)
        try? FileManager.default.removeItem(at: archive)
    }

    /// Validates host compatibility for the chosen runtime before attempting install or launch.
    public static func validateHost(for runtime: WineRuntime, capabilities: HostPlatform.CapabilityReport = HostPlatform.currentCapabilities) throws {
        guard capabilities.isAppleSilicon else {
            throw RuntimeError.notAppleSilicon
        }
        switch runtime {
        case .rosetta:
            guard capabilities.rosettaInstalled else {
                throw RuntimeError.rosettaMissing
            }
        case .fex:
            guard capabilities.fexSupported else {
                throw RuntimeError.fexUnsupported(capabilities.macOSVersion)
            }
        }
    }

    // MARK: - Internals

    private func installWine(progress: @escaping @Sendable (RuntimeProgress) -> Void) async throws {
        let archive = try await fetch(
            wineRuntime,
            what: "the Wine runtime (Rosetta 2)",
            step: "Downloading Wine runtime",
            progress: progress
        )
        let total = wineRuntime.size
        progress(RuntimeProgress(step: "Unpacking Wine runtime", bytesDone: total, bytesTotal: total))
        let staging = paths.runtimeDirectory.appending(path: ".unpack-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        let tar = try await ToolRunner.run(
            URL(filePath: "/usr/bin/tar"),
            ["-xJf", archive.path(percentEncoded: false), "-C", staging.path(percentEncoded: false)],
            timeout: .seconds(300)
        )
        guard tar.succeeded else {
            throw RuntimeError.toolFailed("Unpacking Wine runtime", tar.output)
        }
        let entries = try FileManager.default.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)
        guard entries.count == 1,
              let unpacked = entries.first,
              SafeFileInfo(lstatAt: unpacked.appending(path: "bin/wine", directoryHint: .notDirectory)) != nil
        else {
            throw RuntimeError.toolFailed("Unpacking Wine runtime", "unexpected archive layout")
        }
        try replaceDirectoryAtomically(from: unpacked, to: wineDirectory)
        try Data(wineRuntime.sha256.utf8).write(to: wineMarker, options: .atomic)
        try? FileManager.default.removeItem(at: archive)
    }

    private func reuseLocalCopies(_ candidates: [URL]) throws {
        for candidate in candidates {
            guard SafeFileInfo(lstatAt: candidate)?.isRegularFile == true,
                  let hash = try? SafeFS.sha256(ofFileAt: candidate, checkCancellation: false),
                  let file = kitFiles.first(where: { $0.sha256 == hash && !kitFileInstalled($0) })
            else { continue }
            try place(candidate, as: file)
        }
    }

    /// Mounts the pinned WoWSilicon 3.2.2 DMG read-only solely to copy the requested kit files.
    /// `WoWSilicon.app` is never executed.
    private func installFromPayload(
        _ files: [KitFile],
        progress: @escaping @Sendable (RuntimeProgress) -> Void
    ) async throws {
        let dmg = try await fetch(
            payloadDMG,
            what: "the optional Mac support files",
            step: "Downloading Mac support files",
            progress: progress
        )
        let total = payloadDMG.size
        progress(RuntimeProgress(step: "Extracting Mac support files", bytesDone: total, bytesTotal: total))
        let mount = paths.runtimeDirectory.appending(path: ".mount-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        let hdiutil = URL(filePath: "/usr/bin/hdiutil")
        let attach = try await ToolRunner.run(
            hdiutil,
            ["attach", "-nobrowse", "-readonly", "-noautoopen",
             "-mountpoint", mount.path(percentEncoded: false), dmg.path(percentEncoded: false)],
            timeout: .seconds(120)
        )
        guard attach.succeeded else {
            try? FileManager.default.removeItem(at: mount)
            throw RuntimeError.toolFailed("Mounting Mac support files", attach.output)
        }
        var failure: (any Error)?
        for file in files {
            let source = mount.appending(path: "\(KitFile.payloadRoot)/\(file.pathInPayload)", directoryHint: .notDirectory)
            guard SafeFileInfo(lstatAt: source)?.isRegularFile == true else {
                failure = RuntimeError.missingInPayload(file.name)
                break
            }
            do {
                try place(source, as: file)
            } catch {
                failure = error
                break
            }
        }
        _ = try? await ToolRunner.run(hdiutil, ["detach", mount.path(percentEncoded: false), "-force"], timeout: .seconds(60))
        try? FileManager.default.removeItem(at: mount)
        if let failure { throw failure }
        try? FileManager.default.removeItem(at: dmg)
    }

    private func fetch(
        _ pinned: PinnedDownload,
        what: String,
        step: String,
        progress: @escaping @Sendable (RuntimeProgress) -> Void
    ) async throws -> URL {
        let file = paths.downloadsDirectory.appending(path: pinned.fileName, directoryHint: .notDirectory)
        if let info = SafeFileInfo(lstatAt: file), info.isRegularFile, info.size == pinned.size,
           (try? SafeFS.sha256(ofFileAt: file)) == pinned.sha256 {
            Self.clearQuarantine(file)
            return file
        }
        var reasons: [String] = []
        for source in pinned.sources {
            guard OctoIsolation.isAllowedHTTPSDownload(source) else {
                reasons.append(TortoiseNetworkError.blockedOrInsecureURL(source).localizedDescription)
                continue
            }
            let host = source.host() ?? "the server"
            let label = source == pinned.url ? step : "\(step) from \(host)"
            do {
                try await downloader.download(source, to: file, expectedSize: pinned.size) { done in
                    progress(RuntimeProgress(step: label, bytesDone: done, bytesTotal: pinned.size))
                }
                if try SafeFS.sha256(ofFileAt: file) == pinned.sha256 {
                    Self.clearQuarantine(file)
                    return file
                }
                try? FileManager.default.removeItem(at: file)
                reasons.append("The file from \(host) didn't match its pinned SHA-256 checksum.")
            } catch {
                if Task.isCancelled { throw CancellationError() }
                reasons.append(error.localizedDescription)
            }
        }
        throw RuntimeError.downloadFailed(
            what: what,
            file: pinned.fileName,
            links: pinned.sources,
            folder: paths.downloadsDirectory,
            reasons: Self.distinct(reasons)
        )
    }

    private func place(_ source: URL, as file: KitFile) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: paths.kitDirectory, withIntermediateDirectories: true)
        let staged = paths.kitDirectory.appending(path: ".\(file.name).\(UUID().uuidString)", directoryHint: .notDirectory)
        try fm.copyItem(at: source, to: staged)
        guard try SafeFS.sha256(ofFileAt: staged, checkCancellation: false) == file.sha256 else {
            try? fm.removeItem(at: staged)
            throw RuntimeError.checksumMismatch(file.name)
        }
        Self.clearQuarantine(staged)
        try fm.setAttributes(
            [.posixPermissions: file.executable ? 0o755 : 0o644],
            ofItemAtPath: staged.path(percentEncoded: false)
        )
        try SafeFS.atomicReplace(from: staged, to: paths.kitFile(file))
    }

    private func replaceDirectoryAtomically(from source: URL, to destination: URL) throws {
        let fm = FileManager.default
        let backup = destination.deletingLastPathComponent()
            .appending(path: ".\(destination.lastPathComponent).old-\(UUID().uuidString)", directoryHint: .isDirectory)
        let hadExisting = fm.fileExists(atPath: destination.path(percentEncoded: false))
        if hadExisting {
            try fm.moveItem(at: destination, to: backup)
        }
        do {
            try fm.moveItem(at: source, to: destination)
            if hadExisting {
                try? fm.removeItem(at: backup)
            }
        } catch {
            if hadExisting, !fm.fileExists(atPath: destination.path(percentEncoded: false)) {
                try? fm.moveItem(at: backup, to: destination)
            }
            throw error
        }
    }

    private static func distinct(_ reasons: [String]) -> [String] {
        reasons.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Removes `com.apple.quarantine` after SHA-256 verification so manually downloaded
    /// archives unpacked into Tortoise's runtime folder can execute cleanly on macOS.
    public static func clearQuarantine(_ file: URL) {
        #if canImport(Darwin)
        _ = file.withUnsafeFileSystemRepresentation { path in
            path.map { removexattr($0, "com.apple.quarantine", 0) }
        }
        #endif
    }
}

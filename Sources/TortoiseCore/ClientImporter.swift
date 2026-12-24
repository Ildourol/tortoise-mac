import Foundation

/// Local folder import, copy-to-destination (including external SSD), and clean launcher uninstall (`P2-08`, `P2-10`, `P2-12`).
/// Source directories are treated strictly read-only.
public enum ClientImporter {
    public struct ImportResult: Sendable, Equatable {
        public let clientRoot: URL
        public let inspection: ClientInspectionReport
        public let manifest: IntegrityManifest
        public let copiedFiles: Int
        public let totalBytes: Int64
    }

    /// Registers an existing client folder in place without copying or modifying any game file.
    /// Writes only `<client>/.tortoise/import-manifest.json` (and backs up original `realmlist.wtf` if present).
    public static func importInPlace(
        sourceFolder: URL,
        progress: (@Sendable (Int, Int, String) -> Void)? = nil
    ) throws -> ImportResult {
        let root = sourceFolder.standardizedFileURL
        let report = try ClientInspector.inspect(clientRoot: root)
        let manifest = try IntegrityManifest.generate(
            for: root,
            sourceDescription: "local-folder-in-place",
            progress: progress
        )
        try manifest.save(to: root)
        try RealmlistManager.ensureOriginalBackups(in: root)
        let total = manifest.entries.reduce(Int64(0)) { $0 + $1.size }
        return ImportResult(
            clientRoot: root,
            inspection: report,
            manifest: manifest,
            copiedFiles: 0,
            totalBytes: total
        )
    }

    /// Copies a clean client folder to `destination` (supports external SSDs).
    /// Source is NEVER modified or deleted. Uses staging + SHA-256 verification + atomic promote.
    public static func copyClient(
        from sourceFolder: URL,
        to destinationFolder: URL,
        progress: (@Sendable (Int64, Int64, String) -> Void)? = nil
    ) throws -> ImportResult {
        let srcRoot = sourceFolder.standardizedFileURL
        let dstRoot = destinationFolder.standardizedFileURL
        // A path may be an alias, may end in a slash, or may not exist yet.
        // Compare existing ancestors by filesystem identity, not spelling.
        func contains(_ parent: URL, _ child: URL) throws -> Bool {
            let fm = FileManager.default
            guard fm.fileExists(atPath: parent.path) else { return false }
            let keys: Set<URLResourceKey> = [.fileResourceIdentifierKey]
            guard let identity = try parent.resourceValues(forKeys: keys).fileResourceIdentifier else {
                throw ClientImporterError.invalidDestination
            }
            var cursor = child
            while !fm.fileExists(atPath: cursor.path) {
                guard cursor.pathComponents.count > 1 else { throw ClientImporterError.invalidDestination }
                cursor.deleteLastPathComponent()
            }
            cursor = cursor.resolvingSymlinksInPath()
            while true {
                let current = try cursor.resourceValues(forKeys: keys).fileResourceIdentifier
                if identity.isEqual(current) { return true }
                if cursor.pathComponents.count <= 1 { return false }
                cursor.deleteLastPathComponent()
            }
        }
        guard try !contains(srcRoot, dstRoot), try !contains(dstRoot, srcRoot) else {
            throw ClientImporterError.invalidDestination
        }
        if let info = SafeFileInfo(lstatAt: dstRoot) {
            guard info.isDirectory, !info.isSymlink,
                  try FileManager.default.contentsOfDirectory(atPath: dstRoot.path).allSatisfy({ $0 == ".DS_Store" })
            else { throw ClientImporterError.invalidDestination }
        }

        // 1. Validate source before touching destination.
        _ = try ClientInspector.inspect(clientRoot: srcRoot)
        let files = IntegrityManifest.enumerateClientFiles(in: srcRoot)
        var planned: [(rel: String, srcURL: URL, size: Int64, mtime: Int64)] = []
        var totalBytes: Int64 = 0
        for rel in files {
            let srcURL = try SafeFS.containedURL(for: rel, in: srcRoot)
            guard let info = SafeFileInfo(lstatAt: srcURL), info.isRegularFile else { continue }
            planned.append((rel, srcURL, info.size, info.modifiedNanoseconds))
            totalBytes += info.size
        }

        // 2. Check destination disk space (full payload + headroom).
        let fm = FileManager.default
        try fm.createDirectory(at: dstRoot, withIntermediateDirectories: true)
        try SafeFS.ensureSpace(forBytes: totalBytes, at: dstRoot)

        // 3. Stage copy under `<dst>/.tortoise/incoming/import-<uuid>/` using collision-free keys.
        let stagingDir = dstRoot
            .appending(path: LauncherIdentity.clientStateFolderName, directoryHint: .isDirectory)
            .appending(path: "incoming", directoryHint: .isDirectory)
            .appending(path: "import-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        var entries: [IntegrityManifest.Entry] = []
        entries.reserveCapacity(planned.count)
        var copiedBytes: Int64 = 0

        for item in planned {
            try Task.checkCancellation()
            let stagedFile = stagingDir.appending(path: SafeFS.stagingKey(for: item.rel))
            try fm.copyItem(at: item.srcURL, to: stagedFile)
            let srcHash = try SafeFS.sha256(ofFileAt: item.srcURL)
            let stagedHash = try SafeFS.sha256(ofFileAt: stagedFile)
            guard srcHash == stagedHash else {
                throw ClientImporterError.copyChecksumMismatch(item.rel)
            }
            let targetURL = try SafeFS.containedURL(for: item.rel, in: dstRoot)
            try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: stagedFile, to: targetURL)
            copiedBytes += item.size
            progress?(copiedBytes, totalBytes, item.rel)

            let finalInfo = SafeFileInfo(lstatAt: targetURL)
            entries.append(IntegrityManifest.Entry(
                relativePath: item.rel,
                size: item.size,
                modifiedNanoseconds: finalInfo?.modifiedNanoseconds ?? item.mtime,
                sha256: stagedHash,
                isProtectedBaseFile: IntegrityManifest.isProtectedBasePath(item.rel)
            ))
        }

        let manifest = IntegrityManifest(sourceDescription: "local-folder-copy", entries: entries)
        try manifest.save(to: dstRoot)
        try RealmlistManager.ensureOriginalBackups(in: dstRoot)
        let inspection = try ClientInspector.inspect(clientRoot: dstRoot)
        return ImportResult(
            clientRoot: dstRoot,
            inspection: inspection,
            manifest: manifest,
            copiedFiles: entries.count,
            totalBytes: totalBytes
        )
    }

    public struct UninstallResult: Sendable, Equatable {
        public var removedPaths: [String] = []
        public var restoredRealmlist: Bool = false
        public var skippedPaths: [String] = []
    }

    /// Cleanly removes Tortoise launcher state while preserving the user's game client folder
    /// unless `deleteGameClient` is explicitly set to `true` (`P2-12`).
    public static func uninstallLauncherData(
        paths: LauncherPaths = LauncherPaths(),
        clientRoot: URL? = nil,
        keepServersConfig: Bool = false,
        removeClientStateDir: Bool = true,
        restoreOriginalRealmlist: Bool = true,
        deleteGameClient: Bool = false
    ) throws -> UninstallResult {
        let fm = FileManager.default
        var result = UninstallResult()

        if let clientRoot {
            let root = clientRoot.standardizedFileURL
            if restoreOriginalRealmlist {
                result.restoredRealmlist = (try? RealmlistManager.restoreOriginalBackups(in: root)) ?? false
            }
            if removeClientStateDir {
                let stateDir = root.appending(path: LauncherIdentity.clientStateFolderName, directoryHint: .isDirectory)
                if fm.fileExists(atPath: stateDir.path(percentEncoded: false)) {
                    try fm.removeItem(at: stateDir)
                    result.removedPaths.append(stateDir.path(percentEncoded: false))
                }
            }
            if deleteGameClient {
                if fm.fileExists(atPath: root.path(percentEncoded: false)) {
                    try fm.removeItem(at: root)
                    result.removedPaths.append(root.path(percentEncoded: false))
                }
            } else {
                result.skippedPaths.append(root.path(percentEncoded: false))
            }
        }

        if fm.fileExists(atPath: paths.root.path(percentEncoded: false)) {
            if keepServersConfig && fm.fileExists(atPath: paths.serversFile.path(percentEncoded: false)) {
                let children = (try? fm.contentsOfDirectory(atPath: paths.root.path(percentEncoded: false))) ?? []
                for name in children where name != "servers.json" {
                    let target = paths.root.appending(path: name)
                    try fm.removeItem(at: target)
                    result.removedPaths.append(target.path(percentEncoded: false))
                }
            } else {
                try fm.removeItem(at: paths.root)
                result.removedPaths.append(paths.root.path(percentEncoded: false))
            }
        }

        return result
    }
}

public enum ClientImporterError: Error, Equatable, LocalizedError {
    case invalidDestination
    case copyChecksumMismatch(String)

    public var errorDescription: String? {
        switch self {
        case .invalidDestination: "Choose an empty folder outside the current game folder. Create a new folder in the picker if needed."
        case .copyChecksumMismatch(let path): "Copied file checksum mismatch for \(path)."
        }
    }
}

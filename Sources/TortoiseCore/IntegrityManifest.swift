import Foundation

/// SHA-256 baseline captured when a clean client is imported (`P2-11`).
/// Used to verify file integrity and surface unexpected files without ever deleting them.
public struct IntegrityManifest: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
        public let relativePath: String
        public let size: Int64
        public let modifiedNanoseconds: Int64
        public let sha256: String
        /// Base archives, `WoW.exe`, and original client DLLs are protected from patch/repair mutation.
        public let isProtectedBaseFile: Bool

        public init(relativePath: String, size: Int64, modifiedNanoseconds: Int64, sha256: String, isProtectedBaseFile: Bool) {
            self.relativePath = relativePath
            self.size = size
            self.modifiedNanoseconds = modifiedNanoseconds
            self.sha256 = sha256.lowercased()
            self.isProtectedBaseFile = isProtectedBaseFile
        }
    }

    public let schemaVersion: Int
    public let createdAt: Date
    public let sourceDescription: String
    public let entries: [Entry]

    public init(schemaVersion: Int = 1, createdAt: Date = Date(), sourceDescription: String, entries: [Entry]) {
        self.schemaVersion = schemaVersion
        self.createdAt = createdAt
        self.sourceDescription = sourceDescription
        self.entries = entries.sorted { $0.relativePath.lowercased() < $1.relativePath.lowercased() }
    }

    public static func manifestURL(in clientRoot: URL) -> URL {
        clientRoot.standardizedFileURL
            .appending(path: LauncherIdentity.clientStateFolderName, directoryHint: .isDirectory)
            .appending(path: "import-manifest.json", directoryHint: .notDirectory)
    }

    /// Walks regular non-symlink files inside `clientRoot` (skipping `.tortoise/`, `WDB/`, `Logs/`, `Errors/`).
    public static func generate(
        for clientRoot: URL,
        sourceDescription: String,
        progress: (@Sendable (Int, Int, String) -> Void)? = nil
    ) throws -> IntegrityManifest {
        let root = clientRoot.standardizedFileURL
        let files = enumerateClientFiles(in: root)
        var entries: [Entry] = []
        entries.reserveCapacity(files.count)
        for (index, rel) in files.enumerated() {
            try Task.checkCancellation()
            let url = try SafeFS.containedURL(for: rel, in: root)
            guard let info = SafeFileInfo(lstatAt: url), info.isRegularFile else { continue }
            progress?(index + 1, files.count, rel)
            let hash = try SafeFS.sha256(ofFileAt: url)
            entries.append(Entry(
                relativePath: rel,
                size: info.size,
                modifiedNanoseconds: info.modifiedNanoseconds,
                sha256: hash,
                isProtectedBaseFile: isProtectedBasePath(rel)
            ))
        }
        return IntegrityManifest(sourceDescription: sourceDescription, entries: entries)
    }

    public func save(to clientRoot: URL) throws {
        let url = Self.manifestURL(in: clientRoot)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    public static func load(from clientRoot: URL) throws -> IntegrityManifest {
        let url = manifestURL(in: clientRoot)
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(IntegrityManifest.self, from: data)
    }

    /// Outcome of verifying a client directory against its import-time SHA-256 manifest.
    public struct VerificationReport: Sendable, Equatable {
        public var verified: [String] = []
        public var missing: [String] = []
        public var modified: [String] = []
        public var symlinkViolations: [String] = []
        /// Files present on disk that were not in the import manifest. NEVER deleted automatically.
        public var unexpectedFiles: [String] = []

        public var isClean: Bool {
            missing.isEmpty && modified.isEmpty && symlinkViolations.isEmpty && unexpectedFiles.isEmpty
        }

        public var baseIntegrityOK: Bool {
            missing.isEmpty && modified.isEmpty && symlinkViolations.isEmpty
        }
    }

    /// Streams SHA-256 verification for every manifest entry and reports unexpected files.
    public func verify(
        in clientRoot: URL,
        progress: (@Sendable (Int, Int, String) -> Void)? = nil
    ) throws -> VerificationReport {
        let root = clientRoot.standardizedFileURL
        var report = VerificationReport()
        let knownLower = Set(entries.map { $0.relativePath.lowercased() })

        for (idx, entry) in entries.enumerated() {
            try Task.checkCancellation()
            progress?(idx + 1, entries.count, entry.relativePath)
            let url: URL
            do {
                url = try SafeFS.containedURL(for: entry.relativePath, in: root)
            } catch SafeFSError.symlinkDetected {
                report.symlinkViolations.append(entry.relativePath)
                continue
            } catch SafeFSError.escapesRoot {
                report.symlinkViolations.append(entry.relativePath)
                continue
            }
            guard let info = SafeFileInfo(lstatAt: url) else {
                report.missing.append(entry.relativePath)
                continue
            }
            guard info.isRegularFile else {
                report.symlinkViolations.append(entry.relativePath)
                continue
            }
            if info.size != entry.size {
                report.modified.append(entry.relativePath)
                continue
            }
            let digest = try SafeFS.sha256(ofFileAt: url)
            if digest == entry.sha256 {
                report.verified.append(entry.relativePath)
            } else {
                report.modified.append(entry.relativePath)
            }
        }

        let currentFiles = Self.enumerateClientFiles(in: root)
        for rel in currentFiles where !knownLower.contains(rel.lowercased()) {
            report.unexpectedFiles.append(rel)
        }
        report.unexpectedFiles.sort()
        return report
    }

    /// Directories excluded from baseline/unexpected-file tracking because the game or launcher mutates them normally.
    public static func isIgnoredTopLevel(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower == LauncherIdentity.clientStateFolderName.lowercased()
            || lower == "wdb"
            || lower == "logs"
            || lower == "errors"
            || lower == "screenshots"
            || lower == ".ds_store"
    }

    public static func isProtectedBasePath(_ relativePath: String) -> Bool {
        let lower = relativePath.lowercased()
        if lower == "wow.exe" || lower == "turtlewow.exe" || lower == "twpatcher.exe" { return true }
        if lower.hasPrefix("data/") && lower.hasSuffix(".mpq") { return true }
        return false
    }

    /// Enumerates relative POSIX paths for regular files inside `root`, skipping ignored dirs and symlinks.
    public static func enumerateClientFiles(in root: URL) -> [String] {
        let fm = FileManager.default
        var results: [String] = []
        func walk(dir: URL, prefix: String) {
            guard let children = try? fm.contentsOfDirectory(atPath: dir.path(percentEncoded: false)) else { return }
            for name in children.sorted() {
                if prefix.isEmpty && isIgnoredTopLevel(name) { continue }
                if name == ".DS_Store" { continue }
                let childURL = dir.appending(path: name)
                guard let info = SafeFileInfo(lstatAt: childURL) else { continue }
                let rel = prefix.isEmpty ? name : "\(prefix)/\(name)"
                if info.isSymlink {
                    continue
                } else if info.isDirectory {
                    walk(dir: childURL, prefix: rel)
                } else if info.isRegularFile {
                    results.append(rel)
                }
            }
        }
        walk(dir: root, prefix: "")
        return results
    }
}

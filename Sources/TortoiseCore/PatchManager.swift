import CryptoKit
import Foundation

/// A locally stored record for a launcher-managed custom MPQ patch in `<clientRoot>/.tortoise/patches.json`.
public struct PatchRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var displayName: String
    public var filename: String
    public var description: String
    public var version: String
    public var source: String
    public var sha256: String
    public var size: Int64
    public var enabled: Bool
    public var installedAt: Date
    public var requires: [String]
    public var conflicts: [String]

    public init(
        id: String? = nil,
        displayName: String,
        filename: String,
        description: String = "",
        version: String = "1.0.0",
        source: String,
        sha256: String,
        size: Int64,
        enabled: Bool = true,
        installedAt: Date = Date(),
        requires: [String] = [],
        conflicts: [String] = []
    ) {
        self.id = (id ?? filename).lowercased()
        self.displayName = displayName
        self.filename = filename
        self.description = description
        self.version = version
        self.source = source
        self.sha256 = sha256.lowercased()
        self.size = size
        self.enabled = enabled
        self.installedAt = installedAt
        self.requires = requires
        self.conflicts = conflicts
    }
}

/// Combined view of an MPQ file in `Data/` with its managed record and base-client protection status.
public struct ManagedPatch: Sendable, Equatable, Identifiable {
    public var id: String { diskFilename.lowercased() }
    /// Logical `.mpq` filename (without `.disabled`).
    public let filename: String
    /// Actual filename on disk in `Data/` (e.g. `patch-a.mpq` or `patch-a.mpq.disabled`).
    public let diskFilename: String
    public let isEnabled: Bool
    public let size: Int64
    public let record: PatchRecord?
    public let isBaseClientProtected: Bool
    public let isSymlink: Bool

    public init(
        filename: String,
        diskFilename: String,
        isEnabled: Bool,
        size: Int64,
        record: PatchRecord?,
        isBaseClientProtected: Bool,
        isSymlink: Bool = false
    ) {
        self.filename = filename
        self.diskFilename = diskFilename
        self.isEnabled = isEnabled
        self.size = size
        self.record = record
        self.isBaseClientProtected = isBaseClientProtected
        self.isSymlink = isSymlink
    }
}

/// Metadata for a backed-up managed patch stored under `<clientRoot>/.tortoise/backups/patches/<id>/`.
public struct PatchBackup: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let filename: String
    public let originalWasEnabled: Bool
    public let sha256: String
    public let size: Int64
    public let createdAt: Date
    public let record: PatchRecord?

    public init(
        id: String,
        filename: String,
        originalWasEnabled: Bool,
        sha256: String,
        size: Int64,
        createdAt: Date = Date(),
        record: PatchRecord?
    ) {
        self.id = id
        self.filename = filename
        self.originalWasEnabled = originalWasEnabled
        self.sha256 = sha256.lowercased()
        self.size = size
        self.createdAt = createdAt
        self.record = record
    }
}

/// Conflict or integrity issue detected across `Data/` MPQs and `patches.json`.
public struct PatchConflict: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, Equatable {
        case baseClientCollision
        case duplicateSlot
        case missingRequirement
        case mutualConflict
        case symlinkDetected
    }

    public let id: String
    public let kind: Kind
    public let patchFilename: String
    public let relatedFilename: String?
    public let message: String

    public init(kind: Kind, patchFilename: String, relatedFilename: String? = nil, message: String) {
        self.id = "\(kind.rawValue):\(patchFilename.lowercased()):\(relatedFilename?.lowercased() ?? "")"
        self.kind = kind
        self.patchFilename = patchFilename
        self.relatedFilename = relatedFilename
        self.message = message
    }
}

/// Opt-in custom patch repository manifest (empty by default; zero hardcoded external patch feeds).
public struct PatchRepoManifest: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let name: String
    public let entries: [PatchRepoEntry]

    public init(schemaVersion: Int = 1, name: String, entries: [PatchRepoEntry] = []) {
        self.schemaVersion = schemaVersion
        self.name = name
        self.entries = entries
    }
}

/// A single entry in a user-configured custom patch repository.
public struct PatchRepoEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { filename.lowercased() }
    public let filename: String
    public let displayName: String
    public let description: String
    public let version: String
    public let url: URL
    public let size: Int64
    public let sha256: String
    public let requires: [String]
    public let conflicts: [String]

    public init(
        filename: String,
        displayName: String,
        description: String = "",
        version: String = "1.0.0",
        url: URL,
        size: Int64,
        sha256: String,
        requires: [String] = [],
        conflicts: [String] = []
    ) {
        self.filename = filename
        self.displayName = displayName
        self.description = description
        self.version = version
        self.url = url
        self.size = size
        self.sha256 = sha256.lowercased()
        self.requires = requires
        self.conflicts = conflicts
    }
}

public enum PatchManagerError: Error, Equatable, LocalizedError {
    case invalidFilename(String)
    case protectedBaseFile(String)
    case notAnMPQ(String)
    case symlinkNotAllowed(String)
    case missingPatch(String)
    case caseInsensitiveCollision(requested: String, existing: String)
    case duplicateSlot(String)
    case checksumMismatch(filename: String, expected: String, actual: String)
    case invalidRepositoryEntry(String)
    case backupNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .invalidFilename(let name):
            "Invalid patch filename '\(name)'. Expected 'patch-<slug>.mpq' with safe ASCII characters."
        case .protectedBaseFile(let name):
            "'\(name)' is a protected base-client file and cannot be modified, disabled, or removed."
        case .notAnMPQ(let name):
            "'\(name)' is not a valid MPQ archive (expected MPQ\\x1A or MPQ\\x1B header)."
        case .symlinkNotAllowed(let path):
            "Symlink is not allowed for patch path '\(path)'."
        case .missingPatch(let name):
            "Patch '\(name)' was not found in the Data directory."
        case .caseInsensitiveCollision(let requested, let existing):
            "Patch filename '\(requested)' collides case-insensitively with existing '\(existing)'."
        case .duplicateSlot(let name):
            "Multiple patch files occupy the same slot for '\(name)'."
        case .checksumMismatch(let filename, let expected, let actual):
            "SHA-256 mismatch for '\(filename)': expected \(expected), got \(actual)."
        case .invalidRepositoryEntry(let reason):
            "Invalid patch repository entry: \(reason)"
        case .backupNotFound(let id):
            "Patch backup '\(id)' could not be found."
        }
    }
}

/// Manages optional user-supplied or user-configured custom MPQ patches (`P4-07`..`P4-09`).
/// Installs zero optional MPQs by default and has zero OctoWoW/Project Reforged coupling.
public enum PatchManager {
    /// No default optional MPQs are bundled or enabled.
    public static let defaultPatches: [PatchRecord] = []
    /// No default external patch repositories are configured.
    public static let defaultRepositories: [PatchRepoManifest] = []

    /// Hard-protected client system filenames (lowercased) that patch operations must never touch.
    public static let hardProtectedNames: Set<String> = [
        "wow.exe",
        "turtlewow.exe",
        "twpatcher.exe",
        "realmlist.wtf",
        "wtf/config.wtf",
        "config.wtf",
        "dlls.txt",
    ]

    private static let disabledSuffix = ".disabled"

    // MARK: - Paths

    public static func dataDirectory(in clientRoot: URL) -> URL {
        clientRoot.standardizedFileURL.appending(path: "Data", directoryHint: .isDirectory)
    }

    public static func recordsURL(in clientRoot: URL) -> URL {
        clientRoot.standardizedFileURL
            .appending(path: LauncherIdentity.clientStateFolderName, directoryHint: .isDirectory)
            .appending(path: "patches.json", directoryHint: .notDirectory)
    }

    public static func incomingPatchesDirectory(in clientRoot: URL) -> URL {
        clientRoot.standardizedFileURL
            .appending(path: LauncherIdentity.clientStateFolderName, directoryHint: .isDirectory)
            .appending(path: "incoming", directoryHint: .isDirectory)
            .appending(path: "patches", directoryHint: .isDirectory)
    }

    public static func backupsDirectory(in clientRoot: URL) -> URL {
        clientRoot.standardizedFileURL
            .appending(path: LauncherIdentity.clientStateFolderName, directoryHint: .isDirectory)
            .appending(path: "backups", directoryHint: .isDirectory)
            .appending(path: "patches", directoryHint: .isDirectory)
    }

    // MARK: - Validation & Protection

    /// Verifies that `url` is a regular non-symlink file beginning with `MPQ\x1A` or `MPQ\x1B`.
    public static func isMPQFile(at url: URL) -> Bool {
        guard let info = SafeFileInfo(lstatAt: url), info.isRegularFile, info.size >= 4 else {
            return false
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 4), head.count == 4 else { return false }
        let bytes = [UInt8](head)
        return bytes[0] == 0x4D && bytes[1] == 0x50 && bytes[2] == 0x51 && (bytes[3] == 0x1A || bytes[3] == 0x1B)
    }

    /// Validates a patch filename: must be a safe single component matching `patch-<slug>.mpq`.
    @discardableResult
    public static func validatePatchFilename(_ filename: String) throws -> String {
        guard SafeFS.isSafeComponent(filename) else {
            throw PatchManagerError.invalidFilename(filename)
        }
        let lower = filename.lowercased()
        guard lower.hasPrefix("patch-"), lower.hasSuffix(".mpq") else {
            throw PatchManagerError.invalidFilename(filename)
        }
        let slugStart = filename.index(filename.startIndex, offsetBy: "patch-".count)
        let slugEnd = filename.index(filename.endIndex, offsetBy: -".mpq".count)
        guard slugStart < slugEnd else {
            throw PatchManagerError.invalidFilename(filename)
        }
        let slug = filename[slugStart..<slugEnd]
        let validSlug = slug.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 0x30 && scalar.value <= 0x39) // 0-9
                || (scalar.value >= 0x41 && scalar.value <= 0x5A) // A-Z
                || (scalar.value >= 0x61 && scalar.value <= 0x7A) // a-z
                || scalar == "-" || scalar == "_"
        }
        guard validSlug,
              SafeFS.isSafeComponent(String(slug)),
              slug.contains(where: { $0.isLetter || $0.isNumber }) else {
            throw PatchManagerError.invalidFilename(filename)
        }
        return filename
    }

    /// Returns the lowercased set of `Data/` filenames protected by `IntegrityManifest`, if present.
    private static func protectedDataFilenames(in clientRoot: URL) -> Set<String> {
        var protected = Set<String>()
        if let manifest = try? IntegrityManifest.load(from: clientRoot) {
            for entry in manifest.entries {
                let lower = entry.relativePath.lowercased()
                if lower.hasPrefix("data/") {
                    protected.insert(String(lower.dropFirst("data/".count)))
                } else {
                    protected.insert(lower)
                }
            }
        }
        return protected
    }

    public static func isProtectedTarget(_ filename: String, in clientRoot: URL) -> Bool {
        let logical = logicalMPQName(fromDiskName: filename).lowercased()
        let rawLower = filename.lowercased()
        if hardProtectedNames.contains(rawLower) || hardProtectedNames.contains(logical) {
            return true
        }
        let manifestProtected = protectedDataFilenames(in: clientRoot)
        if manifestProtected.contains(rawLower) || manifestProtected.contains(logical) {
            return true
        }
        if logical.hasPrefix("data/") {
            let stripped = String(logical.dropFirst("data/".count))
            return manifestProtected.contains(stripped)
        }
        return false
    }

    private static func logicalMPQName(fromDiskName name: String) -> String {
        if name.lowercased().hasSuffix(disabledSuffix) {
            return String(name.dropLast(disabledSuffix.count))
        }
        return name
    }

    private static func isMPQDiskFilename(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasSuffix(".mpq") || lower.hasSuffix(".mpq.disabled")
    }

    // MARK: - Records Persistence

    public static func loadRecords(in clientRoot: URL) throws -> [PatchRecord] {
        let url = recordsURL(in: clientRoot)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            return []
        }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([PatchRecord].self, from: data)
            .sorted { $0.filename.lowercased() < $1.filename.lowercased() }
    }

    private static func saveRecords(_ records: [PatchRecord], in clientRoot: URL) throws {
        let url = recordsURL(in: clientRoot)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let sorted = records.sorted { $0.filename.lowercased() < $1.filename.lowercased() }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(sorted).write(to: url, options: .atomic)
    }

    // MARK: - Listing

    /// Lists all `.mpq` and `.mpq.disabled` archives in `Data/`, enriched with `PatchRecord` and protection status.
    public static func listPatches(in clientRoot: URL) -> [ManagedPatch] {
        let dataDir = dataDirectory(in: clientRoot)
        guard let children = try? FileManager.default.contentsOfDirectory(atPath: dataDir.path(percentEncoded: false)) else {
            return []
        }
        let records = (try? loadRecords(in: clientRoot)) ?? []
        let recordMap = Dictionary(uniqueKeysWithValues: records.map { ($0.filename.lowercased(), $0) })
        let manifestProtected = protectedDataFilenames(in: clientRoot)

        return children.compactMap { name -> ManagedPatch? in
            guard isMPQDiskFilename(name) else { return nil }
            let url = dataDir.appending(path: name)
            guard let info = SafeFileInfo(lstatAt: url) else { return nil }
            let enabled = !name.lowercased().hasSuffix(disabledSuffix)
            let logical = logicalMPQName(fromDiskName: name)
            let logicalLower = logical.lowercased()
            let protected = hardProtectedNames.contains(name.lowercased())
                || hardProtectedNames.contains(logicalLower)
                || manifestProtected.contains(name.lowercased())
                || manifestProtected.contains(logicalLower)
            return ManagedPatch(
                filename: logical,
                diskFilename: name,
                isEnabled: enabled,
                size: info.size,
                record: recordMap[logical.lowercased()],
                isBaseClientProtected: protected,
                isSymlink: info.isSymlink
            )
        }
        .sorted { ($0.filename.lowercased(), $0.isEnabled ? 0 : 1) < ($1.filename.lowercased(), $1.isEnabled ? 0 : 1) }
    }

    // MARK: - Local Import

    /// Imports a local MPQ file into `Data/<filename>`, staging and verifying SHA-256 before atomic promotion.
    @discardableResult
    public static func importLocalPatch(
        from sourceURL: URL,
        filename: String,
        displayName: String? = nil,
        description: String = "",
        version: String = "1.0.0",
        requires: [String] = [],
        conflicts: [String] = [],
        in clientRoot: URL
    ) throws -> PatchRecord {
        let validFilename = try validatePatchFilename(filename)
        if isProtectedTarget(validFilename, in: clientRoot) {
            throw PatchManagerError.protectedBaseFile(validFilename)
        }
        guard let sourceInfo = SafeFileInfo(lstatAt: sourceURL) else {
            throw PatchManagerError.notAnMPQ(sourceURL.lastPathComponent)
        }
        if sourceInfo.isSymlink {
            throw PatchManagerError.symlinkNotAllowed(sourceURL.lastPathComponent)
        }
        guard sourceInfo.isRegularFile, isMPQFile(at: sourceURL) else {
            throw PatchManagerError.notAnMPQ(sourceURL.lastPathComponent)
        }

        let dataDir = dataDirectory(in: clientRoot)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try checkSlotCollisions(for: validFilename, in: clientRoot)
        try SafeFS.ensureSpace(forBytes: sourceInfo.size, at: dataDir)

        let sourceSHA = try SafeFS.sha256(ofFileAt: sourceURL)
        let stagingDir = incomingPatchesDirectory(in: clientRoot)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        let stagedURL = stagingDir.appending(path: SafeFS.stagingKey(for: "local/\(validFilename)/\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: stagedURL) }

        try FileManager.default.copyItem(at: sourceURL, to: stagedURL)
        let stagedSHA = try SafeFS.sha256(ofFileAt: stagedURL)
        guard stagedSHA == sourceSHA else {
            throw PatchManagerError.checksumMismatch(filename: validFilename, expected: sourceSHA, actual: stagedSHA)
        }

        // Back up any existing managed patch occupying this slot before atomic replacement.
        if let existing = existingDiskFiles(for: validFilename, in: clientRoot).first {
            let existingURL = try SafeFS.containedURL(for: "Data/\(existing.diskFilename)", in: clientRoot)
            if existing.isBaseClientProtected {
                throw PatchManagerError.protectedBaseFile(existing.diskFilename)
            }
            if existing.record != nil {
                _ = try createBackup(for: existing, at: existingURL, in: clientRoot)
            }
            if existing.diskFilename != validFilename {
                try SafeFS.moveToTrash(at: existingURL)
            }
        }

        let destinationURL = try SafeFS.containedURL(for: "Data/\(validFilename)", in: clientRoot)
        try SafeFS.atomicReplace(from: stagedURL, to: destinationURL)

        let record = PatchRecord(
            displayName: displayName ?? validFilename,
            filename: validFilename,
            description: description,
            version: version,
            source: "local:\(sourceURL.lastPathComponent)",
            sha256: stagedSHA,
            size: sourceInfo.size,
            enabled: true,
            installedAt: Date(),
            requires: requires,
            conflicts: conflicts
        )
        var records = try loadRecords(in: clientRoot)
        records.removeAll { $0.filename.lowercased() == validFilename.lowercased() }
        records.append(record)
        try saveRecords(records, in: clientRoot)
        return record
    }

    // MARK: - Enable / Disable

    /// Enables or disables a managed patch by toggling `<name>.mpq` <-> `<name>.mpq.disabled`.
    public static func setEnabled(_ enabled: Bool, filename: String, in clientRoot: URL) throws {
        let validFilename = try validatePatchFilename(filename)
        if isProtectedTarget(validFilename, in: clientRoot) {
            throw PatchManagerError.protectedBaseFile(validFilename)
        }

        let matches = existingDiskFiles(for: validFilename, in: clientRoot)
        guard !matches.isEmpty else {
            throw PatchManagerError.missingPatch(validFilename)
        }
        if matches.count > 1 {
            throw PatchManagerError.duplicateSlot(validFilename)
        }
        let current = matches[0]
        if current.isSymlink {
            throw PatchManagerError.symlinkNotAllowed("Data/\(current.diskFilename)")
        }
        if current.isBaseClientProtected {
            throw PatchManagerError.protectedBaseFile(current.diskFilename)
        }
        if current.filename != validFilename {
            throw PatchManagerError.caseInsensitiveCollision(requested: validFilename, existing: current.diskFilename)
        }
        if current.isEnabled == enabled {
            return
        }

        let sourceURL = try SafeFS.containedURL(for: "Data/\(current.diskFilename)", in: clientRoot)
        let targetName = enabled ? validFilename : "\(validFilename)\(disabledSuffix)"
        let targetURL = try SafeFS.containedURL(for: "Data/\(targetName)", in: clientRoot)
        try SafeFS.atomicReplace(from: sourceURL, to: targetURL)

        var records = try loadRecords(in: clientRoot)
        if let idx = records.firstIndex(where: { $0.filename.lowercased() == validFilename.lowercased() }) {
            records[idx].enabled = enabled
            try saveRecords(records, in: clientRoot)
        }
    }

    // MARK: - Remove, Backups & Rollback

    /// Backs up a managed patch to `.tortoise/backups/patches/`, moves the file in `Data/` to Trash,
    /// and removes its record from `.tortoise/patches.json`. Never permanently deletes silently.
    @discardableResult
    public static func remove(filename: String, in clientRoot: URL) throws -> PatchBackup {
        let validFilename = try validatePatchFilename(filename)
        if isProtectedTarget(validFilename, in: clientRoot) {
            throw PatchManagerError.protectedBaseFile(validFilename)
        }

        let matches = existingDiskFiles(for: validFilename, in: clientRoot)
        guard !matches.isEmpty else {
            throw PatchManagerError.missingPatch(validFilename)
        }
        if matches.count > 1 {
            throw PatchManagerError.duplicateSlot(validFilename)
        }
        let current = matches[0]
        if current.isSymlink {
            throw PatchManagerError.symlinkNotAllowed("Data/\(current.diskFilename)")
        }
        if current.isBaseClientProtected {
            throw PatchManagerError.protectedBaseFile(current.diskFilename)
        }
        if current.filename != validFilename {
            throw PatchManagerError.caseInsensitiveCollision(requested: validFilename, existing: current.diskFilename)
        }

        let fileURL = try SafeFS.containedURL(for: "Data/\(current.diskFilename)", in: clientRoot)
        let backup = try createBackup(for: current, at: fileURL, in: clientRoot)
        try SafeFS.moveToTrash(at: fileURL)

        var records = try loadRecords(in: clientRoot)
        records.removeAll { $0.filename.lowercased() == validFilename.lowercased() }
        try saveRecords(records, in: clientRoot)
        return backup
    }

    /// Lists all patch backups stored under `.tortoise/backups/patches/`, newest first.
    public static func listBackups(in clientRoot: URL) -> [PatchBackup] {
        let dir = backupsDirectory(in: clientRoot)
        guard let ids = try? FileManager.default.contentsOfDirectory(atPath: dir.path(percentEncoded: false)) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return ids.compactMap { id -> PatchBackup? in
            guard SafeFS.isSafeComponent(id) else { return nil }
            let metaURL = dir.appending(path: id, directoryHint: .isDirectory).appending(path: "backup.json")
            guard let info = SafeFileInfo(lstatAt: metaURL), info.isRegularFile,
                  let data = try? Data(contentsOf: metaURL) else {
                return nil
            }
            return try? decoder.decode(PatchBackup.self, from: data)
        }
        .sorted { $0.createdAt > $1.createdAt }
    }

    /// Restores a backed-up managed patch with SHA-256 verification and atomic promotion.
    @discardableResult
    public static func rollback(backupID: String, in clientRoot: URL) throws -> PatchRecord {
        try performRollback(backupID: backupID, in: clientRoot, recoveringFailedInstall: false)
    }

    @discardableResult
    private static func performRollback(backupID: String, in clientRoot: URL, recoveringFailedInstall: Bool) throws -> PatchRecord {
        guard SafeFS.isSafeComponent(backupID) else {
            throw PatchManagerError.backupNotFound(backupID)
        }
        let backupFolder = try SafeFS.containedURL(
            for: "\(LauncherIdentity.clientStateFolderName)/backups/patches/\(backupID)",
            in: clientRoot,
            allowStateDirectory: true
        )
        let metaURL = backupFolder.appending(path: "backup.json")
        guard let metaInfo = SafeFileInfo(lstatAt: metaURL), metaInfo.isRegularFile else {
            throw PatchManagerError.backupNotFound(backupID)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let backup = try decoder.decode(PatchBackup.self, from: Data(contentsOf: metaURL))

        let validFilename = try validatePatchFilename(backup.filename)
        if isProtectedTarget(validFilename, in: clientRoot) {
            throw PatchManagerError.protectedBaseFile(validFilename)
        }

        let backedUpFileURL = backupFolder.appending(path: validFilename)
        guard let fileInfo = SafeFileInfo(lstatAt: backedUpFileURL) else {
            throw PatchManagerError.backupNotFound(backupID)
        }
        if fileInfo.isSymlink {
            throw PatchManagerError.symlinkNotAllowed(backedUpFileURL.lastPathComponent)
        }
        guard fileInfo.isRegularFile, isMPQFile(at: backedUpFileURL) else {
            throw PatchManagerError.notAnMPQ(validFilename)
        }
        // Automatic recovery must verify and restore files even if cancellation triggered it.
        let actualSHA = try SafeFS.sha256(ofFileAt: backedUpFileURL, checkCancellation: !recoveringFailedInstall)
        guard actualSHA == backup.sha256 else {
            throw PatchManagerError.checksumMismatch(filename: validFilename, expected: backup.sha256, actual: actualSHA)
        }

        let dataDir = dataDirectory(in: clientRoot)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        if !recoveringFailedInstall {
            try SafeFS.ensureSpace(forBytes: fileInfo.size, at: dataDir)
        }

        let stagingDir = incomingPatchesDirectory(in: clientRoot)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        let stagedURL = stagingDir.appending(path: SafeFS.stagingKey(for: "rollback/\(backupID)/\(validFilename)"))
        defer { try? FileManager.default.removeItem(at: stagedURL) }

        try FileManager.default.copyItem(at: backedUpFileURL, to: stagedURL)
        let stagedSHA = try SafeFS.sha256(ofFileAt: stagedURL, checkCancellation: !recoveringFailedInstall)
        guard stagedSHA == backup.sha256 else {
            throw PatchManagerError.checksumMismatch(filename: validFilename, expected: backup.sha256, actual: stagedSHA)
        }

        let targetDiskName = backup.originalWasEnabled ? validFilename : "\(validFilename)\(disabledSuffix)"
        let existingMatches = existingDiskFiles(for: validFilename, in: clientRoot)
        if existingMatches.count > 1 {
            throw PatchManagerError.duplicateSlot(validFilename)
        }
        if let existing = existingMatches.first {
            if existing.isSymlink {
                throw PatchManagerError.symlinkNotAllowed("Data/\(existing.diskFilename)")
            }
            if existing.isBaseClientProtected {
                throw PatchManagerError.protectedBaseFile(existing.diskFilename)
            }
            if existing.filename != validFilename || existing.record == nil {
                throw PatchManagerError.caseInsensitiveCollision(requested: validFilename, existing: existing.diskFilename)
            }
            if existing.diskFilename != targetDiskName {
                let existingURL = try SafeFS.containedURL(for: "Data/\(existing.diskFilename)", in: clientRoot)
                try SafeFS.moveToTrash(at: existingURL)
            }
        }

        let destinationURL = try SafeFS.containedURL(for: "Data/\(targetDiskName)", in: clientRoot)
        try SafeFS.atomicReplace(from: stagedURL, to: destinationURL)

        var restoredRecord = backup.record ?? PatchRecord(
            displayName: validFilename,
            filename: validFilename,
            source: "backup:\(backupID)",
            sha256: backup.sha256,
            size: fileInfo.size,
            enabled: backup.originalWasEnabled
        )
        restoredRecord.enabled = backup.originalWasEnabled

        var records = try loadRecords(in: clientRoot)
        records.removeAll { $0.filename.lowercased() == validFilename.lowercased() }
        records.append(restoredRecord)
        try saveRecords(records, in: clientRoot)
        return restoredRecord
    }

    // MARK: - Conflict Detection

    /// Detects base-client collisions, duplicate/case-colliding slots, symlinks, missing requirements, and mutual conflicts.
    public static func detectConflicts(in clientRoot: URL) -> [PatchConflict] {
        var conflicts: [PatchConflict] = []
        let patches = listPatches(in: clientRoot)
        let records = (try? loadRecords(in: clientRoot)) ?? []

        for patch in patches where patch.isSymlink {
            conflicts.append(PatchConflict(
                kind: .symlinkDetected,
                patchFilename: patch.diskFilename,
                message: "Symlink detected at Data/\(patch.diskFilename)."
            ))
        }

        // Duplicate / ambiguous case-insensitive slots in Data/
        let grouped = Dictionary(grouping: patches, by: { $0.filename.lowercased() })
        for (_, group) in grouped where group.count > 1 {
            let names = group.map(\.diskFilename).sorted()
            conflicts.append(PatchConflict(
                kind: .duplicateSlot,
                patchFilename: names[0],
                relatedFilename: names[1],
                message: "Multiple files share the same patch slot: \(names.joined(separator: ", "))."
            ))
        }

        // Base-client collisions from patches.json
        for record in records where isProtectedTarget(record.filename, in: clientRoot) {
            conflicts.append(PatchConflict(
                kind: .baseClientCollision,
                patchFilename: record.filename,
                message: "Managed patch '\(record.filename)' collides with a protected base-client file."
            ))
        }

        // Enabled patches set (by lowercase filename and by slug)
        let enabledPatches = patches.filter { $0.isEnabled && !$0.isSymlink }
        let enabledFilenames = Set(enabledPatches.map { $0.filename.lowercased() })

        for record in records where enabledFilenames.contains(record.filename.lowercased()) {
            for req in record.requires {
                let normalizedReq = normalizePatchReference(req)
                if !enabledFilenames.contains(normalizedReq) {
                    conflicts.append(PatchConflict(
                        kind: .missingRequirement,
                        patchFilename: record.filename,
                        relatedFilename: req,
                        message: "'\(record.filename)' requires '\(req)', which is not enabled."
                    ))
                }
            }
            for conflict in record.conflicts {
                let normalizedConflict = normalizePatchReference(conflict)
                if enabledFilenames.contains(normalizedConflict) {
                    conflicts.append(PatchConflict(
                        kind: .mutualConflict,
                        patchFilename: record.filename,
                        relatedFilename: conflict,
                        message: "'\(record.filename)' conflicts with enabled patch '\(conflict)'."
                    ))
                }
            }
        }

        return conflicts.sorted { $0.id < $1.id }
    }

    // MARK: - Custom Repository Installation

    /// Validates an opt-in repository entry (HTTPS, non-OctoWoW, positive size, 64-hex SHA-256, safe patch filename).
    public static func validateRepoEntry(_ entry: PatchRepoEntry) throws {
        _ = try validatePatchFilename(entry.filename)
        guard OctoIsolation.isAllowedHTTPSDownload(entry.url) else {
            throw PatchManagerError.invalidRepositoryEntry("URL '\(entry.url.absoluteString)' must be HTTPS and non-OctoWoW.")
        }
        guard entry.size > 0 else {
            throw PatchManagerError.invalidRepositoryEntry("Entry '\(entry.filename)' must declare a positive byte size.")
        }
        let hex = entry.sha256.lowercased()
        guard hex.count == 64, hex.allSatisfy({ ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f") }) else {
            throw PatchManagerError.invalidRepositoryEntry("Entry '\(entry.filename)' must include a 64-hex SHA-256 digest.")
        }
    }

    /// Downloads, verifies (size + mandatory SHA-256 + MPQ magic), and atomically installs a single repository entry.
    @discardableResult
    public static func installFromRepository(
        _ entry: PatchRepoEntry,
        downloader: HTTPDownloader = HTTPDownloader(),
        in clientRoot: URL,
        progress: @escaping @Sendable (Int64) -> Void = { _ in }
    ) async throws -> PatchRecord {
        let records = try await installSet([entry], downloader: downloader, in: clientRoot) { _, _, bytes in
            progress(bytes)
        }
        return records[0]
    }

    /// Atomically installs a set of repository patches: stages and verifies ALL entries before promoting any.
    /// If promotion fails partway through, already-promoted patches and `patches.json` are rolled back.
    @discardableResult
    public static func installSet(
        _ entries: [PatchRepoEntry],
        downloader: HTTPDownloader = HTTPDownloader(),
        in clientRoot: URL,
        progress: @escaping @Sendable (Int, Int, Int64) -> Void = { _, _, _ in },
        beforePromote: (@Sendable (PatchRepoEntry) throws -> Void)? = nil
    ) async throws -> [PatchRecord] {
        guard !entries.isEmpty else { return [] }

        var seenLower = Set<String>()
        var totalBytes: Int64 = 0
        for entry in entries {
            try validateRepoEntry(entry)
            if isProtectedTarget(entry.filename, in: clientRoot) {
                throw PatchManagerError.protectedBaseFile(entry.filename)
            }
            let lower = entry.filename.lowercased()
            if !seenLower.insert(lower).inserted {
                throw PatchManagerError.duplicateSlot(entry.filename)
            }
            try checkSlotCollisions(for: entry.filename, in: clientRoot)
            totalBytes += entry.size
        }

        let dataDir = dataDirectory(in: clientRoot)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try SafeFS.ensureSpace(forBytes: totalBytes, at: dataDir)

        let stagingDir = incomingPatchesDirectory(in: clientRoot)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        var stagedItems: [(entry: PatchRepoEntry, stagedURL: URL)] = []
        defer {
            for item in stagedItems {
                try? FileManager.default.removeItem(at: item.stagedURL)
                try? FileManager.default.removeItem(at: item.stagedURL.appendingPathExtension("part"))
            }
        }

        // Phase 1: Stage & verify ALL entries before touching Data/ or patches.json.
        for (index, entry) in entries.enumerated() {
            let stagedURL = stagingDir.appending(path: SafeFS.stagingKey(for: "repo/\(entry.filename)/\(UUID().uuidString)"))
            stagedItems.append((entry, stagedURL))
            _ = try await downloader.download(entry.url, to: stagedURL, expectedSize: entry.size) { bytes in
                progress(index + 1, entries.count, bytes)
            }
            guard isMPQFile(at: stagedURL) else {
                throw PatchManagerError.notAnMPQ(entry.filename)
            }
            let actualSHA = try SafeFS.sha256(ofFileAt: stagedURL)
            let expectedSHA = entry.sha256.lowercased()
            guard actualSHA == expectedSHA else {
                throw PatchManagerError.checksumMismatch(filename: entry.filename, expected: expectedSHA, actual: actualSHA)
            }
        }

        // Phase 2: Promote all staged entries, rolling back on any failure.
        let originalRecords = try loadRecords(in: clientRoot)
        var promotedDestinations: [URL] = []
        var replacedBackups: [(destination: URL, backup: PatchBackup)] = []
        var installedRecords: [PatchRecord] = []

        do {
            for item in stagedItems {
                let entry = item.entry
                try beforePromote?(entry)
                try Task.checkCancellation()

                let existingMatches = existingDiskFiles(for: entry.filename, in: clientRoot)
                if existingMatches.count > 1 {
                    throw PatchManagerError.duplicateSlot(entry.filename)
                }
                if let existing = existingMatches.first {
                    let existingURL = try SafeFS.containedURL(for: "Data/\(existing.diskFilename)", in: clientRoot)
                    if existing.isSymlink {
                        throw PatchManagerError.symlinkNotAllowed("Data/\(existing.diskFilename)")
                    }
                    if existing.isBaseClientProtected {
                        throw PatchManagerError.protectedBaseFile(existing.diskFilename)
                    }
                    if existing.filename != entry.filename || existing.record == nil {
                        throw PatchManagerError.caseInsensitiveCollision(requested: entry.filename, existing: existing.diskFilename)
                    }
                    let backup = try createBackup(for: existing, at: existingURL, in: clientRoot)
                    replacedBackups.append((existingURL, backup))
                    if existing.diskFilename != entry.filename {
                        try SafeFS.moveToTrash(at: existingURL)
                    }
                }

                let destURL = try SafeFS.containedURL(for: "Data/\(entry.filename)", in: clientRoot)
                try SafeFS.atomicReplace(from: item.stagedURL, to: destURL)
                promotedDestinations.append(destURL)

                installedRecords.append(PatchRecord(
                    displayName: entry.displayName,
                    filename: entry.filename,
                    description: entry.description,
                    version: entry.version,
                    source: "repo:\(entry.url.absoluteString)",
                    sha256: entry.sha256,
                    size: entry.size,
                    enabled: true,
                    installedAt: Date(),
                    requires: entry.requires,
                    conflicts: entry.conflicts
                ))
            }

            try Task.checkCancellation()
            var updatedRecords = originalRecords
            for rec in installedRecords {
                updatedRecords.removeAll { $0.filename.lowercased() == rec.filename.lowercased() }
                updatedRecords.append(rec)
            }
            try saveRecords(updatedRecords, in: clientRoot)
            return installedRecords
        } catch {
            // Rollback promoted files and restore prior backups + records.
            for dest in promotedDestinations.reversed() {
                try? FileManager.default.removeItem(at: dest)
            }
            for (_, backup) in replacedBackups.reversed() {
                _ = try? performRollback(backupID: backup.id, in: clientRoot, recoveringFailedInstall: true)
            }
            try? saveRecords(originalRecords, in: clientRoot)
            throw error
        }
    }

    // MARK: - Private Helpers

    private static func existingDiskFiles(for logicalFilename: String, in clientRoot: URL) -> [ManagedPatch] {
        let lower = logicalFilename.lowercased()
        return listPatches(in: clientRoot).filter { $0.filename.lowercased() == lower }
    }

    private static func checkSlotCollisions(for validFilename: String, in clientRoot: URL) throws {
        let matches = existingDiskFiles(for: validFilename, in: clientRoot)
        if matches.count > 1 {
            throw PatchManagerError.duplicateSlot(validFilename)
        }
        if let existing = matches.first {
            if existing.isSymlink {
                throw PatchManagerError.symlinkNotAllowed("Data/\(existing.diskFilename)")
            }
            if existing.isBaseClientProtected {
                throw PatchManagerError.protectedBaseFile(existing.diskFilename)
            }
            if existing.filename != validFilename {
                throw PatchManagerError.caseInsensitiveCollision(requested: validFilename, existing: existing.diskFilename)
            }
            if existing.record == nil {
                throw PatchManagerError.caseInsensitiveCollision(requested: validFilename, existing: existing.diskFilename)
            }
        }
    }

    private static func createBackup(for patch: ManagedPatch, at fileURL: URL, in clientRoot: URL) throws -> PatchBackup {
        let backupID = "\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(8))"
        let backupDir = backupsDirectory(in: clientRoot).appending(path: backupID, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)

        let sha = try SafeFS.sha256(ofFileAt: fileURL)
        let backupFileURL = backupDir.appending(path: patch.filename)
        try FileManager.default.copyItem(at: fileURL, to: backupFileURL)

        let backup = PatchBackup(
            id: backupID,
            filename: patch.filename,
            originalWasEnabled: patch.isEnabled,
            sha256: sha,
            size: patch.size,
            createdAt: Date(),
            record: patch.record
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(backup).write(to: backupDir.appending(path: "backup.json"), options: .atomic)
        return backup
    }

    private static func normalizePatchReference(_ reference: String) -> String {
        let lower = reference.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.hasPrefix("patch-") && lower.hasSuffix(".mpq") {
            return lower
        }
        return "patch-\(lower).mpq"
    }
}

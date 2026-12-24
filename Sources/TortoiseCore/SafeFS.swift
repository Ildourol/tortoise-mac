import CryptoKit
import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// File metadata read via `lstat(2)` so symlinks are never silently followed (`SEC-03`).
public struct SafeFileInfo: Sendable, Equatable {
    public enum Kind: String, Sendable {
        case regular
        case directory
        case symlink
        case other
    }

    public let kind: Kind
    public let size: Int64
    public let modifiedNanoseconds: Int64

    public var isRegularFile: Bool { kind == .regular }
    public var isDirectory: Bool { kind == .directory }
    public var isSymlink: Bool { kind == .symlink }

    public init?(lstatAt url: URL) {
        var st = stat()
        let ok = url.withUnsafeFileSystemRepresentation { path -> Bool in
            guard let path else { return false }
            return lstat(path, &st) == 0
        }
        guard ok else { return nil }
        let mode = st.st_mode & S_IFMT
        switch mode {
        case S_IFREG: self.kind = .regular
        case S_IFDIR: self.kind = .directory
        case S_IFLNK: self.kind = .symlink
        default: self.kind = .other
        }
        self.size = Int64(st.st_size)
        #if canImport(Darwin)
        self.modifiedNanoseconds = Int64(st.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(st.st_mtimespec.tv_nsec)
        #else
        self.modifiedNanoseconds = Int64(st.st_mtim.tv_sec) * 1_000_000_000 + Int64(st.st_mtim.tv_nsec)
        #endif
    }
}

public enum SafeFSError: Error, Equatable, LocalizedError {
    case invalidPath(String)
    case symlinkDetected(String)
    case escapesRoot(String)
    case invalidFileSystemPath
    case replaceFailed(Int32)
    case trashFailed(String)
    case insufficientSpace(required: Int64, available: Int64)

    public var errorDescription: String? {
        switch self {
        case .invalidPath(let path): "Unsafe or invalid relative path: \(path)"
        case .symlinkDetected(let path): "Symlink not allowed at path: \(path)"
        case .escapesRoot(let path): "Path escapes allowed root directory: \(path)"
        case .invalidFileSystemPath: "Could not convert URL to a filesystem path."
        case .replaceFailed(let code): "Atomic file replace failed (errno \(code))."
        case .trashFailed(let message): "Could not safely move item to Trash: \(message)"
        case .insufficientSpace(let req, let avail):
            "Insufficient disk space: need \(ByteCountFormatter.string(fromByteCount: req, countStyle: .file)), have \(ByteCountFormatter.string(fromByteCount: avail, countStyle: .file))."
        }
    }
}

/// Hardened filesystem utilities shared across import, verification, realmlist, and patch flows.
public enum SafeFS {
    /// Windows reserved device basenames (case-insensitive, with or without extension).
    private static let reservedWindowsNames: Set<String> = {
        var names: Set<String> = ["con", "prn", "aux", "nul"]
        for i in 1...9 {
            names.insert("com\(i)")
            names.insert("lpt\(i)")
        }
        return names
    }()

    /// Validates a single relative path component: blocks traversal, separators, NUL, colons,
    /// control characters, trailing dots/spaces, and Windows reserved device names.
    public static func isSafeComponent(_ component: String) -> Bool {
        guard !component.isEmpty, component != ".", component != ".." else { return false }
        if component.hasSuffix(".") || component.hasSuffix(" ") { return false }
        if component.unicodeScalars.contains(where: { scalar in
            scalar.value < 0x20 || scalar.value == 0x7F || scalar == "/" || scalar == "\\" || scalar == ":"
        }) {
            return false
        }
        let stem = component.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).first.map { String($0).lowercased() } ?? ""
        if reservedWindowsNames.contains(stem) { return false }
        return true
    }

    /// Splits and validates a relative POSIX-style path, optionally disallowing the launcher state dir.
    public static func validatedComponents(_ relativePath: String, allowStateDirectory: Bool = false) throws -> [String] {
        guard !relativePath.isEmpty, !relativePath.hasPrefix("/"), !relativePath.contains("\\") else {
            throw SafeFSError.invalidPath(relativePath)
        }
        let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.isEmpty, parts.allSatisfy(isSafeComponent) else {
            throw SafeFSError.invalidPath(relativePath)
        }
        if !allowStateDirectory, parts[0].lowercased() == LauncherIdentity.clientStateFolderName.lowercased() {
            throw SafeFSError.invalidPath(relativePath)
        }
        return parts
    }

    /// Resolves a validated relative path inside `root`, rejecting any existing symlink along the way.
    public static func containedURL(for relativePath: String, in root: URL, allowStateDirectory: Bool = false) throws -> URL {
        let parts = try validatedComponents(relativePath, allowStateDirectory: allowStateDirectory)
        var current = root.standardizedFileURL
        for part in parts {
            current = current.appending(path: part)
            if let info = SafeFileInfo(lstatAt: current), info.isSymlink {
                throw SafeFSError.symlinkDetected(relativePath)
            }
        }
        let rootReal = realpathURL(of: root)
        let currentParentReal = realpathURL(of: current.deletingLastPathComponent())
        if let rootReal, let currentParentReal {
            let rootPrefix = rootReal.path.hasSuffix("/") ? rootReal.path : rootReal.path + "/"
            if currentParentReal.path != rootReal.path && !currentParentReal.path.hasPrefix(rootPrefix) {
                throw SafeFSError.escapesRoot(relativePath)
            }
        }
        return current
    }

    /// Returns a collision-free staging filename using SHA-256 of the normalized relative path (`SEC-08`).
    public static func stagingKey(for relativePath: String) -> String {
        let normalized = relativePath.replacingOccurrences(of: "\\", with: "/").lowercased()
        let digest = SHA256.hash(data: Data(normalized.utf8))
        return digest.hexString
    }

    /// Atomic same-volume replacement via `rename(2)` with zero force-unwraps (`SEC-13`).
    public static func atomicReplace(from source: URL, to destination: URL) throws {
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let result: Int32 = source.withUnsafeFileSystemRepresentation { src in
            guard let src else { return -1 }
            return destination.withUnsafeFileSystemRepresentation { dst in
                guard let dst else { return -1 }
                return rename(src, dst) == 0 ? 0 : errno
            }
        }
        if result == -1 { throw SafeFSError.invalidFileSystemPath }
        if result != 0 { throw SafeFSError.replaceFailed(result) }
    }

    /// Streams SHA-256 in 4 MiB chunks without loading large MPQ files into memory.
    public static func sha256(ofFileAt url: URL, chunkSize: Int = 4 << 20, checkCancellation: Bool = true) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            if checkCancellation { try Task.checkCancellation() }
            guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().hexString
    }

    /// Returns available disk space at `url` (walking up to the closest existing ancestor).
    public static func usableSpace(at url: URL) -> Int64? {
        var probe = url.standardizedFileURL
        while !FileManager.default.fileExists(atPath: probe.path(percentEncoded: false)) {
            let parent = probe.deletingLastPathComponent()
            if parent == probe { return nil }
            probe = parent
        }
        let values = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 {
            return important
        }
        return values?.volumeAvailableCapacity.map(Int64.init)
    }

    /// Default headroom: max(1 GiB, 10% of payload bytes).
    public static func recommendedHeadroom(for payloadBytes: Int64) -> Int64 {
        let tenPercent = payloadBytes / 10
        return max(1_073_741_824, tenPercent)
    }

    public static func ensureSpace(forBytes payloadBytes: Int64, at destination: URL, headroom: Int64? = nil) throws {
        guard let available = usableSpace(at: destination) else { return }
        let required = payloadBytes + (headroom ?? recommendedHeadroom(for: payloadBytes))
        if available < required {
            throw SafeFSError.insufficientSpace(required: required, available: available)
        }
    }

    /// Safely moves an item to the system Trash on macOS; never silently deletes permanently (`SEC-09`).
    public static func moveToTrash(at url: URL) throws {
        #if os(macOS)
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        } catch {
            throw SafeFSError.trashFailed(error.localizedDescription)
        }
        #else
        throw SafeFSError.trashFailed("System Trash is only available on macOS.")
        #endif
    }

    private static func realpathURL(of url: URL) -> URL? {
        url.withUnsafeFileSystemRepresentation { path -> URL? in
            guard let path, let resolved = realpath(path, nil) else { return nil }
            defer { free(resolved) }
            return URL(fileURLWithPath: String(cString: resolved))
        }
    }
}

public extension Digest {
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}

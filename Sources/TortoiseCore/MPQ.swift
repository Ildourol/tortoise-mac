import Foundation
#if canImport(Compression)
import Compression
#endif

public enum MPQError: Error, Equatable, LocalizedError, Sendable {
    case notAnArchive
    case notFound(String)
    case unsupported(String)
    case unsupportedCompression
    case damaged(String)

    public var errorDescription: String? {
        switch self {
        case .notAnArchive: "That file isn't an MPQ archive."
        case .notFound(let name): "\(name) isn't in the archive."
        case .unsupported(let what): "The archive stores this file in a way the launcher can't read (\(what))."
        case .unsupportedCompression: "Zlib decompression is unavailable on this platform."
        case .damaged(let name): "\(name) in the archive is damaged."
        }
    }
}

/// Hardened read-only Blizzard MPQ v1 archive reader (`P4-06`).
/// Supports stored and zlib-compressed files; encrypted and imploded files are rejected.
public struct MPQArchive {
    public static let defaultMaxExtractBytes: Int = 64 << 20

    private let handle: FileHandle
    private let archiveOffset: UInt64
    private let archiveSize: UInt64
    private let sectorSize: Int
    private let maxExtractBytes: Int
    private let hashTable: [UInt32]
    private let blockTable: [UInt32]

    private enum Flag {
        static let imploded: UInt32 = 0x0000_0100
        static let compressed: UInt32 = 0x0000_0200
        static let encrypted: UInt32 = 0x0001_0000
        static let singleUnit: UInt32 = 0x0100_0000
        static let exists: UInt32 = 0x8000_0000
    }

    private static let magicV1: UInt32 = 0x1A51_504D // "MPQ\u{1A}"
    private static let magicUserData: UInt32 = 0x1B51_504D // "MPQ\u{1B}"

    public init(url: URL, maxExtractBytes: Int = defaultMaxExtractBytes) throws {
        guard maxExtractBytes > 0 else {
            throw MPQError.unsupported("invalid maxExtractBytes")
        }
        guard let info = SafeFileInfo(lstatAt: url) else {
            throw MPQError.notAnArchive
        }
        if info.isSymlink {
            throw SafeFSError.symlinkDetected(url.path(percentEncoded: false))
        }
        guard info.isRegularFile else {
            throw MPQError.notAnArchive
        }

        let opened = try FileHandle(forReadingFrom: url)
        self.handle = opened
        self.maxExtractBytes = maxExtractBytes

        let size = try opened.seekToEnd()
        self.archiveSize = size

        var offset: UInt64 = 0
        var header = Data()
        while offset + 32 <= size {
            try opened.seek(toOffset: offset)
            header = try opened.read(upToCount: 32) ?? Data()
            if header.count == 32, header.mpqUInt32(at: 0) == Self.magicV1 {
                break
            }
            offset += 512
            guard offset < 1 << 20 else { throw MPQError.notAnArchive }
        }
        guard header.count == 32, header.mpqUInt32(at: 0) == Self.magicV1 else {
            throw MPQError.notAnArchive
        }

        let headerSize = header.mpqUInt32(at: 4)
        let formatVersion = header.mpqUInt16(at: 12)
        let sectorShift = header.mpqUInt16(at: 14)
        guard headerSize >= 32,
              offset + UInt64(headerSize) <= size,
              formatVersion == 0,
              sectorShift <= 15 else {
            throw MPQError.notAnArchive
        }

        self.archiveOffset = offset
        self.sectorSize = 512 << Int(sectorShift)

        let hashOffset = UInt64(header.mpqUInt32(at: 16))
        let blockOffset = UInt64(header.mpqUInt32(at: 20))
        let hashCount = Int(header.mpqUInt32(at: 24))
        let blockCount = Int(header.mpqUInt32(at: 28))

        guard hashCount > 0,
              hashCount & (hashCount - 1) == 0,
              hashCount <= 1 << 20,
              blockCount >= 0,
              blockCount <= 1 << 20 else {
            throw MPQError.notAnArchive
        }

        let hashStart = offset + hashOffset
        let blockStart = offset + blockOffset
        let hashByteLength = UInt64(hashCount) * 16
        let blockByteLength = UInt64(blockCount) * 16

        guard hashStart <= size, hashByteLength <= size - hashStart else {
            throw MPQError.notAnArchive
        }
        guard blockStart <= size, blockByteLength <= size - blockStart else {
            throw MPQError.notAnArchive
        }

        self.hashTable = Self.decrypt(
            try Self.words(opened, at: hashStart, count: hashCount * 4),
            key: Self.hash("(hash table)", type: 3)
        )
        self.blockTable = Self.decrypt(
            try Self.words(opened, at: blockStart, count: blockCount * 4),
            key: Self.hash("(block table)", type: 3)
        )
    }

    /// Checks whether `url` is a regular non-symlink file starting with `MPQ\x1A` or `MPQ\x1B`.
    public static func hasValidMPQMagic(at url: URL) -> Bool {
        guard let info = SafeFileInfo(lstatAt: url), info.isRegularFile, info.size >= 4 else {
            return false
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return false
        }
        defer { try? handle.close() }
        guard let magic = try? handle.read(upToCount: 4), magic.count == 4 else {
            return false
        }
        let value = magic.mpqUInt32(at: 0)
        return value == magicV1 || value == magicUserData
    }

    /// Whether the archive contains `name` (case-insensitive, `/` or `\` separator).
    public func contains(_ name: String) -> Bool {
        block(for: name) != nil
    }

    public func read(_ name: String) throws -> Data {
        guard let block = block(for: name) else { throw MPQError.notFound(name) }
        guard block.flags & Flag.exists != 0 else { throw MPQError.notFound(name) }
        guard block.flags & Flag.encrypted == 0 else { throw MPQError.unsupported("encrypted") }
        guard block.flags & Flag.imploded == 0 else { throw MPQError.unsupported("imploded") }

        guard UInt64(block.fileSize) <= UInt64(maxExtractBytes),
              UInt64(block.compressedSize) <= UInt64(maxExtractBytes) else {
            throw MPQError.unsupported("file exceeds maximum extract size (\(maxExtractBytes) bytes)")
        }

        let position = archiveOffset + UInt64(block.position)
        guard position <= archiveSize else { throw MPQError.damaged(name) }

        let size = Int(block.fileSize)
        guard block.flags & Flag.compressed != 0 else {
            guard UInt64(size) <= archiveSize - position else { throw MPQError.damaged(name) }
            if size == 0 { return Data() }
            try handle.seek(toOffset: position)
            guard let data = try handle.read(upToCount: size), data.count == size else {
                throw MPQError.damaged(name)
            }
            return data
        }

        guard UInt64(block.compressedSize) <= archiveSize - position else {
            throw MPQError.damaged(name)
        }

        if block.flags & Flag.singleUnit != 0 {
            if size == 0 { return Data() }
            try handle.seek(toOffset: position)
            guard let stored = try handle.read(upToCount: Int(block.compressedSize)),
                  stored.count == Int(block.compressedSize) else {
                throw MPQError.damaged(name)
            }
            return try Self.sector(stored, expected: size, name: name)
        }

        if size == 0 { return Data() }

        let sectors = (size + sectorSize - 1) / sectorSize
        let offsetTableBytes = UInt64(sectors + 1) * 4
        guard offsetTableBytes <= UInt64(block.compressedSize),
              offsetTableBytes <= archiveSize - position else {
            throw MPQError.damaged(name)
        }

        let offsets: [UInt32]
        do {
            offsets = try Self.words(handle, at: position, count: sectors + 1)
        } catch {
            throw MPQError.damaged(name)
        }

        var data = Data(capacity: size)
        for index in 0..<sectors {
            let start = offsets[index]
            let end = offsets[index + 1]
            guard start < end, end <= block.compressedSize else {
                throw MPQError.damaged(name)
            }
            let chunkLen = Int(end - start)
            let chunkPos = position + UInt64(start)
            guard chunkPos <= archiveSize, UInt64(chunkLen) <= archiveSize - chunkPos else {
                throw MPQError.damaged(name)
            }
            try handle.seek(toOffset: chunkPos)
            guard let stored = try handle.read(upToCount: chunkLen), stored.count == chunkLen else {
                throw MPQError.damaged(name)
            }
            let expected = min(sectorSize, size - index * sectorSize)
            data.append(try Self.sector(stored, expected: expected, name: name))
        }
        return data
    }

    private struct Block {
        let position: UInt32
        let compressedSize: UInt32
        let fileSize: UInt32
        let flags: UInt32
    }

    private func block(for name: String) -> Block? {
        let path = name.replacingOccurrences(of: "/", with: "\\")
        let count = hashTable.count / 4
        let a = Self.hash(path, type: 1)
        let b = Self.hash(path, type: 2)
        var index = Int(Self.hash(path, type: 0)) & (count - 1)
        for _ in 0..<count {
            let entry = index * 4
            let blockIndex = hashTable[entry + 3]
            if blockIndex == 0xFFFF_FFFF { return nil }
            if hashTable[entry] == a, hashTable[entry + 1] == b, Int(blockIndex) < blockTable.count / 4 {
                let at = Int(blockIndex) * 4
                return Block(
                    position: blockTable[at],
                    compressedSize: blockTable[at + 1],
                    fileSize: blockTable[at + 2],
                    flags: blockTable[at + 3]
                )
            }
            index = (index + 1) & (count - 1)
        }
        return nil
    }

    private static func sector(_ stored: Data, expected: Int, name: String) throws -> Data {
        if expected == 0 { return Data() }
        if stored.count >= expected { return Data(stored.prefix(expected)) }
        guard let method = stored.first else { throw MPQError.damaged(name) }
        guard method == 0x02 else {
            throw MPQError.unsupported(String(format: "compression %#04x", method))
        }
        guard stored.count > 3 else { throw MPQError.damaged(name) }

        #if canImport(Compression)
        let deflated = stored.dropFirst(3)
        var output = Data(count: expected)
        let written = output.withUnsafeMutableBytes { out -> Int in
            guard let outBase = out.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return deflated.withUnsafeBytes { input -> Int in
                guard let inBase = input.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(outBase, expected, inBase, input.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expected else { throw MPQError.damaged(name) }
        return output
        #else
        throw MPQError.unsupportedCompression
        #endif
    }

    private static func words(_ handle: FileHandle, at offset: UInt64, count: Int) throws -> [UInt32] {
        try handle.seek(toOffset: offset)
        let byteCount = count * 4
        if byteCount == 0 { return [] }
        guard let data = try handle.read(upToCount: byteCount), data.count == byteCount else {
            throw MPQError.notAnArchive
        }
        return (0..<count).map { data.mpqUInt32(at: $0 * 4) }
    }

    // MARK: - MPQ Hashing & Table Encryption

    static let cryptTable: [UInt32] = {
        var table = [UInt32](repeating: 0, count: 0x500)
        var seed: UInt32 = 0x0010_0001
        for first in 0..<0x100 {
            var index = first
            for _ in 0..<5 {
                seed = (seed &* 125 &+ 3) % 0x2A_AAAB
                let high = (seed & 0xFFFF) << 16
                seed = (seed &* 125 &+ 3) % 0x2A_AAAB
                table[index] = high | (seed & 0xFFFF)
                index += 0x100
            }
        }
        return table
    }()

    static func hash(_ string: String, type: UInt32) -> UInt32 {
        var seed1: UInt32 = 0x7FED_7FED
        var seed2: UInt32 = 0xEEEE_EEEE
        for byte in string.uppercased().utf8 {
            let c = UInt32(byte)
            seed1 = cryptTable[Int((type << 8) + c)] ^ (seed1 &+ seed2)
            seed2 = c &+ seed1 &+ seed2 &+ (seed2 << 5) &+ 3
        }
        return seed1
    }

    static func decrypt(_ words: [UInt32], key: UInt32) -> [UInt32] {
        var key = key
        var seed: UInt32 = 0xEEEE_EEEE
        return words.map { word in
            seed = seed &+ cryptTable[0x400 + Int(key & 0xFF)]
            let plain = word ^ (key &+ seed)
            key = ((~key << 0x15) &+ 0x1111_1111) | (key >> 0x0B)
            seed = plain &+ seed &+ (seed << 5) &+ 3
            return plain
        }
    }

    static func encrypt(_ words: [UInt32], key: UInt32) -> [UInt32] {
        var key = key
        var seed: UInt32 = 0xEEEE_EEEE
        return words.map { plain in
            seed = seed &+ cryptTable[0x400 + Int(key & 0xFF)]
            let word = plain ^ (key &+ seed)
            key = ((~key << 0x15) &+ 0x1111_1111) | (key >> 0x0B)
            seed = plain &+ seed &+ (seed << 5) &+ 3
            return word
        }
    }
}

private extension Data {
    func mpqUInt32(at offset: Int) -> UInt32 {
        withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
    }

    func mpqUInt16(at offset: Int) -> UInt16 {
        withUnsafeBytes { UInt16(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt16.self)) }
    }
}

/// Strictly local Friz Quadrata font extractor from the user's own `<clientRoot>/Data/fonts.MPQ`.
/// Caches the verified TTF atomically in `paths.fontsDirectory`; never performs network downloads.
public enum GameFonts {
    public static let frizQuadrata = "FRIZQT__.TTF"
    static let pathInArchive = "Fonts\\FRIZQT__.TTF"

    /// Returns the cached `FRIZQT__.TTF` if present as a regular non-symlink file (> 12 bytes).
    public static func cachedFrizQuadrata(paths: LauncherPaths) -> URL? {
        let url = paths.fontsDirectory.appending(path: frizQuadrata, directoryHint: .notDirectory)
        guard let info = SafeFileInfo(lstatAt: url), info.isRegularFile, info.size > 12 else {
            return nil
        }
        return url
    }

    /// Extracts `Fonts\FRIZQT__.TTF` from `<clientRoot>/Data/fonts.MPQ` (case-insensitive inside `Data/`)
    /// and caches it atomically in `paths.fontsDirectory`. Returns `nil` cleanly if `fonts.MPQ` is absent.
    public static func extractFrizQuadrata(fromClientRoot clientRoot: URL, paths: LauncherPaths) throws -> URL? {
        if let cached = cachedFrizQuadrata(paths: paths) {
            return cached
        }

        let rootEntries = (try? FileManager.default.contentsOfDirectory(atPath: clientRoot.path(percentEncoded: false))) ?? []
        guard let dataDirName = rootEntries.first(where: { $0.lowercased() == "data" }) else {
            return nil
        }
        let dataDir = try SafeFS.containedURL(for: dataDirName, in: clientRoot)
        guard let dataInfo = SafeFileInfo(lstatAt: dataDir), dataInfo.isDirectory else {
            return nil
        }

        let dataEntries = (try? FileManager.default.contentsOfDirectory(atPath: dataDir.path(percentEncoded: false))) ?? []
        guard let fontsArchiveName = dataEntries.first(where: { $0.lowercased() == "fonts.mpq" }) else {
            return nil
        }

        let archiveURL = try SafeFS.containedURL(for: "\(dataDirName)/\(fontsArchiveName)", in: clientRoot)
        let font = try MPQArchive(url: archiveURL).read(pathInArchive)

        // TrueType starts with version 1.0 (00 01 00 00) or "true", and needs at least a 12-byte offset table.
        guard font.count > 12 else {
            throw MPQError.damaged(pathInArchive)
        }
        let magic = font.mpqUInt32(at: 0)
        guard magic == 0x0000_0100 || font.prefix(4) == Data("true".utf8) else {
            throw MPQError.damaged(pathInArchive)
        }

        try FileManager.default.createDirectory(at: paths.fontsDirectory, withIntermediateDirectories: true)
        let destination = paths.fontsDirectory.appending(path: frizQuadrata, directoryHint: .notDirectory)
        try font.write(to: destination, options: .atomic)
        return destination
    }
}

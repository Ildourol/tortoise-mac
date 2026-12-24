import Foundation

/// Pre-flight ZIP central-directory validator and safe installer (`P2-09`).
/// Blocks Zip Slip, symlinks, special files, and zip bombs before extracting a single byte.
public enum ZipInstaller {
    public struct Limits: Sendable, Equatable {
        public let maxEntries: Int
        public let maxTotalUncompressedBytes: Int64
        public let maxCompressionRatio: Double
        public let ratioCheckThresholdBytes: Int64

        public init(
            maxEntries: Int = 100_000,
            maxTotalUncompressedBytes: Int64 = 64 * 1_073_741_824,
            maxCompressionRatio: Double = 100.0,
            ratioCheckThresholdBytes: Int64 = 1_048_576
        ) {
            self.maxEntries = maxEntries
            self.maxTotalUncompressedBytes = maxTotalUncompressedBytes
            self.maxCompressionRatio = maxCompressionRatio
            self.ratioCheckThresholdBytes = ratioCheckThresholdBytes
        }

        public static let standard = Limits()
    }

    public struct Entry: Sendable, Equatable {
        public let rawName: String
        public let normalizedPath: String
        public let isDirectory: Bool
        public let isSymlink: Bool
        public let compressedSize: UInt64
        public let uncompressedSize: UInt64
    }

    public struct PreflightReport: Sendable, Equatable {
        public let entries: [Entry]
        public let totalUncompressedBytes: Int64
        public let strippedWrapperFolder: String?
    }

    public enum ZipError: Error, Equatable, LocalizedError {
        case notAZipArchive
        case truncatedCentralDirectory
        case tooManyEntries(Int)
        case unsafeEntryPath(String)
        case symlinkEntryNotAllowed(String)
        case specialFileNotAllowed(String)
        case exceedsTotalSizeLimit(Int64)
        case suspiciousCompressionRatio(String, Double)
        case extractionFailed(String)

        public var errorDescription: String? {
            switch self {
            case .notAZipArchive: "File is not a valid ZIP archive."
            case .truncatedCentralDirectory: "ZIP central directory is truncated or unreadable."
            case .tooManyEntries(let n): "ZIP contains too many entries (\(n))."
            case .unsafeEntryPath(let name): "Unsafe path in ZIP archive: \(name)"
            case .symlinkEntryNotAllowed(let name): "ZIP contains a symlink entry (blocked for safety): \(name)"
            case .specialFileNotAllowed(let name): "ZIP contains a special non-regular file (blocked): \(name)"
            case .exceedsTotalSizeLimit(let bytes): "ZIP uncompressed size exceeds safety limit (\(bytes) bytes)."
            case .suspiciousCompressionRatio(let name, let ratio):
                "ZIP entry \(name) has suspicious compression ratio (\(ratio)x)."
            case .extractionFailed(let msg): "ZIP extraction failed: \(msg)"
            }
        }
    }

    /// Parses and validates a ZIP archive's central directory without extracting files or loading the
    /// entire archive into memory (safe for multi-gigabyte client ZIPs).
    public static func preflight(archiveURL: URL, limits: Limits = .standard) throws -> PreflightReport {
        guard let info = SafeFileInfo(lstatAt: archiveURL), info.isRegularFile, info.size >= 22 else {
            throw ZipError.notAZipArchive
        }
        let fileSize = info.size
        let handle = try FileHandle(forReadingFrom: archiveURL)
        defer { try? handle.close() }

        let tailSize = min(fileSize, 65_557)
        let tailStart = fileSize - tailSize
        try handle.seek(toOffset: UInt64(tailStart))
        guard let tailData = try handle.read(upToCount: Int(tailSize)), tailData.count >= 22 else {
            throw ZipError.notAZipArchive
        }
        let tail = [UInt8](tailData)
        var eocdInTail: Int?
        for i in stride(from: tail.count - 22, through: 0, by: -1) {
            if u32(tail, at: i) == 0x0605_4B50 {
                eocdInTail = i
                break
            }
        }
        guard let eocdIdx = eocdInTail,
              let totalEntries16 = u16(tail, at: eocdIdx + 10),
              let cdSize32 = u32(tail, at: eocdIdx + 12),
              let cdOffset32 = u32(tail, at: eocdIdx + 16)
        else { throw ZipError.notAZipArchive }

        var entryCount = Int(totalEntries16)
        var cdOffset = UInt64(cdOffset32)
        var cdSize = UInt64(cdSize32)

        if entryCount == 0xFFFF || cdOffset32 == 0xFFFF_FFFF || cdSize32 == 0xFFFF_FFFF {
            let locInTail = eocdIdx - 20
            guard locInTail >= 0, u32(tail, at: locInTail) == 0x0706_4B50,
                  let z64Off = u64(tail, at: locInTail + 8),
                  fileSize >= 56, z64Off <= UInt64(fileSize - 56)
            else { throw ZipError.truncatedCentralDirectory }
            try handle.seek(toOffset: z64Off)
            guard let z64Data = try handle.read(upToCount: 56), z64Data.count == 56 else {
                throw ZipError.truncatedCentralDirectory
            }
            let z64 = [UInt8](z64Data)
            guard u32(z64, at: 0) == 0x0606_4B50,
                  let zEntries = u64(z64, at: 32),
                  let zCDSize = u64(z64, at: 40),
                  let zCDOffset = u64(z64, at: 48),
                  zEntries <= UInt64(Int.max)
            else { throw ZipError.truncatedCentralDirectory }
            entryCount = Int(zEntries)
            cdSize = zCDSize
            cdOffset = zCDOffset
        }

        // Guard against absurdly large central directory claims before allocating.
        let maxCDBytes: UInt64 = 256 << 20
        guard entryCount <= limits.maxEntries else {
            throw ZipError.tooManyEntries(entryCount)
        }
        guard cdSize <= maxCDBytes, cdSize <= UInt64(fileSize), cdOffset <= UInt64(fileSize) - cdSize else {
            throw ZipError.truncatedCentralDirectory
        }
        try handle.seek(toOffset: cdOffset)
        guard let cdData = try handle.read(upToCount: Int(cdSize)), UInt64(cdData.count) == cdSize else {
            throw ZipError.truncatedCentralDirectory
        }
        let cdBytes = [UInt8](cdData)
        return try parseCentralDirectory(cdBytes, entryCount: entryCount, limits: limits)
    }

    public static func preflight(data bytes: [UInt8], limits: Limits = .standard) throws -> PreflightReport {
        // Locate End of Central Directory (PK\x05\x06) within the last 65,557 bytes.
        let minSearch = max(0, bytes.count - 65_557)
        guard bytes.count >= 22 else { throw ZipError.notAZipArchive }
        var eocdOffset: Int?
        for i in stride(from: bytes.count - 22, through: minSearch, by: -1) {
            if u32(bytes, at: i) == 0x0605_4B50 {
                eocdOffset = i
                break
            }
        }
        guard let eocd = eocdOffset,
              let totalEntries16 = u16(bytes, at: eocd + 10),
              let cdSize32 = u32(bytes, at: eocd + 12),
              let cdOffset32 = u32(bytes, at: eocd + 16)
        else { throw ZipError.notAZipArchive }

        var entryCount = Int(totalEntries16)
        var cdOffset = Int(cdOffset32)
        var cdSize = Int(cdSize32)

        // Support ZIP64 locator when 32-bit fields hold sentinel values.
        if entryCount == 0xFFFF || cdOffset32 == 0xFFFF_FFFF || cdSize32 == 0xFFFF_FFFF {
            let loc = eocd - 20
            guard loc >= 0, u32(bytes, at: loc) == 0x0706_4B50,
                  let z64Off = u64(bytes, at: loc + 8), bytes.count >= 56, z64Off <= UInt64(bytes.count - 56),
                  u32(bytes, at: Int(z64Off)) == 0x0606_4B50,
                  let zEntries = u64(bytes, at: Int(z64Off) + 32),
                  let zCDSize = u64(bytes, at: Int(z64Off) + 40),
                  let zCDOffset = u64(bytes, at: Int(z64Off) + 48),
                  zEntries <= UInt64(Int.max), zCDSize <= UInt64(Int.max), zCDOffset <= UInt64(Int.max)
            else { throw ZipError.truncatedCentralDirectory }
            entryCount = Int(zEntries)
            cdSize = Int(zCDSize)
            cdOffset = Int(zCDOffset)
        }

        guard entryCount <= limits.maxEntries else {
            throw ZipError.tooManyEntries(entryCount)
        }
        guard cdOffset >= 0, cdSize >= 0, cdOffset <= bytes.count - cdSize else {
            throw ZipError.truncatedCentralDirectory
        }
        return try parseCentralDirectory(Array(bytes[cdOffset..<(cdOffset + cdSize)]), entryCount: entryCount, limits: limits)
    }

    private static func parseCentralDirectory(_ bytes: [UInt8], entryCount: Int, limits: Limits) throws -> PreflightReport {
        var cursor = 0
        var entries: [Entry] = []
        entries.reserveCapacity(entryCount)
        var totalUncompressed: Int64 = 0

        for _ in 0..<entryCount {
            guard cursor + 46 <= bytes.count, u32(bytes, at: cursor) == 0x0201_4B50 else {
                throw ZipError.truncatedCentralDirectory
            }
            let versionMadeBy = u16(bytes, at: cursor + 4) ?? 0
            let creatorOS = versionMadeBy >> 8
            var compSize = UInt64(u32(bytes, at: cursor + 20) ?? 0)
            var uncompSize = UInt64(u32(bytes, at: cursor + 24) ?? 0)
            let nameLen = Int(u16(bytes, at: cursor + 28) ?? 0)
            let extraLen = Int(u16(bytes, at: cursor + 30) ?? 0)
            let commentLen = Int(u16(bytes, at: cursor + 32) ?? 0)
            let externalAttrs = u32(bytes, at: cursor + 38) ?? 0

            let nameStart = cursor + 46
            let extraStart = nameStart + nameLen
            let nextCursor = extraStart + extraLen + commentLen
            guard nextCursor <= bytes.count else {
                throw ZipError.truncatedCentralDirectory
            }

            let rawName = String(decoding: bytes[nameStart..<extraStart], as: UTF8.self)
            // Parse ZIP64 extra field (0x0001) when sizes are sentinel 0xFFFFFFFF.
            if uncompSize == 0xFFFF_FFFF || compSize == 0xFFFF_FFFF {
                var e = extraStart
                while e + 4 <= extraStart + extraLen {
                    let hdrID = u16(bytes, at: e) ?? 0
                    let dataLen = Int(u16(bytes, at: e + 2) ?? 0)
                    let payload = e + 4
                    guard payload + dataLen <= extraStart + extraLen else { break }
                    if hdrID == 0x0001 {
                        var z = payload
                        if uncompSize == 0xFFFF_FFFF, z + 8 <= payload + dataLen {
                            uncompSize = u64(bytes, at: z) ?? uncompSize
                            z += 8
                        }
                        if compSize == 0xFFFF_FFFF, z + 8 <= payload + dataLen {
                            compSize = u64(bytes, at: z) ?? compSize
                        }
                        break
                    }
                    e = payload + dataLen
                }
            }

            // Reject Unix symlinks & special files (mode in high 16 bits when creatorOS == Unix/macOS).
            let isDir = rawName.hasSuffix("/")
            let unixMode = (externalAttrs >> 16) & 0xF000
            let isSymlink = (creatorOS == 3 || creatorOS == 19) && unixMode == 0xA000
            if isSymlink {
                throw ZipError.symlinkEntryNotAllowed(rawName)
            }
            if (creatorOS == 3 || creatorOS == 19) && unixMode != 0 && unixMode != 0x8000 && unixMode != 0x4000 {
                throw ZipError.specialFileNotAllowed(rawName)
            }

            // Validate path safety (block Zip Slip, backslashes, absolute paths, reserved names).
            if rawName.hasPrefix("/") || rawName.contains("\\") || rawName.isEmpty {
                throw ZipError.unsafeEntryPath(rawName)
            }
            let trimmed = isDir ? String(rawName.dropLast()) : rawName
            if !trimmed.isEmpty {
                do {
                    _ = try SafeFS.validatedComponents(trimmed, allowStateDirectory: false)
                } catch {
                    throw ZipError.unsafeEntryPath(rawName)
                }
            }

            // Check zip-bomb ratio and total size cap.
            if uncompSize > UInt64(Int64.max) {
                throw ZipError.exceedsTotalSizeLimit(Int64.max)
            }
            let (nextTotal, overflow) = totalUncompressed.addingReportingOverflow(Int64(uncompSize))
            if overflow || nextTotal > limits.maxTotalUncompressedBytes {
                throw ZipError.exceedsTotalSizeLimit(nextTotal)
            }
            totalUncompressed = nextTotal

            if Int64(uncompSize) >= limits.ratioCheckThresholdBytes {
                let ratio = compSize == 0 ? Double.infinity : Double(uncompSize) / Double(compSize)
                if ratio > limits.maxCompressionRatio {
                    throw ZipError.suspiciousCompressionRatio(rawName, ratio)
                }
            }

            entries.append(Entry(
                rawName: rawName,
                normalizedPath: trimmed,
                isDirectory: isDir,
                isSymlink: isSymlink,
                compressedSize: compSize,
                uncompressedSize: uncompSize
            ))
            cursor = nextCursor
        }

        // Detect optional single top-level wrapper folder.
        let topLevels = Set(entries.compactMap { entry -> String? in
            guard !entry.normalizedPath.isEmpty else { return nil }
            return entry.normalizedPath.split(separator: "/", maxSplits: 1).first.map(String.init)
        })
        let wrapper = topLevels.count == 1 ? topLevels.first : nil

        return PreflightReport(
            entries: entries,
            totalUncompressedBytes: totalUncompressed,
            strippedWrapperFolder: wrapper
        )
    }

    /// Safely extracts a user-supplied ZIP archive into `destinationFolder` on macOS,
    /// verifies no symlinks were extracted, unwraps a single top-level folder if it holds `WoW.exe`,
    /// inspects the client, and writes the import-time SHA-256 manifest.
    public static func install(
        archiveURL: URL,
        to destinationFolder: URL,
        limits: Limits = .standard,
        progress: (@Sendable (Int, Int, String) -> Void)? = nil
    ) throws -> ClientImporter.ImportResult {
        let report = try preflight(archiveURL: archiveURL, limits: limits)
        let dstRoot = destinationFolder.standardizedFileURL
        let fm = FileManager.default
        try fm.createDirectory(at: dstRoot, withIntermediateDirectories: true)
        try SafeFS.ensureSpace(forBytes: report.totalUncompressedBytes, at: dstRoot)

        #if os(macOS)
        let staging = dstRoot
            .appending(path: LauncherIdentity.clientStateFolderName, directoryHint: .isDirectory)
            .appending(path: "incoming", directoryHint: .isDirectory)
            .appending(path: "zip-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        proc.arguments = ["-x", "-k", "--noqtn", archiveURL.path(percentEncoded: false), staging.path(percentEncoded: false)]
        let stderrPipe = Pipe()
        proc.standardError = stderrPipe
        try proc.run()
        // Drain while ditto runs so a full diagnostic pipe cannot stall extraction.
        let diagnostics = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            let errText = String(decoding: diagnostics, as: UTF8.self)
            throw ZipError.extractionFailed(errText.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        // Verify extracted staging tree contains no symlinks or special files and stays within size limits.
        var stack: [URL] = [staging]
        var extractedBytes: Int64 = 0
        while let dir = stack.popLast() {
            let children = try fm.contentsOfDirectory(atPath: dir.path(percentEncoded: false))
            for name in children {
                let childURL = dir.appending(path: name)
                guard let info = SafeFileInfo(lstatAt: childURL) else {
                    throw ZipError.specialFileNotAllowed(name)
                }
                if info.isSymlink {
                    throw ZipError.symlinkEntryNotAllowed(name)
                }
                if info.isDirectory {
                    stack.append(childURL)
                } else if info.isRegularFile {
                    let (nextBytes, overflow) = extractedBytes.addingReportingOverflow(info.size)
                    if overflow || nextBytes > limits.maxTotalUncompressedBytes {
                        throw ZipError.exceedsTotalSizeLimit(overflow ? Int64.max : nextBytes)
                    }
                    extractedBytes = nextBytes
                } else {
                    throw ZipError.specialFileNotAllowed(name)
                }
            }
        }

        // Determine whether extracted root is wrapped in a single folder containing WoW.exe.
        var extractedRoot = staging
        if let wrapper = report.strippedWrapperFolder {
            let candidate = staging.appending(path: wrapper, directoryHint: .isDirectory)
            if SafeFileInfo(lstatAt: candidate.appending(path: "WoW.exe")) != nil {
                extractedRoot = candidate
            }
        }

        // A pre-existing client must not supply missing files for an incomplete archive.
        _ = try ClientInspector.inspect(clientRoot: extractedRoot)
        let extractedFiles = IntegrityManifest.enumerateClientFiles(in: extractedRoot)
        for rel in extractedFiles {
            let src = try SafeFS.containedURL(for: rel, in: extractedRoot)
            let dst = try SafeFS.containedURL(for: rel, in: dstRoot)
            try SafeFS.atomicReplace(from: src, to: dst)
        }
        let inspection = try ClientInspector.inspect(clientRoot: dstRoot)
        let manifest = try IntegrityManifest.generate(
            for: dstRoot,
            sourceDescription: "local-zip:\(archiveURL.lastPathComponent)",
            progress: progress
        )
        try manifest.save(to: dstRoot)
        try RealmlistManager.ensureOriginalBackups(in: dstRoot)
        return ClientImporter.ImportResult(
            clientRoot: dstRoot,
            inspection: inspection,
            manifest: manifest,
            copiedFiles: manifest.entries.count,
            totalBytes: report.totalUncompressedBytes
        )
        #else
        throw ZipError.extractionFailed("Archive extraction via /usr/bin/ditto is only available on macOS.")
        #endif
    }

    private static func u16(_ b: [UInt8], at i: Int) -> UInt16? {
        guard i >= 0, i + 2 <= b.count else { return nil }
        return UInt16(b[i]) | (UInt16(b[i + 1]) << 8)
    }

    private static func u32(_ b: [UInt8], at i: Int) -> UInt32? {
        guard i >= 0, i + 4 <= b.count else { return nil }
        return UInt32(b[i]) | (UInt32(b[i + 1]) << 8) | (UInt32(b[i + 2]) << 16) | (UInt32(b[i + 3]) << 24)
    }

    private static func u64(_ b: [UInt8], at i: Int) -> UInt64? {
        guard let lo = u32(b, at: i), let hi = u32(b, at: i + 4) else { return nil }
        return UInt64(lo) | (UInt64(hi) << 32)
    }
}

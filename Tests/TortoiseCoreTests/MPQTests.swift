import Foundation
import Testing
@testable import TortoiseCore

#if canImport(Compression)
import Compression
#endif

@Suite("MPQ v1 Reader & Local GameFonts")
struct MPQTests {
    private let sampleText = Data(String(repeating: "Tortoise local MPQ test payload. ", count: 120).utf8)

    // MARK: - Synthetic MPQ v1 Builder

    private static func le32(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value.littleEndian) { Data($0) }
    }

    private static func le16(_ value: UInt16) -> Data {
        withUnsafeBytes(of: value.littleEndian) { Data($0) }
    }

    private static func makeMPQ(
        _ files: [(name: String, data: Data, compressed: Bool)],
        prefix: Int = 0,
        sectorShift: UInt16 = 0
    ) -> Data {
        let sectorSize = 512 << Int(sectorShift)
        var body = Data()
        var blocks: [UInt32] = []

        for file in files {
            let position = UInt32(32 + body.count)
            #if canImport(Compression)
            if file.compressed, !file.data.isEmpty {
                let sectors = stride(from: 0, to: file.data.count, by: sectorSize).map {
                    file.data.subdata(in: $0..<min($0 + sectorSize, file.data.count))
                }
                let tableSize = (sectors.count + 1) * 4
                var offsets: [UInt32] = []
                var payload = Data()
                for sector in sectors {
                    offsets.append(UInt32(tableSize + payload.count))
                    let packed = zlib(sector)
                    if packed.count + 1 < sector.count {
                        payload.append(0x02)
                        payload.append(packed)
                    } else {
                        payload.append(sector)
                    }
                }
                offsets.append(UInt32(tableSize + payload.count))
                let chunk = offsets.reduce(into: Data()) { $0.append(le32($1)) } + payload
                body.append(chunk)
                blocks += [position, UInt32(chunk.count), UInt32(file.data.count), 0x8000_0200]
                continue
            }
            #endif
            body.append(file.data)
            blocks += [position, UInt32(file.data.count), UInt32(file.data.count), 0x8000_0000]
        }

        let hashCount = 16
        var hashes = [UInt32](repeating: 0xFFFF_FFFF, count: hashCount * 4)
        for (index, file) in files.enumerated() {
            var slot = Int(MPQArchive.hash(file.name, type: 0)) & (hashCount - 1)
            while hashes[slot * 4 + 3] != 0xFFFF_FFFF {
                slot = (slot + 1) & (hashCount - 1)
            }
            hashes[slot * 4] = MPQArchive.hash(file.name, type: 1)
            hashes[slot * 4 + 1] = MPQArchive.hash(file.name, type: 2)
            hashes[slot * 4 + 2] = 0
            hashes[slot * 4 + 3] = UInt32(index)
        }

        let hashOffset = UInt32(32 + body.count)
        let blockOffset = hashOffset + UInt32(hashCount * 16)
        let archiveSize = blockOffset + UInt32(blocks.count * 4)

        var archive = Data(repeating: 0, count: prefix)
        archive += le32(0x1A51_504D) // "MPQ\x1A"
        archive += le32(32)          // headerSize
        archive += le32(archiveSize)
        archive += le16(0)           // formatVersion v1
        archive += le16(sectorShift)
        archive += le32(hashOffset)
        archive += le32(blockOffset)
        archive += le32(UInt32(hashCount))
        archive += le32(UInt32(files.count))
        archive += body

        for word in MPQArchive.encrypt(hashes, key: MPQArchive.hash("(hash table)", type: 3)) {
            archive += le32(word)
        }
        for word in MPQArchive.encrypt(blocks, key: MPQArchive.hash("(block table)", type: 3)) {
            archive += le32(word)
        }
        return archive
    }

    #if canImport(Compression)
    private static func zlib(_ data: Data) -> Data {
        var output = Data(count: data.count + 64)
        let size = output.withUnsafeMutableBytes { out -> Int in
            guard let outBase = out.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return data.withUnsafeBytes { input -> Int in
                guard let inBase = input.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_encode_buffer(outBase, out.count, inBase, input.count, nil, COMPRESSION_ZLIB)
            }
        }
        var a: UInt32 = 1
        var b: UInt32 = 0
        for byte in data {
            a = (a + UInt32(byte)) % 65521
            b = (b + a) % 65521
        }
        let adler = (b << 16 | a).bigEndian
        return Data([0x78, 0x9C]) + output.prefix(size) + withUnsafeBytes(of: adler) { Data($0) }
    }
    #endif

    // MARK: - Archive Reading Tests

    @Test func readsStoredFilesAndHandlesCaseAndSlashes() throws {
        let dir = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "stored.MPQ")
        let mpq = Self.makeMPQ([
            ("Fonts\\FRIZQT__.TTF", sampleText, false),
            ("readme.txt", Data("plain".utf8), false),
        ])
        try mpq.write(to: url, options: .atomic)

        let archive = try MPQArchive(url: url)
        #expect(try archive.read("Fonts\\FRIZQT__.TTF") == sampleText)
        #expect(try archive.read("fonts/frizqt__.ttf") == sampleText)
        #expect(try archive.read("readme.txt") == Data("plain".utf8))
        #expect(archive.contains("readme.txt"))
        #expect(!archive.contains("missing.txt"))
        #expect(throws: MPQError.notFound("missing.txt")) {
            try archive.read("missing.txt")
        }
    }

    #if canImport(Compression)
    @Test func readsZlibCompressedFiles() throws {
        let dir = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "compressed.MPQ")
        let mpq = Self.makeMPQ([("Fonts\\FRIZQT__.TTF", sampleText, true)])
        try mpq.write(to: url, options: .atomic)

        let archive = try MPQArchive(url: url)
        #expect(try archive.read("Fonts\\FRIZQT__.TTF") == sampleText)
    }
    #endif

    @Test func findsHeaderAt512ByteBoundaryAfterPadding() throws {
        let dir = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "padded.MPQ")
        let mpq = Self.makeMPQ([("a.txt", sampleText, false)], prefix: 1024, sectorShift: 1)
        try mpq.write(to: url, options: .atomic)

        let archive = try MPQArchive(url: url)
        #expect(try archive.read("a.txt") == sampleText)
    }

    // MARK: - Hardening & Rejection Tests

    @Test func rejectsNonMPQData() throws {
        let dir = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "junk.MPQ")
        try Data(repeating: 7, count: 4096).write(to: url)

        #expect(throws: MPQError.notAnArchive) {
            try MPQArchive(url: url)
        }
    }

    @Test func rejectsSymlinkedArchive() throws {
        let dir = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let realURL = dir.appending(path: "real.MPQ")
        let linkURL = dir.appending(path: "link.MPQ")
        try Self.makeMPQ([("a.txt", Data("ok".utf8), false)]).write(to: realURL)
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: realURL)

        #expect(throws: SafeFSError.self) {
            try MPQArchive(url: linkURL)
        }
        #expect(!MPQArchive.hasValidMPQMagic(at: linkURL))
    }

    @Test func rejectsInvalidSectorShift() throws {
        let dir = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "bad-shift.MPQ")
        let mpq = Self.makeMPQ([("a.txt", Data("ok".utf8), false)], sectorShift: 99)
        try mpq.write(to: url)

        #expect(throws: MPQError.notAnArchive) {
            try MPQArchive(url: url)
        }
    }

    @Test func rejectsOutOfBoundsTableOffsets() throws {
        let dir = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "oob-table.MPQ")
        var mpq = Self.makeMPQ([("a.txt", Data("ok".utf8), false)])
        // Overwrite hashOffset (at byte 16) with a value beyond archiveSize.
        let badOffset = Self.le32(0x00FF_FFFF)
        mpq.replaceSubrange(16..<20, with: badOffset)
        try mpq.write(to: url)

        #expect(throws: MPQError.notAnArchive) {
            try MPQArchive(url: url)
        }
    }

    @Test func rejectsOversizedFileSizeDoS() throws {
        let dir = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "dos.MPQ")
        let mpq = Self.makeMPQ([("big.bin", Data("payload".utf8), false)])
        try mpq.write(to: url)

        // Setting maxExtractBytes smaller than the entry's fileSize must fail before allocation.
        let archive = try MPQArchive(url: url, maxExtractBytes: 4)
        #expect(throws: MPQError.self) {
            try archive.read("big.bin")
        }
    }

    @Test func validatesMPQMagic() throws {
        let dir = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let v1 = dir.appending(path: "v1.MPQ")
        let userData = dir.appending(path: "userdata.MPQ")
        let junk = dir.appending(path: "junk.MPQ")
        let missing = dir.appending(path: "missing.MPQ")

        try Data([0x4D, 0x50, 0x51, 0x1A, 0x20, 0, 0, 0]).write(to: v1)
        try Data([0x4D, 0x50, 0x51, 0x1B, 0x20, 0, 0, 0]).write(to: userData)
        try Data("NOPE".utf8).write(to: junk)

        #expect(MPQArchive.hasValidMPQMagic(at: v1))
        #expect(MPQArchive.hasValidMPQMagic(at: userData))
        #expect(!MPQArchive.hasValidMPQMagic(at: junk))
        #expect(!MPQArchive.hasValidMPQMagic(at: missing))
    }

    // MARK: - Local GameFonts Tests

    @Test func extractsAndCachesFrizQuadrataLocally() throws {
        let clientRoot = try TestSupport.makeTempDirectory(prefix: "tortoise-client")
        let homeRoot = try TestSupport.makeTempDirectory(prefix: "tortoise-home")
        defer {
            try? FileManager.default.removeItem(at: clientRoot)
            try? FileManager.default.removeItem(at: homeRoot)
        }
        let paths = LauncherPaths(root: homeRoot)
        let font = Data([0x00, 0x01, 0x00, 0x00]) + sampleText
        _ = try TestSupport.writeFile(
            "Data/FONTS.mpq",
            content: Self.makeMPQ([(GameFonts.pathInArchive, font, false)]),
            in: clientRoot
        )

        #expect(GameFonts.cachedFrizQuadrata(paths: paths) == nil)
        let extracted = try GameFonts.extractFrizQuadrata(fromClientRoot: clientRoot, paths: paths)
        #expect(extracted != nil)
        if let extracted {
            #expect(try Data(contentsOf: extracted) == font)
            #expect(GameFonts.cachedFrizQuadrata(paths: paths) == extracted)
        }

        // Removing Data/FONTS.mpq still returns the cached copy.
        try FileManager.default.removeItem(at: clientRoot.appending(path: "Data/FONTS.mpq"))
        #expect(try GameFonts.extractFrizQuadrata(fromClientRoot: clientRoot, paths: paths) == extracted)
    }

    @Test func returnsNilWhenFontsMPQIsAbsent() throws {
        let clientRoot = try TestSupport.makeTempDirectory(prefix: "tortoise-empty-client")
        let homeRoot = try TestSupport.makeTempDirectory(prefix: "tortoise-home")
        defer {
            try? FileManager.default.removeItem(at: clientRoot)
            try? FileManager.default.removeItem(at: homeRoot)
        }
        let paths = LauncherPaths(root: homeRoot)
        try FileManager.default.createDirectory(at: clientRoot.appending(path: "Data"), withIntermediateDirectories: true)

        let extracted = try GameFonts.extractFrizQuadrata(fromClientRoot: clientRoot, paths: paths)
        #expect(extracted == nil)
        #expect(GameFonts.cachedFrizQuadrata(paths: paths) == nil)
    }

    @Test func rejectsNonTTFBytesInFontsMPQ() throws {
        let clientRoot = try TestSupport.makeTempDirectory(prefix: "tortoise-bad-font")
        let homeRoot = try TestSupport.makeTempDirectory(prefix: "tortoise-home")
        defer {
            try? FileManager.default.removeItem(at: clientRoot)
            try? FileManager.default.removeItem(at: homeRoot)
        }
        let paths = LauncherPaths(root: homeRoot)
        _ = try TestSupport.writeFile(
            "Data/fonts.MPQ",
            content: Self.makeMPQ([(GameFonts.pathInArchive, sampleText, false)]),
            in: clientRoot
        )

        #expect(throws: MPQError.damaged(GameFonts.pathInArchive)) {
            try GameFonts.extractFrizQuadrata(fromClientRoot: clientRoot, paths: paths)
        }
    }
}

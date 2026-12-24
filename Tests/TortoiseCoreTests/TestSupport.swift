import Foundation
import TortoiseCore

enum TestSupport {
    static func makeTempDirectory(prefix: String = "tortoise-test") throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "\(prefix)-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func writeFile(_ relPath: String, content: Data, in root: URL) throws -> URL {
        let url = root.appending(path: relPath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: url, options: .atomic)
        return url
    }

    /// Minimal valid PE32 i386 GUI executable image for offline inspector tests.
    static func makeSyntheticPE32Exe(isDLL: Bool = false, subsystem: UInt16 = 2) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 0x400)
        b[0] = 0x4D; b[1] = 0x5A // MZ
        putU32(&b, 0x3C, 0x80)   // PE header at 0x80
        putU32(&b, 0x80, 0x0000_4550) // "PE\0\0"
        putU16(&b, 0x84, 0x014C)      // i386
        putU16(&b, 0x86, 1)           // 1 section
        putU16(&b, 0x94, 0xE0)        // optional header size
        putU16(&b, 0x96, isDLL ? 0x2102 : 0x0102)
        putU16(&b, 0x98, 0x010B)      // PE32
        putU32(&b, 0x98 + 28, 0x0040_0000) // ImageBase
        putU16(&b, 0x98 + 68, subsystem)
        return b
    }

    /// Minimal valid synthetic client folder for offline import/verify tests.
    static func makeSyntheticClient(in root: URL, realmlist: String = "set realmlist example.invalid\r\n") throws {
        _ = try writeFile("WoW.exe", content: Data(makeSyntheticPE32Exe()), in: root)
        _ = try writeFile("Data/base.MPQ", content: Data([0x4D, 0x50, 0x51, 0x1A, 0x20, 0, 0, 0]), in: root)
        _ = try writeFile("Data/patch-6.mpq", content: Data("patch6-data".utf8), in: root)
        _ = try writeFile("Data/patch-7.mpq", content: Data("patch7-data".utf8), in: root)
        _ = try writeFile("realmlist.wtf", content: Data(realmlist.utf8), in: root)
        _ = try writeFile("WTF/Config.wtf", content: Data("SET gxResolution \"1024x768\"\r\nSET realmList \"example.invalid\"\r\n".utf8), in: root)
    }

    /// Builds a minimal ZIP central directory + EOCD buffer for pre-flight security tests.
    struct SyntheticZipEntry {
        let name: String
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let creatorOS: UInt8
        let unixMode: UInt16
    }

    static func makeSyntheticZipCD(_ entries: [SyntheticZipEntry]) -> [UInt8] {
        var cd: [UInt8] = []
        for e in entries {
            let nameBytes = [UInt8](e.name.utf8)
            var rec = [UInt8](repeating: 0, count: 46)
            putU32(&rec, 0, 0x0201_4B50)
            putU16(&rec, 4, UInt16(e.creatorOS) << 8 | 20)
            putU32(&rec, 20, e.compressedSize)
            putU32(&rec, 24, e.uncompressedSize)
            putU16(&rec, 28, UInt16(nameBytes.count))
            putU32(&rec, 38, UInt32(e.unixMode) << 16)
            cd += rec + nameBytes
        }
        var eocd = [UInt8](repeating: 0, count: 22)
        putU32(&eocd, 0, 0x0605_4B50)
        putU16(&eocd, 10, UInt16(entries.count))
        putU32(&eocd, 12, UInt32(cd.count))
        putU32(&eocd, 16, 0)
        return cd + eocd
    }

    static func putU16(_ b: inout [UInt8], _ o: Int, _ v: UInt16) {
        b[o] = UInt8(v & 0xFF)
        b[o + 1] = UInt8((v >> 8) & 0xFF)
    }

    static func putU32(_ b: inout [UInt8], _ o: Int, _ v: UInt32) {
        b[o] = UInt8(v & 0xFF)
        b[o + 1] = UInt8((v >> 8) & 0xFF)
        b[o + 2] = UInt8((v >> 16) & 0xFF)
        b[o + 3] = UInt8((v >> 24) & 0xFF)
    }
}

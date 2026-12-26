import Foundation

/// Parsed PE32/PE32+ metadata for executable and DLL inspection (`P2-07`).
/// Strictly bounds-checked and read-only; extends the DLL-only check in upstream `PEVersion.swift`.
public struct PEInfo: Sendable, Equatable {
    public enum Architecture: String, Sendable, Equatable {
        case x86
        case x64
        case arm64
        case unknown
    }

    public let fileSize: Int64
    public let sha256: String
    public let machine: UInt16
    public let architecture: Architecture
    public let isPE32Plus: Bool
    public let isDLL: Bool
    public let subsystem: UInt16
    public let imageBase: UInt64
    public let timeDateStamp: UInt32
    public let sectionCount: Int
    public let fileVersion: String?
    public let importedModules: [String]?

    public var isWindowsGUI32: Bool {
        !isPE32Plus && !isDLL && architecture == .x86 && subsystem == 2
    }
}

public enum PEInspectorError: Error, Equatable, LocalizedError {
    case notAPEFile
    case truncatedHeader
    case invalidSectionTable

    public var errorDescription: String? {
        switch self {
        case .notAPEFile: "File is not a valid Windows PE executable or DLL."
        case .truncatedHeader: "PE header is truncated or corrupt."
        case .invalidSectionTable: "PE section table is out of bounds."
        }
    }
}

public enum PEInspector {
    private static let dllCharacteristic: UInt16 = 0x2000

    public struct Section: Sendable, Equatable {
        public let name: String
        public let virtualAddress: UInt32
        public let virtualSize: UInt32
        public let rawPointer: UInt32
        public let rawSize: UInt32
    }

    public static func inspect(fileAt url: URL) throws -> PEInfo {
        let info = SafeFileInfo(lstatAt: url)
        guard let info, info.isRegularFile else {
            throw PEInspectorError.notAPEFile
        }
        let sha = try SafeFS.sha256(ofFileAt: url)
        let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
        return try bytes.withUnsafeBytes { try parseBuffer($0, fileSize: info.size, sha256: sha) }
    }

    public static func parse(_ bytes: [UInt8], fileSize: Int64? = nil, sha256: String = "") throws -> PEInfo {
        try bytes.withUnsafeBytes { try parseBuffer($0, fileSize: fileSize, sha256: sha256) }
    }

    private static func parseBuffer(_ bytes: UnsafeRawBufferPointer, fileSize: Int64?, sha256: String) throws -> PEInfo {
        guard bytes.count >= 0x40, bytes[0] == 0x4D, bytes[1] == 0x5A else { // "MZ"
            throw PEInspectorError.notAPEFile
        }
        let peOffset = Int(u32(bytes, at: 0x3C) ?? 0)
        guard peOffset >= 0x40,
              let sig = u32(bytes, at: peOffset), sig == 0x0000_4550, // "PE\0\0"
              let machine = u16(bytes, at: peOffset + 4),
              let sectionCount = u16(bytes, at: peOffset + 6),
              let timeStamp = u32(bytes, at: peOffset + 8),
              let optSize = u16(bytes, at: peOffset + 20),
              let characteristics = u16(bytes, at: peOffset + 22)
        else { throw PEInspectorError.truncatedHeader }

        let optOffset = peOffset + 24
        guard optSize >= 96, optOffset + Int(optSize) <= bytes.count,
              let optMagic = u16(bytes, at: optOffset)
        else { throw PEInspectorError.truncatedHeader }

        let isPE32Plus: Bool
        let imageBase: UInt64
        let subsystem: UInt16
        switch optMagic {
        case 0x010B:
            isPE32Plus = false
            imageBase = UInt64(u32(bytes, at: optOffset + 28) ?? 0)
            subsystem = u16(bytes, at: optOffset + 68) ?? 0
        case 0x020B:
            isPE32Plus = true
            imageBase = u64(bytes, at: optOffset + 24) ?? 0
            subsystem = u16(bytes, at: optOffset + 68) ?? 0
        default:
            throw PEInspectorError.truncatedHeader
        }

        let secTableOffset = optOffset + Int(optSize)
        guard secTableOffset + Int(sectionCount) * 40 <= bytes.count else {
            throw PEInspectorError.invalidSectionTable
        }

        let arch: PEInfo.Architecture = switch machine {
        case 0x014C: .x86
        case 0x8664: .x64
        case 0xAA64: .arm64
        default: .unknown
        }

        let version = readFixedFileVersion(bytes, optOffset: optOffset, optSize: Int(optSize),
                                           isPE32Plus: isPE32Plus, secTableOffset: secTableOffset,
                                           sectionCount: Int(sectionCount))

        return PEInfo(
            fileSize: fileSize ?? Int64(bytes.count),
            sha256: sha256,
            machine: machine,
            architecture: arch,
            isPE32Plus: isPE32Plus,
            isDLL: (characteristics & dllCharacteristic) != 0,
            subsystem: subsystem,
            imageBase: imageBase,
            timeDateStamp: timeStamp,
            sectionCount: Int(sectionCount),
            fileVersion: version,
            importedModules: isPE32Plus ? nil : imports(bytes, optional: optOffset, size: Int(optSize), sections: Int(sectionCount))
        )
    }

    /// Reads an ASCII string at a known file offset strictly bounded inside `bytes` (for reporting only).
    public static func readASCII(at offset: Int, maxLength: Int, in bytes: [UInt8]) -> String? {
        guard offset >= 0, maxLength > 0, offset <= bytes.count, maxLength <= bytes.count - offset else { return nil }
        let slice = bytes[offset..<(offset + maxLength)]
        let trimmed = slice.prefix(while: { $0 != 0 })
        guard !trimmed.isEmpty, trimmed.allSatisfy({ (0x20...0x7E).contains($0) }) else { return nil }
        return String(decoding: trimmed, as: UTF8.self)
    }

    private static func readFixedFileVersion(
        _ bytes: UnsafeRawBufferPointer, optOffset: Int, optSize: Int, isPE32Plus: Bool,
        secTableOffset: Int, sectionCount: Int
    ) -> String? {
        // Resource directory entry index 2 (16 bytes into data directories).
        let dirStart = optOffset + (isPE32Plus ? 112 : 96)
        guard dirStart + 24 <= optOffset + optSize,
              let rsrcRVA = u32(bytes, at: dirStart + 16), rsrcRVA != 0
        else { return nil }

        var rsrcSection: Section?
        for i in 0..<sectionCount {
            let s = secTableOffset + i * 40
            guard let vSize = u32(bytes, at: s + 8),
                  let vAddr = u32(bytes, at: s + 12),
                  let rawSize = u32(bytes, at: s + 16),
                  let rawPtr = u32(bytes, at: s + 20)
            else { return nil }
            let span = max(vSize, rawSize)
            if rsrcRVA >= vAddr && rsrcRVA < vAddr &+ span {
                rsrcSection = Section(name: "", virtualAddress: vAddr, virtualSize: vSize, rawPointer: rawPtr, rawSize: rawSize)
                break
            }
        }
        guard let sec = rsrcSection else { return nil }
        func rvaToOffset(_ rva: UInt32) -> Int? {
            guard rva >= sec.virtualAddress else { return nil }
            let rel = rva - sec.virtualAddress
            guard rel < sec.rawSize else { return nil }
            let off = Int(sec.rawPointer) + Int(rel)
            return off >= 0 && off < bytes.count ? off : nil
        }

        // RT_VERSION = 16 -> first id -> first lang -> IMAGE_RESOURCE_DATA_ENTRY
        guard let rootOff = rvaToOffset(rsrcRVA),
              let typeOff = findDirEntry(bytes, baseOff: rootOff, tableOff: rootOff, id: 16, rvaToOffset: rvaToOffset),
              let nameOff = firstDirEntry(bytes, baseOff: rootOff, tableOff: typeOff, rvaToOffset: rvaToOffset),
              let langOff = firstDirEntry(bytes, baseOff: rootOff, tableOff: nameOff, rvaToOffset: rvaToOffset),
              let dataRVA = u32(bytes, at: langOff),
              let dataSize = u32(bytes, at: langOff + 4),
              let fileOff = rvaToOffset(dataRVA),
              fileOff + Int(min(dataSize, 128)) <= bytes.count
        else { return nil }

        // Scan first 128 bytes for VS_FIXEDFILEINFO signature 0xFEEF04BD.
        let end = min(fileOff + Int(min(dataSize, 128)), bytes.count - 16)
        guard fileOff <= end else { return nil }
        for off in stride(from: fileOff, through: end, by: 4) {
            if u32(bytes, at: off) == 0xFEEF_04BD,
               let ms = u32(bytes, at: off + 8),
               let ls = u32(bytes, at: off + 12) {
                return "\(ms >> 16).\(ms & 0xFFFF).\(ls >> 16).\(ls & 0xFFFF)"
            }
        }
        return nil
    }

    private static func findDirEntry(
        _ bytes: UnsafeRawBufferPointer, baseOff: Int, tableOff: Int, id: UInt32,
        rvaToOffset: (UInt32) -> Int?
    ) -> Int? {
        guard let named = u16(bytes, at: tableOff + 12),
              let idCount = u16(bytes, at: tableOff + 14)
        else { return nil }
        let start = tableOff + 16 + Int(named) * 8
        for i in 0..<Int(idCount) {
            let e = start + i * 8
            guard let entryID = u32(bytes, at: e), let data = u32(bytes, at: e + 4) else { return nil }
            if entryID == id {
                let target = baseOff + Int(data & 0x7FFF_FFFF)
                return target < bytes.count ? target : nil
            }
        }
        return nil
    }

    private static func firstDirEntry(
        _ bytes: UnsafeRawBufferPointer, baseOff: Int, tableOff: Int,
        rvaToOffset: (UInt32) -> Int?
    ) -> Int? {
        guard let named = u16(bytes, at: tableOff + 12),
              let idCount = u16(bytes, at: tableOff + 14),
              Int(named) + Int(idCount) > 0
        else { return nil }
        guard let data = u32(bytes, at: tableOff + 20) else { return nil }
        let target = baseOff + Int(data & 0x7FFF_FFFF)
        return target < bytes.count ? target : nil
    }

    // Standard PE32 imports only. Delay-loaded modules and runtime lookups are not represented.
    private static func imports(_ bytes: UnsafeRawBufferPointer, optional: Int, size: Int,
                                sections: Int) -> [String]? {
        guard size >= 96, let count = u32(bytes, at: optional + 92) else { return nil }
        if count < 2 { return [] }
        guard size >= 112, let directory = u32(bytes, at: optional + 104),
              let length = u32(bytes, at: optional + 108), sections <= 96 else { return nil }
        if directory == 0 && length == 0 { return [] }
        func map(_ rva: UInt32) -> Range<Int>? {
            for i in 0..<sections {
                let base = optional + size + 40 * i
                guard let start = u32(bytes, at: base + 12), let span = u32(bytes, at: base + 16),
                      let raw = u32(bytes, at: base + 20), rva >= start, rva - start < span else { continue }
                let end = Int(raw) + Int(span)
                guard end <= bytes.count else { return nil }
                return (Int(raw) + Int(rva - start))..<end
            }
            return nil
        }
        guard let table = map(directory) else { return nil }
        var names = Set<String>()
        for i in 0..<min(512, min(Int(length), table.count) / 20) {
            let at = table.lowerBound + 20 * i
            if (at..<(at + 20)).allSatisfy({ bytes[$0] == 0 }) { return names.sorted() }
            guard let name = u32(bytes, at: at + 12), name != 0, let range = map(name),
                  let end = range.prefix(256).first(where: { bytes[$0] == 0 }),
                  end > range.lowerBound else { return nil }
            let chars = bytes[range.lowerBound..<end]
            guard chars.allSatisfy({ (32...126).contains($0) }) else { return nil }
            let value = String(decoding: chars, as: UTF8.self).lowercased()
            guard SafeFS.isSafeComponent(value) else { return nil }
            names.insert(value)
        }
        return nil
    }

    private static func u16(_ b: UnsafeRawBufferPointer, at i: Int) -> UInt16? {
        guard i >= 0, i + 2 <= b.count else { return nil }
        return UInt16(b[i]) | (UInt16(b[i + 1]) << 8)
    }

    private static func u32(_ b: UnsafeRawBufferPointer, at i: Int) -> UInt32? {
        guard i >= 0, i + 4 <= b.count else { return nil }
        return UInt32(b[i]) | (UInt32(b[i + 1]) << 8) | (UInt32(b[i + 2]) << 16) | (UInt32(b[i + 3]) << 24)
    }

    private static func u64(_ b: UnsafeRawBufferPointer, at i: Int) -> UInt64? {
        guard let lo = u32(b, at: i), let hi = u32(b, at: i + 4) else { return nil }
        return UInt64(lo) | (UInt64(hi) << 32)
    }
}

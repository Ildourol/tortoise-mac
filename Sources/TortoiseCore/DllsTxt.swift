import Foundation

/// Preserves BOM, line endings, comments, and user entries when reading/writing `dlls.txt`.
/// Adapted from `upstream/octomac/Sources/OctoCore/DllsTxt.swift`.
public struct DllsTxt: Sendable, Equatable {
    public var lines: [String]
    public var hasBOM: Bool
    public var newline: String
    public var hasTrailingNewline: Bool

    public init(lines: [String] = [], hasBOM: Bool = false, newline: String = "\r\n", hasTrailingNewline: Bool = true) {
        self.lines = lines
        self.hasBOM = hasBOM
        self.newline = newline
        self.hasTrailingNewline = hasTrailingNewline
    }

    public static func key(for entry: String) -> String {
        let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.replacingOccurrences(of: "\\", with: "/").lowercased()
    }

    public static func parse(_ data: Data) -> DllsTxt {
        let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
        let hasBOM = data.count >= 3 && Array(data.prefix(3)) == bom
        let bodyData = hasBOM ? data.dropFirst(3) : data[...]
        let text = String(decoding: bodyData, as: UTF8.self)
        guard !text.isEmpty else {
            return DllsTxt(lines: [], hasBOM: hasBOM, newline: "\r\n", hasTrailingNewline: false)
        }
        let newline = text.contains("\r\n") ? "\r\n" : "\n"
        let hasTrailing = text.hasSuffix("\n")
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map {
            $0.hasSuffix("\r") ? String($0.dropLast()) : String($0)
        }
        if hasTrailing, lines.last == "" { lines.removeLast() }
        return DllsTxt(lines: lines, hasBOM: hasBOM, newline: newline, hasTrailingNewline: hasTrailing)
    }

    public func encode() -> Data {
        var out = Data()
        if hasBOM { out.append(contentsOf: [0xEF, 0xBB, 0xBF]) }
        if !lines.isEmpty {
            let body = lines.joined(separator: newline) + (hasTrailingNewline ? newline : "")
            out.append(Data(body.utf8))
        }
        return out
    }

    /// Non-empty, non-comment entries in file order.
    public var activeEntries: [String] {
        lines.compactMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), !trimmed.hasPrefix(";") else { return nil }
            return trimmed
        }
    }

    public static func load(from clientRoot: URL) -> DllsTxt {
        guard let url = try? SafeFS.containedURL(for: "dlls.txt", in: clientRoot),
              let data = try? Data(contentsOf: url)
        else { return DllsTxt() }
        return parse(data)
    }

    public func save(to clientRoot: URL) throws {
        let url = try SafeFS.containedURL(for: "dlls.txt", in: clientRoot)
        try encode().write(to: url, options: .atomic)
    }
}

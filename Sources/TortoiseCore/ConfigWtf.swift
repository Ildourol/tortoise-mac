import Foundation

/// Preserves original `WTF/Config.wtf` line endings and unrelated settings while editing specific keys.
/// Derived from `upstream/octomac/Sources/OctoCore/DisplayMatch.swift` (`ConfigWtf`).
public enum ConfigWtf {
    public static let relativePath = "WTF/Config.wtf"

    public static func url(in clientRoot: URL) throws -> URL {
        try SafeFS.containedURL(for: relativePath, in: clientRoot)
    }

    static func readText(at file: URL) throws -> (text: String, encoding: String.Encoding)? {
        guard let info = SafeFileInfo(lstatAt: file) else { return nil }
        if info.isSymlink {
            throw SafeFSError.symlinkDetected(file.lastPathComponent)
        }
        guard info.isRegularFile else {
            throw SafeFSError.invalidPath(file.lastPathComponent)
        }
        let data = try Data(contentsOf: file)
        // Decode the marker separately so Foundation cannot consume it on newer systems.
        let hasBOM = data.starts(with: [0xEF, 0xBB, 0xBF])
        if let decoded = String(data: data.dropFirst(hasBOM ? 3 : 0), encoding: .utf8) {
            let utf8 = hasBOM ? "\u{FEFF}" + decoded : decoded
            return (utf8, .utf8)
        }
        guard let latin1 = String(data: data, encoding: .isoLatin1) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        return (latin1, .isoLatin1)
    }

    /// Reads the value of `SET <key> "<value>"` (case-insensitive on command and key).
    public static func value(of key: String, in clientRoot: URL) -> String? {
        guard let file = try? url(in: clientRoot),
              let text = try? readText(at: file)?.text
        else { return nil }
        return value(of: key, inText: text)
    }

    public static func value(of key: String, inText text: String) -> String? {
        let stripped = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        for line in stripped.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).reversed() {
            if let parsed = parse(line), parsed.key.caseInsensitiveCompare(key) == .orderedSame {
                return parsed.value
            }
        }
        return nil
    }

    /// Returns all `SET <key> "<value>"` entries found in `WTF/Config.wtf`.
    public static func allValues(in clientRoot: URL) -> [String: String] {
        guard let file = try? url(in: clientRoot),
              let text = try? readText(at: file)?.text
        else { return [:] }
        let stripped = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        var result: [String: String] = [:]
        var spellings: [String: String] = [:]
        for line in stripped.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            if let parsed = parse(line) {
                let key = parsed.key.lowercased()
                if let previous = spellings[key] { result.removeValue(forKey: previous) }
                spellings[key] = parsed.key
                result[parsed.key] = parsed.value
            }
        }
        return result
    }

    /// Sets `SET <key> "<value>"` atomically, preserving CRLF, leading UTF-8 BOM, and trailing newline.
    /// Returns `true` if the file contents changed.
    @discardableResult
    public static func set(_ key: String, to value: String, in clientRoot: URL) throws -> Bool {
        let file = try url(in: clientRoot)
        let (existing, encoding) = try readText(at: file) ?? ("", String.Encoding.utf8)
        let hasBOM = existing.hasPrefix("\u{FEFF}")
        let content = hasBOM ? String(existing.dropFirst()) : existing
        let newline = content.contains("\r\n") ? "\r\n" : "\n"
        let hadTrailingNewline = content.last?.isNewline == true
        var lines: [String] = content.isEmpty ? [] : content.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        if hadTrailingNewline, lines.last == "" { lines.removeLast() }

        let updatedLine = "SET \(key) \"\(value)\""
        var replaced = false
        for idx in lines.indices {
            if let parsed = parse(lines[idx][...]), parsed.key.caseInsensitiveCompare(key) == .orderedSame {
                lines[idx] = updatedLine
                replaced = true
            }
        }
        if !replaced {
            lines.append(updatedLine)
        }
        let body = (hasBOM ? "\u{FEFF}" : "") + lines.joined(separator: newline) + (content.isEmpty || hadTrailingNewline ? newline : "")
        if body == existing { return false }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = body.data(using: encoding) else { throw CocoaError(.fileWriteInapplicableStringEncoding) }
        try data.write(to: file, options: .atomic)
        return true
    }

    private static func parse(_ line: Substring) -> (key: String, value: String)? {
        let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
        let parts = trimmed.split(maxSplits: 2, omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
        guard parts.count == 3, parts[0].caseInsensitiveCompare("SET") == .orderedSame else { return nil }
        var rawValue = parts[2].trimmingCharacters(in: .whitespaces)
        if rawValue.count >= 2, rawValue.first == "\"", rawValue.last == "\"" {
            rawValue = String(rawValue.dropFirst().dropLast())
        }
        return (String(parts[1]), rawValue)
    }
}

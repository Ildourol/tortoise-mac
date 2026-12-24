import Foundation

/// Preserves original `WTF/Config.wtf` line endings and unrelated settings while editing specific keys.
/// Derived from `upstream/octomac/Sources/OctoCore/DisplayMatch.swift` (`ConfigWtf`).
public enum ConfigWtf {
    public static let relativePath = "WTF/Config.wtf"

    public static func url(in clientRoot: URL) throws -> URL {
        try SafeFS.containedURL(for: relativePath, in: clientRoot)
    }

    /// Reads the value of `SET <key> "<value>"` (case-insensitive on command and key).
    public static func value(of key: String, in clientRoot: URL) -> String? {
        guard let file = try? url(in: clientRoot),
              let text = try? String(contentsOf: file, encoding: .utf8)
        else { return nil }
        return value(of: key, inText: text)
    }

    public static func value(of key: String, inText text: String) -> String? {
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.hasSuffix("\r") ? rawLine.dropLast() : rawLine
            if let parsed = parse(line), parsed.key.caseInsensitiveCompare(key) == .orderedSame {
                return parsed.value
            }
        }
        return nil
    }

    /// Returns all `SET <key> "<value>"` entries found in `WTF/Config.wtf`.
    public static func allValues(in clientRoot: URL) -> [String: String] {
        guard let file = try? url(in: clientRoot),
              let text = try? String(contentsOf: file, encoding: .utf8)
        else { return [:] }
        var result: [String: String] = [:]
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.hasSuffix("\r") ? rawLine.dropLast() : rawLine
            if let parsed = parse(line) {
                result[parsed.key] = parsed.value
            }
        }
        return result
    }

    /// Sets `SET <key> "<value>"` atomically, preserving CRLF and trailing newline.
    /// Returns `true` if the file contents changed.
    @discardableResult
    public static func set(_ key: String, to value: String, in clientRoot: URL) throws -> Bool {
        let file = try url(in: clientRoot)
        let existing = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        let newline = existing.contains("\r\n") ? "\r\n" : "\n"
        let hadTrailingNewline = existing.hasSuffix("\n")
        var lines: [String] = existing.isEmpty ? [] : existing.split(separator: "\n", omittingEmptySubsequences: false).map {
            $0.hasSuffix("\r") ? String($0.dropLast()) : String($0)
        }
        if hadTrailingNewline, lines.last == "" { lines.removeLast() }

        let updatedLine = "SET \(key) \"\(value)\""
        var replaced = false
        for idx in lines.indices {
            if let parsed = parse(lines[idx][...]), parsed.key.caseInsensitiveCompare(key) == .orderedSame {
                if lines[idx] == updatedLine { return false }
                lines[idx] = updatedLine
                replaced = true
                break
            }
        }
        if !replaced {
            lines.append(updatedLine)
        }
        let body = lines.joined(separator: newline) + (existing.isEmpty || hadTrailingNewline ? newline : "")
        if body == existing { return false }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(body.utf8).write(to: file, options: .atomic)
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

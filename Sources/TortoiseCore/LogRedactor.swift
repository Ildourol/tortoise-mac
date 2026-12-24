import Foundation

/// Hardened diagnostic log redactor fixing `SEC-07` (`P2-15`):
/// redacts macOS usernames, emails, IPv4 addresses, bearer/API tokens, and account/password entries.
public enum LogRedactor {
    /// Matches upstream `MacCrashReport.newest` cap so diagnostic collection never reads unbounded `.ips` files.
    public static let maxCrashReportBytes: Int64 = 8 << 20

    public static func redact(_ text: String, namesToRedact: [String] = []) -> String {
        var out = text

        // 1. Account / password / token Config.wtf & auth lines
        out = replaceRegex(#"(?im)^(SET\s+(?:accountName|password|token)\s+)"[^"]*""#, in: out, with: "$1\"<REDACTED>\"")
        out = replaceRegex(#"(?i)(Bearer\s+)[A-Za-z0-9._\-]{8,}"#, in: out, with: "$1<REDACTED>")
        out = replaceRegex(#"(?i)(PRIVATE-TOKEN|Authorization|api[_-]?key)\s*[:=]\s*[^\s"']+"#, in: out, with: "$1: <REDACTED>")

        // 2. macOS home directory usernames (/Users/<name>/)
        out = replaceRegex(#"/Users/[^/\s"']+"#, in: out, with: "/Users/<USER>")

        // 3. Email addresses
        out = replaceRegex(#"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#, in: out, with: "<EMAIL>")

        // 4. IPv4 addresses (redact non-loopback or all IPv4s consistently for privacy)
        out = replaceRegex(#"\b(?:25[0-5]|2[0-4]\d|1?\d?\d)(?:\.(?:25[0-5]|2[0-4]\d|1?\d?\d)){3}\b"#, in: out, with: "<IP>")

        // 5. Caller-supplied player/account/character names (>= 3 chars)
        let sorted = namesToRedact
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 3 }
            .sorted { $0.count > $1.count }
        for name in sorted {
            let escaped = NSRegularExpression.escapedPattern(for: name)
            let pattern = name.count >= 6 ? escaped : #"\b"# + escaped + #"\b"#
            out = replaceRegex("(?i)" + pattern, in: out, with: "<NAME>")
        }
        return out
    }

    public static func shouldIncludeCrashReport(at url: URL) -> Bool {
        guard let info = SafeFileInfo(lstatAt: url), info.isRegularFile else { return false }
        return info.size > 0 && info.size <= maxCrashReportBytes
    }

    private static func replaceRegex(_ pattern: String, in text: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }
}

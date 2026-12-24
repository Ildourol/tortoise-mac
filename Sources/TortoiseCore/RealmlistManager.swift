import Foundation

/// Protects and manages `realmlist.wtf` and `WTF/Config.wtf` `realmList` (`P2-05`).
/// Confirmed on Turtle WoW `1.18.1-7272-Hotfix-2026-04-12`: BOTH files store the realm address!
public enum RealmlistManager {
    public struct AuditReport: Sendable, Equatable {
        public let realmlistValue: String?
        public let configRealmListValue: String?
        public let configRealmNameValue: String?
        public let patchlistDirectives: [String]
        public let configPatchlistValue: String?
        public let hasOctoOverride: Bool
        public let matchesProfile: Bool?
    }

    public struct ApplyResult: Sendable, Equatable {
        public let updatedRealmlist: Bool
        public let updatedConfigRealmList: Bool
        public let commentedOutPatchlists: [String]
        public let backedUpOriginalRealmlist: Bool
        public let backedUpOriginalConfig: Bool
    }

    public static func backupsDirectory(in clientRoot: URL) -> URL {
        clientRoot.standardizedFileURL
            .appending(path: LauncherIdentity.clientStateFolderName, directoryHint: .isDirectory)
            .appending(path: "backups", directoryHint: .isDirectory)
    }

    public static func originalRealmlistBackupURL(in clientRoot: URL) -> URL {
        backupsDirectory(in: clientRoot).appending(path: "realmlist.wtf.original", directoryHint: .notDirectory)
    }

    public static func originalConfigBackupURL(in clientRoot: URL) -> URL {
        backupsDirectory(in: clientRoot).appending(path: "Config.wtf.original", directoryHint: .notDirectory)
    }

    /// Creates verbatim `.original` backups if they do not already exist. Never overwrites an existing backup.
    @discardableResult
    public static func ensureOriginalBackups(in clientRoot: URL) throws -> (realmlist: Bool, config: Bool) {
        _ = try SafeFS.containedURL(for: ".tortoise/backups", in: clientRoot, allowStateDirectory: true)
        let fm = FileManager.default
        let backupDir = backupsDirectory(in: clientRoot)
        for name in ["realmlist.wtf.original", "Config.wtf.original"] {
            let file = try SafeFS.containedURL(for: ".tortoise/backups/" + name, in: clientRoot, allowStateDirectory: true)
            if let info = SafeFileInfo(lstatAt: file), !info.isRegularFile { throw SafeFSError.invalidPath(name) }
        }
        var didRealmlist = false
        var didConfig = false

        let realmlistURL = try SafeFS.containedURL(for: "realmlist.wtf", in: clientRoot)
        let rlBackup = originalRealmlistBackupURL(in: clientRoot)
        if SafeFileInfo(lstatAt: realmlistURL)?.isRegularFile == true && !fm.fileExists(atPath: rlBackup.path(percentEncoded: false)) {
            try fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
            try fm.copyItem(at: realmlistURL, to: rlBackup)
            didRealmlist = true
        }

        let configURL = try ConfigWtf.url(in: clientRoot)
        let cfgBackup = originalConfigBackupURL(in: clientRoot)
        if SafeFileInfo(lstatAt: configURL)?.isRegularFile == true && !fm.fileExists(atPath: cfgBackup.path(percentEncoded: false)) {
            try fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
            try fm.copyItem(at: configURL, to: cfgBackup)
            didConfig = true
        }

        return (didRealmlist, didConfig)
    }

    private static func parseDirective(_ line: String) -> (keyword: String, value: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix(";") { return nil }
        let parts = trimmed.split(maxSplits: 2, omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
        guard parts.count == 3, parts[0].caseInsensitiveCompare("set") == .orderedSame else { return nil }
        let keyword = parts[1].lowercased()
        guard keyword == "realmlist" || keyword == "patchlist" else { return nil }
        let value = parts[2].trimmingCharacters(in: .whitespaces)
        return (keyword, value)
    }

    /// Inspects `realmlist.wtf` and `WTF/Config.wtf` without modifying anything.
    public static func audit(in clientRoot: URL, expectedProfile: ServerProfile? = nil) throws -> AuditReport {
        let realmlistURL = try SafeFS.containedURL(for: "realmlist.wtf", in: clientRoot)
        let rlText = try ConfigWtf.readText(at: realmlistURL)?.text

        var rlValue: String?
        var patchlists: [String] = []
        if let rlText {
            let content = rlText.hasPrefix("\u{FEFF}") ? rlText.dropFirst() : rlText[...]
            for line in content.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
                if let directive = parseDirective(String(line)) {
                    if directive.keyword == "realmlist" {
                        rlValue = directive.value
                    } else if directive.keyword == "patchlist" {
                        patchlists.append(line.trimmingCharacters(in: .whitespaces))
                    }
                }
            }
        }

        let cfgRealmList = ConfigWtf.value(of: "realmList", in: clientRoot)
        let cfgRealmName = ConfigWtf.value(of: "realmName", in: clientRoot)
        let cfgPatchlist = ConfigWtf.value(of: "patchlist", in: clientRoot)

        let combinedCheck = [rlValue, cfgRealmList, cfgPatchlist].compactMap { $0 } + patchlists
        let hasOcto = combinedCheck.contains { $0.lowercased().contains("octowow.st") }

        let matches: Bool?
        if let expectedProfile {
            let target = expectedProfile.formattedAddress.lowercased()
            matches = (rlValue?.lowercased() == target)
                && (cfgRealmList?.lowercased() == target)
                && !hasOcto
        } else {
            matches = nil
        }

        return AuditReport(
            realmlistValue: rlValue,
            configRealmListValue: cfgRealmList,
            configRealmNameValue: cfgRealmName,
            patchlistDirectives: patchlists,
            configPatchlistValue: cfgPatchlist,
            hasOctoOverride: hasOcto,
            matchesProfile: matches
        )
    }

    /// Backs up originals, applies `profile` to BOTH `realmlist.wtf` and `WTF/Config.wtf` `realmList`,
    /// preserves CRLF and unrelated lines, and only clears patchlists when explicitly requested.
    public static func apply(_ profile: ServerProfile, to clientRoot: URL, clearPatchlists: Bool = false) throws -> ApplyResult {
        try profile.validate()
        let backups = try ensureOriginalBackups(in: clientRoot)

        let realmlistURL = try SafeFS.containedURL(for: "realmlist.wtf", in: clientRoot)
        let (original, encoding) = try ConfigWtf.readText(at: realmlistURL) ?? ("", String.Encoding.utf8)
        let hasBOM = original.hasPrefix("\u{FEFF}")
        let existing = hasBOM ? String(original.dropFirst()) : original
        let newline = existing.contains("\r\n") ? "\r\n" : (existing.isEmpty ? "\r\n" : "\n")
        let hadTrailing = existing.isEmpty || existing.last?.isNewline == true
        var lines: [String] = existing.isEmpty ? [] : existing.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        if !existing.isEmpty && hadTrailing && lines.last == "" { lines.removeLast() }

        let desiredLine = "set realmlist \(profile.formattedAddress)"
        var replaced = false
        var commentedPatchlists: [String] = []
        for i in lines.indices {
            if let directive = parseDirective(lines[i]) {
                if directive.keyword == "realmlist" {
                    lines[i] = desiredLine
                    replaced = true
                } else if directive.keyword == "patchlist" && clearPatchlists {
                    let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
                    commentedPatchlists.append(trimmed)
                    lines[i] = "; disabled-by-tortoise: \(trimmed)"
                }
            }
        }
        if !replaced {
            lines.append(desiredLine)
        }
        let body = lines.joined(separator: newline) + (hadTrailing ? newline : "")
        let updatedRL = body != existing
        if updatedRL {
            let text = (hasBOM ? "\u{FEFF}" : "") + body
            guard let data = text.data(using: encoding) else { throw CocoaError(.fileWriteInapplicableStringEncoding) }
            try data.write(to: realmlistURL, options: .atomic)
        }

        let updatedCfg = try ConfigWtf.set("realmList", to: profile.formattedAddress, in: clientRoot)
        if clearPatchlists, ConfigWtf.value(of: "patchlist", in: clientRoot) != nil {
            try ConfigWtf.set("patchlist", to: "", in: clientRoot)
        }
        return ApplyResult(
            updatedRealmlist: updatedRL,
            updatedConfigRealmList: updatedCfg,
            commentedOutPatchlists: commentedPatchlists,
            backedUpOriginalRealmlist: backups.realmlist,
            backedUpOriginalConfig: backups.config
        )
    }

    /// Restores the original backed-up `realmlist.wtf` (and `WTF/Config.wtf` if backed up).
    @discardableResult
    public static func restoreOriginalBackups(in clientRoot: URL) throws -> Bool {
        for name in ["realmlist.wtf.original", "Config.wtf.original"] {
            let backup = try SafeFS.containedURL(for: ".tortoise/backups/" + name, in: clientRoot, allowStateDirectory: true)
            if let info = SafeFileInfo(lstatAt: backup), !info.isRegularFile {
                throw SafeFSError.invalidPath(name)
            }
        }
        let fm = FileManager.default
        var restored = false

        let rlBackup = originalRealmlistBackupURL(in: clientRoot)
        if fm.fileExists(atPath: rlBackup.path(percentEncoded: false)) {
            let target = try SafeFS.containedURL(for: "realmlist.wtf", in: clientRoot)
            let data = try Data(contentsOf: rlBackup)
            try data.write(to: target, options: .atomic)
            restored = true
        }

        let cfgBackup = originalConfigBackupURL(in: clientRoot)
        if fm.fileExists(atPath: cfgBackup.path(percentEncoded: false)) {
            let target = try ConfigWtf.url(in: clientRoot)
            let data = try Data(contentsOf: cfgBackup)
            try data.write(to: target, options: .atomic)
            restored = true
        }

        return restored
    }
}

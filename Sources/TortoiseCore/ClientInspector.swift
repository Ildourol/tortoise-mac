import Foundation

/// Read-only inspection report for a user-supplied WoW client directory (`P2-07`).
/// Never modifies or deletes any file in the inspected directory.
public struct ClientInspectionReport: Sendable, Equatable {
    public let root: URL
    public let exeInfo: PEInfo
    public let buildStringAt0x437C04: String?
    public let buildNumberAt0x437BFC: String?
    public let signatureDecision: ExeSignatureGate.Decision
    public let dataArchives: [String]
    public let localeDirectories: [String]
    public let hasRealmlistWtf: Bool
    public let realmlistPreview: String?
    public let configRealmList: String?
    public let configRealmName: String?
    public let configKeys: [String: String]
    public let hasVanillaFixes: Bool
    public let hasD3D9: Bool
    public let hasDllsTxt: Bool
    public let dllsTxtEntries: [String]
    public let companionFiles: [String]
    /// Files that warrant user awareness (e.g., Octo-specific redirectors). Never deleted automatically.
    public let warnings: [String]
    public let detectedMods: [String: String]
    public let executableBaseline: String

    public func modStatus(_ key: String) -> String {
        let listed = dllsTxtEntries.contains { CommunityMod.normalizedModName($0) == key }
        if listed { return detectedMods[key] == nil ? "Listed · file unconfirmed" : "Listed · unverified" }
        return detectedMods[key] == nil ? "Not detected" : "Present · not listed"
    }

    public var binaryPatchesAllowed: Bool {
        if case .matchedProfile(let profile) = signatureDecision {
            return profile.binaryPatchesAllowed
        }
        return false
    }
}

public enum ClientInspectorError: Error, Equatable, LocalizedError {
    case missingClientRoot
    case missingWoWExe
    case missingDataDirectory

    public var errorDescription: String? {
        switch self {
        case .missingClientRoot: "Selected client directory does not exist."
        case .missingWoWExe: "Selected directory does not contain a regular WoW.exe file."
        case .missingDataDirectory: "Selected directory does not contain a Data/ folder."
        }
    }
}

public enum ClientInspector {
    /// Files flagged as Octo-specific or unexpected for a clean Turtle WoW client.
    /// Reported as warnings only — never deleted automatically.
    private static let flaggedFiles: [String: String] = [
        "mods/octologin.dll": "Detected OctoLogin.dll — redirects logins to OctoWoW servers. Review before launching.",

    ]

    public static func conflicts(in entries: [String]) -> [String] {
        let names = entries.map(CommunityMod.normalizedModName).filter { !$0.isEmpty }
        let unique = Set(names)
        var issues = [String]()
        if unique.count != names.count { issues.append("Duplicate DLL names in dlls.txt. Review the load list.") }
        if unique.contains("libsiliconpatch") && unique.contains("nampower") {
            issues.append("libSiliconPatch conflicts with nampower. Disable one before using VanillaFixes.")
        }
        if unique.contains("unitxp_sp3") && unique.contains("wow_turbo") {
            issues.append("UnitXP SP3 and wow_turbo provide overlapping UnitXP functions.")
        }
        if unique.contains("vanillahelpers") { issues.append("VanillaHelpers is incompatible with FEX.") }
        if unique.contains("octologin") { issues.append("OctoLogin can redirect logins. Remove its load entry.") }
        return issues
    }

    public static func inspect(clientRoot: URL) throws -> ClientInspectionReport {
        let root = clientRoot.standardizedFileURL
        guard let rootInfo = SafeFileInfo(lstatAt: root), rootInfo.isDirectory else {
            throw ClientInspectorError.missingClientRoot
        }

        let wowExeURL = try SafeFS.containedURL(for: "WoW.exe", in: root)
        guard let exeFileInfo = SafeFileInfo(lstatAt: wowExeURL), exeFileInfo.isRegularFile else {
            throw ClientInspectorError.missingWoWExe
        }

        let dataURL = try SafeFS.containedURL(for: "Data", in: root)
        guard let dataInfo = SafeFileInfo(lstatAt: dataURL), dataInfo.isDirectory else {
            throw ClientInspectorError.missingDataDirectory
        }

        let exeInfo = try PEInspector.inspect(fileAt: wowExeURL)
        // Only the ten bytes around the two legacy version fields are needed here.
        let executable = try FileHandle(forReadingFrom: wowExeURL)
        defer { try? executable.close() }
        try executable.seek(toOffset: 0x437BFC)
        let fields = Array(try executable.read(upToCount: 14) ?? Data())
        let verStr = PEInspector.readASCII(at: 8, maxLength: 6, in: fields)
        let buildStr = PEInspector.readASCII(at: 0, maxLength: 4, in: fields)
        let decision = ExeSignatureGate.evaluate(sha256: exeInfo.sha256, fileSize: exeInfo.fileSize)

        let fm = FileManager.default
        let dataEntries = (try? fm.contentsOfDirectory(atPath: dataURL.path(percentEncoded: false)))?.sorted() ?? []
        var archives: [String] = []
        var locales: [String] = []
        for entry in dataEntries {
            let entryURL = dataURL.appending(path: entry)
            guard let info = SafeFileInfo(lstatAt: entryURL) else { continue }
            if info.isRegularFile && entry.lowercased().hasSuffix(".mpq") {
                archives.append(entry)
            } else if info.isDirectory && isLikelyLocaleFolder(entry) {
                locales.append(entry)
            }
        }

        let realmlistURL = try? SafeFS.containedURL(for: "realmlist.wtf", in: root)
        let hasRealmlist = realmlistURL.flatMap { SafeFileInfo(lstatAt: $0)?.isRegularFile } ?? false
        let realmlistText = hasRealmlist ? realmlistURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) } : nil

        let configValues = ConfigWtf.allValues(in: root)
        let configRealmList = configValues.first { $0.key.lowercased() == "realmlist" }?.value
        let configRealmName = configValues.first { $0.key.lowercased() == "realmname" }?.value

        let hasVanillaFixes = (try? SafeFS.containedURL(for: "VanillaFixes.exe", in: root))
            .flatMap { SafeFileInfo(lstatAt: $0)?.isRegularFile } ?? false
        let hasD3D9 = (try? SafeFS.containedURL(for: "d3d9.dll", in: root))
            .flatMap { SafeFileInfo(lstatAt: $0)?.isRegularFile } ?? false
        let hasDllsTxt = (try? SafeFS.containedURL(for: "dlls.txt", in: root))
            .flatMap { SafeFileInfo(lstatAt: $0)?.isRegularFile } ?? false
        let dllFile = try? SafeFS.containedURL(for: "dlls.txt", in: root)
        let oversized = dllFile.flatMap { SafeFileInfo(lstatAt: $0) }.map { $0.size > 1 << 20 } ?? false
        let dllEntries = hasDllsTxt && !oversized ? DllsTxt.load(from: root).activeEntries : []

        let knownCompanions = ["TurtleWoW.exe", "TWPatcher.exe", "twloader.dll", "twdiscord.dll"]
        let companions = knownCompanions.filter { name in
            (try? SafeFS.containedURL(for: name, in: root)).flatMap { SafeFileInfo(lstatAt: $0)?.isRegularFile } ?? false
        }

        var detected: [String: String] = [:]
        for name in ["UnitXP_SP3", "VanillaHelpers", "wow_turbo", "libSiliconPatch", "transmogfix"] {
            for prefix in ["", "mods/"] {
                let relative = prefix + name + ".dll"
                guard let url = try? SafeFS.containedURL(for: relative, in: root),
                      let info = SafeFileInfo(lstatAt: url), info.isRegularFile else { continue }
                detected[name.lowercased()] = relative
                break
            }
        }
        var baseline = "No local baseline"
        if let file = try? SafeFS.containedURL(for: ".tortoise/import-manifest.json", in: root, allowStateDirectory: true),
           let info = SafeFileInfo(lstatAt: file), info.isRegularFile, info.size <= 16 << 20,
           let manifest = try? IntegrityManifest.load(from: root),
           let entry = manifest.entries.first(where: { $0.relativePath.lowercased() == "wow.exe" }) {
            baseline = entry.sha256 == exeInfo.sha256 && entry.size == exeInfo.fileSize ? "Matches local import" : "Changed since import"
        }
        var warnings = conflicts(in: dllEntries)
        if oversized { warnings.append("dlls.txt exceeds the inspection size limit.") }
        if baseline == "Changed since import" { warnings.append("WoW.exe changed since registration. Verify the source of the update.") }
        if dllEntries.contains(where: { CommunityMod.normalizedModName($0) == "transmogfix" }) {
            warnings.append("transmogfix is listed in dlls.txt. Compatibility is unverified.")
        }
        for (rel, message) in flaggedFiles.sorted(by: { $0.key < $1.key }) {
            if let url = try? SafeFS.containedURL(for: rel, in: root), SafeFileInfo(lstatAt: url) != nil {
                warnings.append(message)
            }
        }
        if let realmlistText, realmlistText.lowercased().contains("octowow.st"), (try? RealmlistManager.audit(in: root).hasOctoOverride) == true {
            warnings.append("realmlist.wtf references octowow.st — configure your server profile before launching.")
        }
        if let configRealmList, configRealmList.lowercased().contains("octowow.st") {
            warnings.append("WTF/Config.wtf realmList references octowow.st — configure your server profile before launching.")
        }
        if configValues.contains(where: { $0.key.lowercased() == "patchlist" && $0.value.lowercased().contains("octowow.st") }) {
            warnings.append("Blocked OctoWoW patchlist. Review Server settings.")
        }
        if !hasVanillaFixes && !dllEntries.isEmpty {
            warnings.append("dlls.txt lists \(dllEntries.joined(separator: ", ")), but VanillaFixes.exe is not present in the client root.")
        }
        if !exeInfo.isWindowsGUI32 {
            warnings.append("WoW.exe is not a standard 32-bit x86 Windows GUI executable.")
        }
        if case .unknownBinary = decision {
            warnings.append("WoW.exe SHA-256 is not in the verified profiles list; all binary patches will remain disabled.")
        }

        return ClientInspectionReport(
            root: root,
            exeInfo: exeInfo,
            buildStringAt0x437C04: verStr,
            buildNumberAt0x437BFC: buildStr,
            signatureDecision: decision,
            dataArchives: archives,
            localeDirectories: locales,
            hasRealmlistWtf: hasRealmlist,
            realmlistPreview: realmlistText?.trimmingCharacters(in: .whitespacesAndNewlines),
            configRealmList: configRealmList,
            configRealmName: configRealmName,
            configKeys: configValues,
            hasVanillaFixes: hasVanillaFixes,
            hasD3D9: hasD3D9,
            hasDllsTxt: hasDllsTxt,
            dllsTxtEntries: dllEntries,
            companionFiles: companions,
            warnings: warnings, detectedMods: detected, executableBaseline: baseline
        )
    }

    private static func isLikelyLocaleFolder(_ name: String) -> Bool {
        guard name.count == 4 else { return false }
        let chars = Array(name)
        return chars[0].isLowercase && chars[1].isLowercase && chars[2].isUppercase && chars[3].isUppercase
    }
}

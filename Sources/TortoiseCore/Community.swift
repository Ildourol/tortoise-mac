import Foundation

/// Snapshot fallback for Macs without the developer tools. Only these exact URLs
/// and branches qualify. A catalog cannot substitute an archive or its digest.
public struct StarterAddon: Sendable {
    public let name, revision, version, summary, digest: String
    public let size: Int64
    public var address: String { "https://github.com/shagu/\(name)" }
    public var entry: CatalogAddon {
        CatalogAddon(name: name, owner: "shagu", git: address,
                     toc: ["Author": "Shagu", "Interface": "11200", "Version": version, "Notes": summary])
    }

    public static let all: [Self] = [
        Self(name: "ShaguDPS", revision: "79c25e60f9ab3f314d69bec3d3edcbf965b7c312", version: "3.0.1", summary: "A simple and lightweight DPS and damage meter.", digest: "7edc3d52f90376c3e03ab4e064e548542759b8479ece0c04a08c251c027cbf20", size: 132108),
        Self(name: "ShaguPlates", revision: "9b2ebdf486864fea61a0bb8a5506cc88983ce37b", version: "5.4.21", summary: "Nameplate addon featuring castbars, class colors and much more. Type /splates to show the settings.", digest: "3c073e49f5178b7b13deb217d323823da6a0a271e411d2bf6c0ab6a19ce8f202", size: 2148015),
        Self(name: "ShaguTweaks", revision: "7d670218a9b1e0a6a9a9062c0f458508398f2e48", version: "GIT", summary: "A collection of tweaks and enhancements to the Default UI", digest: "867182aff015ce14de46f8152f8b4fc79e4e58bc65d0c6ac10a3559a4ee14295", size: 1512768),
        Self(name: "pfQuest", revision: "104f35678ca39ab1fb78b655f815cc7016f5e0c8", version: "7.0.1", summary: "A Questhelper and Database", digest: "19b5267ad6cb529d2198d7494a9d679ecf5445eb0b5b5f9db91b7ce16ba032d7", size: 26515998),
        Self(name: "pfUI", revision: "b2f6df84a93a4ce6adbe1fd8f0372454795151f1", version: "5.5.4", summary: "A complete user interface replacement.", digest: "52b4d816eb0bff6ec034a7076a7838a4b86e30724250209b3c7b90e7e4fef120", size: 2189251),
    ]

    public static func match(_ url: String, branch: String?) -> Self? {
        guard branch?.isEmpty != false else { return nil }
        var normalized = url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while normalized.hasSuffix("/") { normalized.removeLast() }
        return all.first {
            let addr = $0.address.lowercased()
            return normalized == addr || normalized == addr + ".git"
        }
    }

    public func install(in root: URL) async throws {
        let fm = FileManager.default
        let destination = try SafeFS.containedURL(for: "Interface/AddOns/\(name)", in: root)
        guard SafeFileInfo(lstatAt: destination) == nil else { throw CommunityError.occupied }
        let staging = try SafeFS.containedURL(for: ".tortoise/incoming/\(UUID().uuidString)", in: root, allowStateDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        let archive = staging.appending(path: "source.zip")
        let url = URL(string: "https://codeload.github.com/shagu/\(name)/zip/\(revision)")!
        try await HTTPDownloader().download(url, to: archive, expectedSize: size)
        guard try SafeFS.sha256(ofFileAt: archive) == digest else { throw CommunityError.integrity }
        let report = try ZipInstaller.preflight(archiveURL: archive)
        guard report.strippedWrapperFolder == "\(name)-\(revision)" else { throw AddonError.noToc }
        let result = try await ToolRunner.run(URL(filePath: "/usr/bin/ditto"),
            ["-x", "-k", archive.path(percentEncoded: false), staging.path(percentEncoded: false)], timeout: .seconds(90))
        let unpacked = staging.appending(path: "\(name)-\(revision)")
        guard result.succeeded, Addons.tocFields(at: unpacked.appending(path: "\(name).toc")) != nil else { throw AddonError.noToc }
        let target = try SafeFS.containedURL(for: "Interface/AddOns/\(name)", in: root)
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: unpacked, to: target)
    }
}

public enum CommunityError: LocalizedError {
    case occupied, integrity, unsafeList, enabled, conflict
    public var errorDescription: String? {
        switch self {
        case .occupied: "An existing copy is protected. Move it aside first."
        case .integrity: "The file does not match the reviewed release."
        case .unsafeList: "Cannot safely edit dlls.txt. Check its encoding and permissions."
        case .enabled: "Disable this mod in dlls.txt first."
        case .conflict: "Review conflicting DLLs in Mods before enabling this entry."
        }
    }
}

/// Release selection and load order follow OctoMac 0.1.17 DllMods.swift.
/// No Octo login modules, executable changes, or automatic mod downloads.
public struct CommunityMod: Identifiable, Sendable {
    public let name, repository, tag, digest, summary: String
    public let size: Int64
    public let previousDigest: String?
    public var id: String { name }
    public var filename: String { name + ".dll" }
    public var page: URL { URL(string: "https://github.com/\(repository)/releases/tag/\(tag)")! }
    public static let all = [
        Self(name: "ClassicAPI", repository: "brues-code/ClassicAPI", tag: "v1.26.1",
             digest: "aaa1ae19256ddcc75342b44c172eeff38722114c7a5b9b37cb28c26f055bea99",
             summary: "Adds modern Lua functions for legacy addons.", size: 4877312,
             previousDigest: "29af6ddef0ea86be1023c8f73752d413d5262a74ce6629de36d0dc06cb6f900b"),
        Self(name: "nampower", repository: "Emyrk/nampower", tag: "v4.6.3",
             digest: "96af1722ee6b1a76cbb11e59e452fe54a83f54a3da80ae24f9c7571a0a6392fe",
             summary: "Spell queueing and additional combat events.", size: 829952,
             previousDigest: "b869f3a3b37114dbf12b299da05f913e25e9274fc903b7b3e62ab81ae0fb1bec"),
        Self(name: "lexara112", repository: "xnobus/lexara112", tag: "1.1.0",
             digest: "c44b3a85cd390d8898b0a2e29c0810bc7da00aada193181198bb90950b69865d",
             summary: "Alternate text renderer. Loads last.", size: 1073152, previousDigest: nil)
    ]

    public enum State: Sendable { case missing, current, previous, protected }
    public func state(in root: URL) -> State {
        guard let file = try? SafeFS.containedURL(for: filename, in: root) else { return .protected }
        guard let info = SafeFileInfo(lstatAt: file) else { return .missing }
        guard info.isRegularFile, info.size <= 16 << 20, let sha = try? SafeFS.sha256(ofFileAt: file) else { return .protected }
        if sha == digest { return .current }
        if sha == previousDigest { return .previous }
        return .protected
    }

    static func checkedList(_ root: URL) throws -> DllsTxt {
        let url = try SafeFS.containedURL(for: "dlls.txt", in: root)
        guard let info = SafeFileInfo(lstatAt: url) else { return DllsTxt() }
        guard info.isRegularFile, info.size <= 1 << 20 else { throw CommunityError.unsafeList }
        let data = try Data(contentsOf: url)
        let list = DllsTxt.parse(data)
        guard !data.contains(0), list.encode() == data else { throw CommunityError.unsafeList }
        return list
    }

    static func normalizedModName(_ entry: String) -> String {
        let withoutComment = entry.split(maxSplits: 1, omittingEmptySubsequences: false) { $0 == "#" || $0 == ";" }
            .first.map(String.init) ?? entry
        let key = DllsTxt.key(for: withoutComment)
        let base = key.split(separator: "/").last.map(String.init) ?? ""
        return base.hasSuffix(".dll") ? String(base.dropLast(4)) : base
    }

    private func matches(_ entry: String) -> Bool {
        Self.normalizedModName(entry) == name.lowercased()
    }

    public func active(in root: URL) throws -> Bool {
        try Self.checkedList(root).activeEntries.contains(where: matches)
    }

    public func setEnabled(_ enabled: Bool, in root: URL) throws {
        var document = try Self.checkedList(root)
        let original = document.encode()
        document.lines.removeAll(where: matches)
        if enabled {
            guard state(in: root) == .current else { throw CommunityError.integrity }
            if name == "nampower",
               document.activeEntries.contains(where: { Self.normalizedModName($0) == "libsiliconpatch" }) {
                throw CommunityError.conflict
            }
            let index = name == "lexara112" ? nil : document.lines.firstIndex { Self.normalizedModName($0) == "lexara112" }
            document.lines.insert(filename, at: index ?? document.lines.endIndex)
        }
        guard original != document.encode() else { return }
        let backup = try SafeFS.containedURL(for: ".tortoise/backups/mods/\(UUID().uuidString)-dlls.txt", in: root, allowStateDirectory: true)
        try FileManager.default.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
        try original.write(to: backup, options: .withoutOverwriting)
        try document.save(to: root)
    }

    private func backup(in root: URL) throws -> URL {
        try SafeFS.containedURL(for: ".tortoise/backups/mods/\(filename).previous", in: root, allowStateDirectory: true)
    }

    public func canRestore(in root: URL) -> Bool {
        guard let previousDigest, let url = try? backup(in: root), SafeFileInfo(lstatAt: url)?.isRegularFile == true else { return false }
        return (try? SafeFS.sha256(ofFileAt: url)) == previousDigest
    }

    public func restore(in root: URL) throws {
        guard try !active(in: root) else { throw CommunityError.enabled }
        guard canRestore(in: root), state(in: root) == .current else { throw CommunityError.integrity }
        try SafeFS.atomicReplace(from: backup(in: root), to: SafeFS.containedURL(for: filename, in: root))
    }

    public func install(in root: URL) async throws {
        guard try !active(in: root) else { throw CommunityError.enabled }
        let staging = try SafeFS.containedURL(for: ".tortoise/incoming/\(UUID().uuidString)", in: root, allowStateDirectory: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        let file = staging.appending(path: filename)
        let url = URL(string: "https://github.com/\(repository)/releases/download/\(tag)/\(filename)")!
        try await HTTPDownloader().download(url, to: file, expectedSize: size)
        let pe = try PEInspector.inspect(fileAt: file)
        guard pe.sha256 == digest, pe.isDLL, pe.architecture == .x86, !pe.isPE32Plus else { throw CommunityError.integrity }
        guard try !active(in: root) else { throw CommunityError.enabled }
        let destination = try SafeFS.containedURL(for: filename, in: root)
        switch state(in: root) {
        case .missing: try FileManager.default.moveItem(at: file, to: destination)
        case .previous:
            let old = try backup(in: root)
            try FileManager.default.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !canRestore(in: root) {
                let backupStaging = old.deletingLastPathComponent()
                    .appending(path: ".\(filename).previous.\(UUID().uuidString)", directoryHint: .notDirectory)
                defer { try? FileManager.default.removeItem(at: backupStaging) }
                try FileManager.default.copyItem(at: destination, to: backupStaging)
                try SafeFS.atomicReplace(from: backupStaging, to: old)
            }
            try SafeFS.atomicReplace(from: file, to: destination)
        default: throw CommunityError.occupied
        }
    }
}

public enum ClientTweak {
    public static func apply(_ key: String, value: String, in root: URL) throws {
        guard ["gxVSync", "gxTripleBuffer", "hardwareCursor", "cameraSmoothStyle", "showGameTips"].contains(key),
              ["0", "1"].contains(value) else { throw SafeFSError.invalidPath(key) }
        _ = try SafeFS.containedURL(for: ".tortoise/backups", in: root, allowStateDirectory: true)
        let file = try ConfigWtf.url(in: root)
        if SafeFileInfo(lstatAt: file) != nil { _ = try String(contentsOf: file, encoding: .utf8) }
        try RealmlistManager.ensureOriginalBackups(in: root)
        _ = try ConfigWtf.set(key, to: value, in: root)
    }
}

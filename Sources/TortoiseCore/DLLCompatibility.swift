import Foundation

/// Local identity checks only. A matching digest does not prove runtime compatibility.
public struct DLLCompatibility: Sendable, Equatable {
    public struct Row: Identifiable, Sendable, Equatable {
        public let id: String
        public let path: String
        public let listed: Bool
        public let present: Bool
        public let sha256: String?
        public let version: String?
        public let embeddedVersion: String?
        public let imports: [String]?
        public let problem: String?
        public var identity: String {
            if let problem { return problem }
            if let version { return version + " · SHA-256 matched" }
            if let embeddedVersion { return "Reports " + embeddedVersion + " · unverified" }
            return "32-bit · unknown release"
        }
    }

    private static let disabled = "# Tortoise disabled: "
    private static let catalog = [
        "nampower", "SuperWoWhook", "UnitXP_SP3", "VanillaHelpers", "comfyatmos",
        "transmogfix", "twow-voice-bridge", "ClassicAPI", "lexara112", "wow_turbo", "libSiliconPatch"
    ]
    public let loader: Row
    public let patcher: Row
    public let rows: [Row]
    public let issues: [String]
    private let document: DllsTxt
    public var entries: [String] { document.activeEntries }
    public var experimentalHelper: Bool {
        rows.contains { $0.listed && $0.id == "vanillahelpers" && $0.version == "1.1.2" }
    }

    static func release(_ id: String, digest: String, fileSize: Int64? = nil) -> String? {
        if id == "vanillafixes", fileSize != 88_576 { return nil }
        switch (id, digest) {
        case ("vanillafixes", "228d7bb5e3b5b0c2062d6c5f40c38c2a173e4c80d8a5d9e4077be800431b48a3"),
             ("vfpatcher", "f283b6b5ad8042e7995eff9768c150042dd47de6e5f00ffe530d2e67743df81d"): return "1.5.3"
        case ("superwowhook", "bd214b32c878649e94ce654835946bd05e0ce7710e8f01bae10d8ab50a89351d"): return "2.2"
        case ("vanillahelpers", "1e74ddf6484c23482550d5f9e5f9d291085c4ac538d3b3ed9d87155521841196"): return "1.1.2"
        default:
            guard let mod = CommunityMod.all.first(where: { $0.name.lowercased() == id }) else { return nil }
            if mod.digest == digest { return mod.tag }
            if id == "nampower", mod.previousDigest == digest { return "v4.6.2" }
            return nil
        }
    }

    private static func inspect(_ entry: String, in root: URL, listed: Bool, exe: Bool = false) -> Row {
        let id = exe ? "vanillafixes" : CommunityMod.normalizedModName(entry)
        var path = String(entry.prefix { $0 != "#" && $0 != ";" })
            .trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\", with: "/")
        if path.hasPrefix("./") { path.removeFirst(2) }
        func result(_ problem: String?, _ present: Bool = false, _ info: PEInfo? = nil) -> Row {
            Row(id: id, path: path, listed: listed, present: present, sha256: info?.sha256,
                version: info.flatMap { release(id, digest: $0.sha256, fileSize: $0.fileSize) },
                embeddedVersion: info?.fileVersion, imports: info?.importedModules, problem: problem)
        }
        guard exe || path.lowercased().hasSuffix(".dll"), !path.contains(":"),
              let url = try? SafeFS.containedURL(for: path, in: root) else { return result("Unsafe or invalid path") }
        guard let file = SafeFileInfo(lstatAt: url), file.isRegularFile else { return result("Missing") }
        guard file.size <= 32 << 20, let info = try? PEInspector.inspect(fileAt: url),
              info.architecture == .x86, !info.isPE32Plus, info.isDLL != exe else {
            return result("Expected a 32-bit Windows \(exe ? "EXE" : "DLL") up to 32 MiB", true)
        }
        return result(nil, true, info)
    }

    static func scan(in root: URL) -> Self {
        let loader = inspect("VanillaFixes.exe", in: root, listed: false, exe: true)
        let patcher = inspect("VfPatcher.dll", in: root, listed: false)
        let list = try? CommunityMod.checkedList(root)
        let document = list ?? DllsTxt()
        var issues = ClientInspector.conflicts(in: document.activeEntries)
        if list == nil { issues.append("Cannot safely read dlls.txt. Check its encoding, size and path.") }
        // VanillaFixes v1.5.3 src/textfile.c checks '#' before trimming spaces.
        // Never allow its actual load paths to differ from the inspected entries.
        if document.hasBOM {
            issues.append("Save dlls.txt as UTF-8 without a BOM for VanillaFixes 1.5.3.")
        }
        if let index = document.lines.firstIndex(where: { line in
            !line.hasPrefix("#") && (line.contains(";") || line.contains("#") ||
                line.contains("\t") || (!line.isEmpty && line.allSatisfy(\.isWhitespace)))
        }) {
            issues.append("Check dlls.txt line \(index + 1). Use one path per line, no tabs, and start comments with # in column one.")
        }
        if loader.present || !document.activeEntries.isEmpty {
            for item in [loader, patcher] where item.version == nil {
                issues.append("\(item.path) requires the VanillaFixes 1.5.3 release (\(item.problem ?? "hash mismatch")).")
            }
        }
        var rows = [Row]()
        var seen = Set<String>()
        func add(_ entry: String, listed: Bool) {
            let key = CommunityMod.normalizedModName(entry)
            guard seen.insert(key).inserted else { return }
            let row = inspect(entry, in: root, listed: listed)
            rows.append(row)
            guard listed else { return }
            if let problem = row.problem { issues.append("\(row.path) — \(problem)") }
            if key == "vfpatcher" { issues.append("Remove VfPatcher.dll from dlls.txt. It is a loader component.") }
            if key == "vanillahelpers", row.version == nil {
                issues.append("Unrecognized VanillaHelpers build. Disable it for FEX.")
            }
        }
        for entry in document.activeEntries.prefix(128) { add(entry, listed: true) }
        if document.activeEntries.count > 128 { issues.append("dlls.txt exceeds 128 active entries.") }
        for line in document.lines.filter({ $0.hasPrefix(disabled) }).prefix(128) {
            add(String(line.dropFirst(disabled.count)), listed: false)
        }
        for name in catalog where !seen.contains(name.lowercased()) {
            let file = name + ".dll"
            let useSubfolder = !FileManager.default.fileExists(atPath: root.appending(path: file).path)
                && FileManager.default.fileExists(atPath: root.appending(path: "mods/" + file).path)
            add(useSubfolder ? "mods/" + file : file, listed: false)
        }
        return Self(loader: loader, patcher: patcher, rows: rows, issues: issues, document: document)
    }

    public func dependencyNotes(in root: URL, wine: URL) -> [String] {
        let folder = wine.appending(path: "lib/wine/i386-windows")
        guard SafeFileInfo(lstatAt: folder)?.isDirectory == true else { return [] }
        let installed = Set(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).map { $0.lowercased() })
        return rows.filter(\.listed).compactMap { row in
            guard let imports = row.imports else { return "\(row.path) · cannot inspect imports" }
            let missing = imports.filter { name in
                guard !installed.contains(name), !name.hasPrefix("api-ms-"), !name.hasPrefix("ext-ms-") else { return false }
                guard let url = try? SafeFS.containedURL(for: name, in: root) else { return true }
                return SafeFileInfo(lstatAt: url)?.isRegularFile != true
            }
            return missing.isEmpty ? nil : "\(row.path) · check dependencies: " + missing.joined(separator: ", ")
        }
    }

    func runtimeIssues(in wine: URL) -> [String] {
        guard rows.contains(where: { $0.listed && $0.id == "nampower" }) else { return [] }
        let folder = wine.appending(path: "lib/wine/i386-windows")
        return ["msvcp140", "vcruntime140", "ucrtbase", "apisetschema"].compactMap { name in
            let url = folder.appending(path: name + ".dll")
            return SafeFileInfo(lstatAt: url)?.isRegularFile == true ? nil :
                "Missing runtime component \(name).dll for nampower. Repair the runtime."
        }
    }

    /// The caller confirms the displayed row. Never rewrite a stale load list.
    public func toggle(_ row: Row, in root: URL) throws {
        guard rows.contains(row), try CommunityMod.checkedList(root) == document,
              !row.id.isEmpty else { throw CommunityError.unsafeList }
        var updated = document
        if row.listed {
            for i in updated.lines.indices where CommunityMod.normalizedModName(updated.lines[i]) == row.id {
                updated.lines[i] = Self.disabled + updated.lines[i]
            }
        } else {
            guard row.problem == nil, row.id != "vfpatcher",
                  row.id != "vanillahelpers" || row.version != nil,
                  Self.inspect(row.path, in: root, listed: false) == row else { throw CommunityError.integrity }
            if let i = updated.lines.firstIndex(where: {
                $0.hasPrefix(Self.disabled) &&
                CommunityMod.normalizedModName(String($0.dropFirst(Self.disabled.count))) == row.id
            }) {
                updated.lines[i].removeFirst(Self.disabled.count)
            } else {
                let last = updated.lines.firstIndex { CommunityMod.normalizedModName($0) == "lexara112" }
                updated.lines.insert(row.path, at: last ?? updated.lines.endIndex)
            }
            guard ClientInspector.conflicts(in: updated.activeEntries).isEmpty else { throw CommunityError.conflict }
        }
        guard updated.encode().count <= 1 << 20 else { throw CommunityError.unsafeList }
        let backup = try SafeFS.containedURL(for: ".tortoise/backups/mods/\(UUID().uuidString)-dlls.txt",
                                             in: root, allowStateDirectory: true)
        try FileManager.default.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
        try document.encode().write(to: backup, options: .withoutOverwriting)
        guard try CommunityMod.checkedList(root) == document else { throw CommunityError.unsafeList }
        try updated.save(to: root)
    }
}

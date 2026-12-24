import Foundation

/// An addon folder in `Interface/AddOns`.
public struct InstalledAddon: Sendable, Identifiable, Equatable {
    /// The folder name, which is also the name the game loads it by.
    public let folder: String
    public let title: String
    public let version: String?
    public let notes: String?
    public let author: String?
    /// The client version(s) it was written for (`11200` for 1.12; comma-separated if multiple).
    public let interface: String?
    /// The game only loads a folder that holds `<folder>.toc`.
    public let hasToc: Bool
    /// The `origin` remote, when the folder is a git checkout (and so can be updated).
    public let gitRemote: String?
    public let gitBranch: String?

    public var id: String { folder }

    /// Whether the launcher can look for a newer version and update it: a git checkout whose address
    /// is a non-blocked HTTPS URL.
    public var canUpdate: Bool {
        gitRemote.map { Addons.usableAddress($0, transports: Addons.https) != nil } ?? false
    }
}

/// How an addon's update went for what the player had changed in it.
public struct AddonUpdate: Sendable, Equatable {
    /// Files of the addon the player had edited: moved to Trash, in "<addon> (your edits)", before
    /// the update replaced them.
    public var edited: [String] = []
    /// The whole previous copy went to the Trash: there was no telling what was changed in it, or its
    /// `.git` may hold work of the player's own.
    public var previousCopyInTrash = false
    /// Path to a preserved backup when moving the old copy to Trash failed (never silently deleted).
    public var preservedBackupURL: URL?
}

/// An addon in a decoupled JSON catalog.
public struct CatalogAddon: Sendable, Identifiable, Equatable, Codable {
    public let name: String
    public let owner: String?
    public let git: String
    public let branch: String?
    /// The addon's `.toc` fields (Title, Version, Notes, Author…).
    public let toc: [String: String]
    public let description: String?
    public let lastUpdated: String?
    public let stars: Int?

    public var id: String { name.lowercased() }
    public var title: String { Addons.plainText(toc["Title"] ?? name) }
    public var notes: String? { (toc["Notes"].map(Addons.plainText)).flatMap { $0.isEmpty ? nil : $0 } ?? description.flatMap { $0.isEmpty ? nil : $0 } }
    public var version: String? { toc["Version"] }
    public var author: String? { toc["Author"].map(Addons.plainText) }
    public var updated: Date? { lastUpdated.flatMap { try? Date($0, strategy: .iso8601) } }

    public init(
        name: String,
        owner: String? = nil,
        git: String,
        branch: String? = nil,
        toc: [String: String] = [:],
        description: String? = nil,
        lastUpdated: String? = nil,
        stars: Int? = nil
    ) {
        self.name = name
        self.owner = owner
        self.git = git
        self.branch = branch
        self.toc = toc
        self.description = description
        self.lastUpdated = lastUpdated
        self.stars = stars
    }

    enum CodingKeys: String, CodingKey { case name, owner, git, branch, toc, description, lastUpdated, stars }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        owner = try? c.decode(String.self, forKey: .owner)
        git = try c.decode(String.self, forKey: .git)
        branch = try? c.decode(String.self, forKey: .branch)
        toc = ((try? c.decode([String: LooseText].self, forKey: .toc)) ?? [:]).mapValues(\.text)
        description = try? c.decode(String.self, forKey: .description)
        lastUpdated = try? c.decode(String.self, forKey: .lastUpdated)
        stars = try? c.decode(Int.self, forKey: .stars)
    }

    private struct LooseText: Decodable {
        let text: String
        init(from decoder: any Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let s = try? c.decode(String.self) { text = s }
            else if let i = try? c.decode(Int.self) { text = String(i) }
            else if let d = try? c.decode(Double.self) { text = String(d) }
            else if let b = try? c.decode(Bool.self) { text = String(b) }
            else { text = "" }
        }
    }
}

public enum AddonError: Error, Equatable, LocalizedError {
    case gitUnavailable
    case git(String, output: String)
    case noToc
    case unsafeName(String)
    case notAGitCheckout(String)
    case unsupportedAddress(String)
    case unusableBranch(String)
    case catalogUnavailable(String)
    case invalidRepositoryConfig(String)

    public var errorDescription: String? {
        switch self {
        case .gitUnavailable:
            "Installing addons needs git from Apple's command line tools. Install them with: xcode-select --install"
        case .git(let what, let output):
            "\(what) failed: \(output.trimmingCharacters(in: .whitespacesAndNewlines).suffix(300))"
        case .noToc:
            "That repository has no .toc file at its top level, so it isn't an addon the game can load."
        case .unsafeName(let name):
            "\(name) isn't a usable addon folder name."
        case .notAGitCheckout(let name):
            "\(name) wasn't installed from git, so it can't be updated here."
        case .unsupportedAddress(let address):
            "\(address) isn't an allowed https address. The launcher downloads addons over https only."
        case .unusableBranch(let branch):
            "\(branch) isn't a branch name the launcher can use."
        case .catalogUnavailable(let why):
            "The addon catalog couldn't be loaded: \(why)"
        case .invalidRepositoryConfig(let why):
            "Invalid addon repository configuration: \(why)"
        }
    }
}

/// Decoupled addon catalog provider protocol (`P4-03`).
public protocol AddonCatalogProvider: Sendable {
    var id: String { get }
    var displayName: String { get }
    func fetchCatalog(session: URLSession) async throws -> [CatalogAddon]
}

public extension AddonCatalogProvider {
    func fetchCatalog() async throws -> [CatalogAddon] {
        let session = URLSession(configuration: .tortoiseDefault, delegate: HTTPSRedirectGuard(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await fetchCatalog(session: session)
    }
}

/// A user-configured addon catalog repository (HTTPS JSON or explicit user-selected local `file://` JSON).
public struct AddonRepositoryConfig: Sendable, Codable, Identifiable, Equatable, AddonCatalogProvider {
    public enum Kind: String, Sendable, Codable, Equatable {
        case httpsJSON
        case localJSON
    }

    public let id: String
    public var name: String
    public var url: URL
    public var isEnabled: Bool
    public var kind: Kind

    public var displayName: String { name }

    public init(
        id: String = UUID().uuidString,
        name: String,
        url: URL,
        isEnabled: Bool = true,
        kind: Kind? = nil
    ) throws {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw AddonError.invalidRepositoryConfig("Repository name cannot be empty.")
        }
        let resolvedKind = kind ?? (url.isFileURL ? .localJSON : .httpsJSON)
        try Self.validate(url: url, kind: resolvedKind)
        self.id = id
        self.name = trimmedName
        self.url = url
        self.isEnabled = isEnabled
        self.kind = resolvedKind
    }

    public static func validate(url: URL, kind: Kind) throws {
        let raw = url.absoluteString
        if FavoriteAddon.hasControlCharacters(raw) {
            throw AddonError.invalidRepositoryConfig("URL contains control characters.")
        }
        if url.user != nil || url.password != nil || FavoriteAddon.hasEmbeddedAuthorityCredentials(raw) {
            throw AddonError.invalidRepositoryConfig("Embedded credentials are not allowed in repository URLs.")
        }
        switch kind {
        case .httpsJSON:
            guard OctoIsolation.isAllowedHTTPSDownload(url) else {
                throw AddonError.unsupportedAddress(raw)
            }
        case .localJSON:
            guard url.isFileURL else {
                throw AddonError.invalidRepositoryConfig("Local catalog must use a file:// URL.")
            }
        }
    }

    public func fetchCatalog(session: URLSession) async throws -> [CatalogAddon] {
        try Self.validate(url: url, kind: kind)
        switch kind {
        case .localJSON:
            let resolved = url.standardizedFileURL
            guard let info = SafeFileInfo(lstatAt: resolved), info.isRegularFile, info.size >= 0, info.size <= (16 << 20) else {
                throw AddonError.catalogUnavailable("local catalog file is missing, a symlink, or exceeds 16 MiB")
            }
            let data = try Data(contentsOf: resolved)
            return try JSONDecoder().decode([CatalogAddon].self, from: data)
        case .httpsJSON:
            var request = URLRequest(url: url, timeoutInterval: 30)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue(LauncherIdentity.userAgent, forHTTPHeaderField: "User-Agent")
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                throw AddonError.catalogUnavailable("HTTP \(code)")
            }
            return try JSONDecoder().decode([CatalogAddon].self, from: data)
        }
    }
}

/// Result of fetching all enabled addon catalogs with per-catalog error isolation.
public struct AddonCatalogFetchResult: Sendable, Equatable {
    public let addons: [CatalogAddon]
    public let errorsByRepoID: [String: String]

    public init(addons: [CatalogAddon], errorsByRepoID: [String: String]) {
        self.addons = addons
        self.errorsByRepoID = errorsByRepoID
    }
}

/// Persists custom addon repositories at `LauncherPaths.addonReposFile` (`addon-repos.json`) and fetches them
/// with per-catalog error isolation. Default repository list is empty (zero OctoWoW defaults).
public struct AddonRepositoryStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL = LauncherPaths().addonReposFile) {
        self.fileURL = fileURL
    }

    public func load() throws -> [AddonRepositoryConfig] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path(percentEncoded: false)) else { return [] }
        guard let info = SafeFileInfo(lstatAt: fileURL), info.isRegularFile, info.size >= 0, info.size <= (4 << 20) else {
            throw AddonError.invalidRepositoryConfig("addon-repos.json is not a readable regular file.")
        }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode([AddonRepositoryConfig].self, from: data)
    }

    public func save(_ configs: [AddonRepositoryConfig]) throws {
        for config in configs {
            try AddonRepositoryConfig.validate(url: config.url, kind: config.kind)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(configs)
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = dir.appending(path: ".\(fileURL.lastPathComponent).tmp-\(UUID().uuidString)", directoryHint: .notDirectory)
        try data.write(to: tmp, options: .atomic)
        do {
            try SafeFS.atomicReplace(from: tmp, to: fileURL)
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            throw error
        }
    }

    public func add(_ config: AddonRepositoryConfig) throws {
        try AddonRepositoryConfig.validate(url: config.url, kind: config.kind)
        var current = try load()
        current.removeAll { $0.id == config.id }
        current.append(config)
        try save(current)
    }

    public func setEnabled(id: String, isEnabled: Bool) throws {
        var current = try load()
        guard let idx = current.firstIndex(where: { $0.id == id }) else { return }
        current[idx].isEnabled = isEnabled
        try save(current)
    }

    public func remove(id: String) throws {
        var current = try load()
        current.removeAll { $0.id == id }
        try save(current)
    }

    /// Fetches all enabled catalogs, isolating failures per repository so one failing feed never blocks others.
    public func fetchAllCatalogs(
        from configs: [AddonRepositoryConfig]? = nil,
        session: URLSession? = nil
    ) async -> AddonCatalogFetchResult {
        let resolvedConfigs: [AddonRepositoryConfig]
        if let configs {
            resolvedConfigs = configs
        } else {
            resolvedConfigs = (try? load()) ?? []
        }

        let enabled = resolvedConfigs.filter(\.isEnabled)
        let ownsSession = session == nil
        let activeSession = session ?? URLSession(configuration: .tortoiseDefault, delegate: HTTPSRedirectGuard(), delegateQueue: nil)
        defer { if ownsSession { activeSession.finishTasksAndInvalidate() } }

        var allAddons: [CatalogAddon] = []
        var errors: [String: String] = [:]
        var seenIDs = Set<String>()

        for config in enabled {
            do {
                let fetched = try await config.fetchCatalog(session: activeSession)
                for addon in fetched {
                    let key = addon.git.isEmpty ? addon.id : FavoriteAddon.repositoryKey(addon.git) + "|" + addon.id
                    if seenIDs.insert(key).inserted {
                        allAddons.append(addon)
                    }
                }
            } catch {
                errors[config.id] = error.localizedDescription
            }
        }
        return AddonCatalogFetchResult(addons: allAddons, errorsByRepoID: errors)
    }
}

/// Installs, updates and removes addons with git, the way addon authors publish them.
public enum Addons {
    /// Maximum `.toc` size read per addon (256 KiB).
    public static let maxTocBytes: Int64 = 256 * 1024
    static let git = URL(filePath: "/usr/bin/git")

    static func directory(in clientRoot: URL) -> URL {
        clientRoot.appending(path: "Interface/AddOns", directoryHint: .isDirectory)
    }

    static func incomingDirectory(in clientRoot: URL) -> URL {
        clientRoot
            .appending(path: LauncherIdentity.clientStateFolderName, directoryHint: .isDirectory)
            .appending(path: "incoming", directoryHint: .isDirectory)
    }

    static func backupsDirectory(in clientRoot: URL) -> URL {
        clientRoot
            .appending(path: LauncherIdentity.clientStateFolderName, directoryHint: .isDirectory)
            .appending(path: "backups", directoryHint: .isDirectory)
    }

    /// `/usr/bin/git` is a stub until Xcode or its command line tools are installed.
    public static func gitAvailable() async -> Bool {
        guard let result = try? await ToolRunner.run(URL(filePath: "/usr/bin/xcode-select"), ["-p"], timeout: .seconds(10)),
              result.succeeded
        else { return false }
        let developer = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return FileManager.default.isExecutableFile(atPath: developer + "/usr/bin/git")
    }

    // MARK: - Canonical Repository Matching

    public static func matchesRepository(_ lhs: String, _ rhs: String, hostAliases: [String: String] = [:]) -> Bool {
        FavoriteAddon.repositoryKey(lhs, hostAliases: hostAliases) == FavoriteAddon.repositoryKey(rhs, hostAliases: hostAliases)
    }

    public static func findCatalogMatch(
        for installed: InstalledAddon,
        in catalog: [CatalogAddon],
        hostAliases: [String: String] = [:]
    ) -> CatalogAddon? {
        if let remote = installed.gitRemote {
            if let byRepo = catalog.first(where: { matchesRepository($0.git, remote, hostAliases: hostAliases) }) {
                return byRepo
            }
        }
        return catalog.first(where: { $0.name.caseInsensitiveCompare(installed.folder) == .orderedSame })
    }

    // MARK: - Installed

    /// The folders in `Interface/AddOns`, minus Blizzard's own, sorted by title.
    public static func installed(in clientRoot: URL) -> [InstalledAddon] {
        guard let base = try? SafeFS.containedURL(for: "Interface/AddOns", in: clientRoot) else { return [] }
        let entries = (try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? []
        return entries.compactMap { entry -> InstalledAddon? in
            let name = entry.lastPathComponent
            guard SafeFileInfo(lstatAt: entry)?.isDirectory == true,
                  !name.hasPrefix("."),
                  !name.lowercased().hasPrefix("blizzard_")
            else { return nil }
            let toc = tocFields(at: entry.appending(path: "\(name).toc", directoryHint: .notDirectory))
            let git = GitCheckout(at: entry)
            return InstalledAddon(
                folder: name,
                title: toc?["Title"].map(plainText).flatMap { $0.isEmpty ? nil : $0 } ?? name,
                version: toc?["Version"],
                notes: toc?["Notes"].map(plainText),
                author: toc?["Author"].map(plainText),
                interface: toc?["Interface"],
                hasToc: toc != nil,
                gitRemote: git?.remote,
                gitBranch: git?.branch
            )
        }
        .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    /// `## Key: Value` lines of a regular `.toc` file (`<= 256 KiB`); nil when missing, a symlink, or oversized.
    /// Repeated `## Interface:` headers are joined with `", "` for multi-interface compatibility parsing.
    public static func tocFields(at url: URL) -> [String: String]? {
        guard let info = SafeFileInfo(lstatAt: url),
              info.isRegularFile,
              info.size >= 0,
              info.size <= maxTocBytes,
              let data = try? Data(contentsOf: url)
        else { return nil }
        var fields: [String: String] = [:]
        for line in String(decoding: data, as: UTF8.self).components(separatedBy: .newlines) {
            var text = line.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
            guard text.hasPrefix("##"), let colon = text.firstIndex(of: ":") else { continue }
            let key = text[text.index(text.startIndex, offsetBy: 2)..<colon].trimmingCharacters(in: .whitespaces)
            let value = text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            if key.caseInsensitiveCompare("Interface") == .orderedSame {
                if let existing = fields["Interface"], !existing.isEmpty, !value.isEmpty {
                    fields["Interface"] = "\(existing), \(value)"
                } else if fields["Interface"] == nil {
                    fields["Interface"] = value
                }
            } else if fields[key] == nil {
                fields[key] = value
            }
        }
        return fields
    }

    /// Removes WoW's color codes (`|cffRRGGBB…|r`) from a title.
    public static func plainText(_ text: String) -> String {
        text.replacing(/\|c[0-9A-Fa-f]{8}/, with: "").replacingOccurrences(of: "|r", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Install, update, remove

    public static let https: Set<String> = ["https"]

    /// Validates a repository URL for git operations: allowed transport, non-empty host,
    /// no leading `-`, no control characters, no embedded credentials, and not blocked by `OctoIsolation`.
    public static func usableAddress(_ address: String, transports: Set<String> = https) -> String? {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.hasPrefix("-"),
              text.unicodeScalars.allSatisfy({ $0.value > 0x20 && $0.value != 0x7F }),
              !FavoriteAddon.hasEmbeddedAuthorityCredentials(text),
              let url = URL(string: text),
              url.user == nil,
              url.password == nil,
              let scheme = url.scheme?.lowercased(),
              transports.contains(scheme)
        else { return nil }
        if scheme == "file" { return text }
        guard let host = url.host(), !host.isEmpty, !OctoIsolation.isBlockedGameURL(url) else { return nil }
        return text
    }

    /// Clones `url` into `.tortoise/incoming`, then moves it to `Interface/AddOns/<name>`, where
    /// `<name>` comes from the repository's `.toc`. An addon already there goes to the Trash.
    @discardableResult
    public static func install(
        gitURL url: String,
        branch: String? = nil,
        name hint: String? = nil,
        in clientRoot: URL,
        trash: @Sendable (URL) throws -> Void = SafeFS.moveToTrash
    ) async throws -> String {
        try await install(gitURL: url, branch: branch, name: hint, in: clientRoot, trash: trash, transports: https)
    }

    @discardableResult
    static func install(
        gitURL url: String,
        branch: String? = nil,
        name hint: String? = nil,
        in clientRoot: URL,
        trash: @Sendable (URL) throws -> Void = SafeFS.moveToTrash,
        transports: Set<String>
    ) async throws -> String {
        guard let address = usableAddress(url, transports: transports) else { throw AddonError.unsupportedAddress(url) }
        let branch = branch.flatMap { $0.isEmpty ? nil : $0 }
        if let branch, !GitCheckout.isUsableBranch(branch) { throw AddonError.unusableBranch(branch) }

        let incoming = try SafeFS.containedURL(for: ".tortoise/incoming", in: clientRoot, allowStateDirectory: true)
        let staging = incoming.appending(path: "addon-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        try await clone(address, branch: branch, into: staging)

        let tocs = ((try? FileManager.default.contentsOfDirectory(atPath: staging.path(percentEncoded: false))) ?? [])
            .filter { $0.lowercased().hasSuffix(".toc") }
            .map { String($0.dropLast(4)) }
        let repository = ((address as NSString).lastPathComponent as NSString).deletingPathExtension
        let name = tocs.first { $0.caseInsensitiveCompare(hint ?? "") == .orderedSame }
            ?? (tocs.count == 1 ? tocs[0] : tocs.first { $0.caseInsensitiveCompare(repository) == .orderedSame })
        guard let name else { throw AddonError.noToc }
        guard SafeFS.isSafeComponent(name), !name.hasPrefix(".") else { throw AddonError.unsafeName(name) }

        let addonsDir = try SafeFS.containedURL(for: "Interface/AddOns", in: clientRoot)
        try FileManager.default.createDirectory(at: addonsDir, withIntermediateDirectories: true)
        let destination = try SafeFS.containedURL(for: "Interface/AddOns/\(name)", in: clientRoot)
        guard SafeFileInfo(lstatAt: destination) == nil else { throw CommunityError.occupied }
        guard tocFields(at: staging.appending(path: "\(name).toc")) != nil else { throw AddonError.noToc }
        try FileManager.default.moveItem(at: staging, to: destination)
        return name
    }

    @discardableResult
    public static func install(
        _ addon: CatalogAddon,
        in clientRoot: URL,
        trash: @Sendable (URL) throws -> Void = SafeFS.moveToTrash
    ) async throws -> String {
        try await install(gitURL: addon.git, branch: addon.branch, name: addon.name, in: clientRoot, trash: trash)
    }

    /// Asks the addon's repository for its branch's newest commit without running git in the addon's folder.
    public static func hasUpdate(_ addon: InstalledAddon, in clientRoot: URL) async throws -> Bool {
        try await hasUpdate(addon, in: clientRoot, transports: https)
    }

    static func hasUpdate(_ addon: InstalledAddon, in clientRoot: URL, transports: Set<String>) async throws -> Bool {
        let installed = try installedCopy(of: addon, in: clientRoot, transports: transports)
        let ref = installed.checkout.branch.map { "refs/heads/\($0)" } ?? "HEAD"
        let answer = try await runGit(
            ["ls-remote", "--quiet", "--", installed.address, ref],
            "Checking for an update",
            timeout: .seconds(120)
        )
        guard let newest = answer.split(whereSeparator: \.isWhitespace).first.map(String.init),
              GitCheckout.isCommit(newest)
        else {
            throw AddonError.git(
                "Checking for an update",
                output: "the repository has no \(installed.checkout.branch ?? "default branch")"
            )
        }
        return newest.lowercased() != installed.checkout.commit
    }

    /// Updates `addon` with a fresh clone while preserving player-added files and trashing edited/old copies.
    /// Uses symlink-safe copy checks and preserves the old copy if swap or Trash fails.
    @discardableResult
    public static func update(
        _ addon: InstalledAddon,
        in clientRoot: URL,
        trash: @Sendable (URL) throws -> Void = SafeFS.moveToTrash
    ) async throws -> AddonUpdate {
        try await update(addon, in: clientRoot, trash: trash, transports: https)
    }

    @discardableResult
    static func update(
        _ addon: InstalledAddon,
        in clientRoot: URL,
        trash: @Sendable (URL) throws -> Void = SafeFS.moveToTrash,
        transports: Set<String>
    ) async throws -> AddonUpdate {
        let fileManager = FileManager.default
        let installed = try installedCopy(of: addon, in: clientRoot, transports: transports)
        let old = installed.folder
        let incoming = try SafeFS.containedURL(for: ".tortoise/incoming", in: clientRoot, allowStateDirectory: true)
        let work = incoming.appending(path: "addon-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: work, withIntermediateDirectories: true)
        var preserveWork = false
        defer { if !preserveWork { try? fileManager.removeItem(at: work) } }

        let fresh = work.appending(path: "new", directoryHint: .isDirectory)
        try await clone(installed.address, branch: installed.checkout.branch, into: fresh)

        guard tocFields(at: fresh.appending(path: "\(addon.folder).toc")) != nil else { throw AddonError.noToc }
        var result = AddonUpdate()
        let changes = LocalChanges(of: old)
        var kept = changes?.edited ?? []
        let added = changes?.added ?? LocalChanges.files(in: old).map(\.path).sorted()

        for path in added {
            let sourceFile = try SafeFS.containedURL(for: path, in: old, allowStateDirectory: false)
            guard SafeFileInfo(lstatAt: sourceFile)?.isRegularFile == true else { continue }
            let target = try SafeFS.containedURL(for: path, in: fresh, allowStateDirectory: false)
            if fileManager.fileExists(atPath: target.path(percentEncoded: false)) || SafeFileInfo(lstatAt: target)?.isSymlink == true {
                if changes != nil,
                   !fileManager.contentsEqual(atPath: sourceFile.path(percentEncoded: false), andPath: target.path(percentEncoded: false)) {
                    kept.append(path)
                }
                continue
            }
            try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fileManager.copyItem(at: sourceFile, to: target)
        }

        if !kept.isEmpty {
            let copies = incoming.appending(path: "\(SafeFS.stagingKey(for: addon.folder))-\(addon.folder) (your edits)", directoryHint: .isDirectory)
            try? fileManager.removeItem(at: copies)
            for path in kept {
                let sourceFile = try SafeFS.containedURL(for: path, in: old, allowStateDirectory: false)
                guard SafeFileInfo(lstatAt: sourceFile)?.isRegularFile == true else { continue }
                let target = try SafeFS.containedURL(for: path, in: copies, allowStateDirectory: false)
                try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fileManager.copyItem(at: sourceFile, to: target)
            }
            try trash(copies)
            result.edited = kept.sorted()
        }

        let aside = work.appending(path: "old/\(addon.folder)", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: aside.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileManager.moveItem(at: old, to: aside)
        do {
            try fileManager.moveItem(at: fresh, to: old)
        } catch {
            do { try fileManager.moveItem(at: aside, to: old) }
            catch {
                preserveWork = true
                throw AddonError.git("Restoring addon", output: "Previous copy remains at " + aside.displayPath)
            }
            throw error
        }

        if changes == nil || !installed.checkout.isPlainShallowCopy {
            do {
                try trash(aside)
                result.previousCopyInTrash = true
            } catch {
                // Rollback safety: preserve old copy instead of letting `defer` delete it.
                preserveWork = true
                result.preservedBackupURL = aside
                let backups = try SafeFS.containedURL(for: ".tortoise/backups", in: clientRoot, allowStateDirectory: true)
                try? fileManager.createDirectory(at: backups, withIntermediateDirectories: true)
                let preserved = backups.appending(path: "\(addon.folder)-\(UUID().uuidString)", directoryHint: .isDirectory)
                if (try? fileManager.moveItem(at: aside, to: preserved)) != nil {
                    preserveWork = false
                    result.preservedBackupURL = preserved
                }
            }
        }
        return result
    }

    /// Moves the addon folder to the Trash, and with `settings` its saved settings too.
    @discardableResult
    public static func remove(
        _ addon: InstalledAddon,
        in clientRoot: URL,
        settings: Bool = false,
        trash: @Sendable (URL) throws -> Void = SafeFS.moveToTrash
    ) throws -> [URL] {
        guard SafeFS.isSafeComponent(addon.folder) else { throw AddonError.unsafeName(addon.folder) }
        let addonURL = try SafeFS.containedURL(for: "Interface/AddOns/\(addon.folder)", in: clientRoot)
        try trash(addonURL)
        var trashed = [addonURL]
        if settings {
            for path in savedSettings(of: addon, in: clientRoot) {
                let settingURL = try SafeFS.containedURL(for: path, in: clientRoot)
                try trash(settingURL)
                trashed.append(settingURL)
            }
        }
        return trashed
    }

    /// The addon's saved settings paths relative to `clientRoot`.
    public static func savedSettings(of addon: InstalledAddon, in clientRoot: URL) -> [String] {
        let names: Set = ["\(addon.folder).lua".lowercased(), "\(addon.folder).lua.bak".lowercased()]
        func entries(_ path: String) -> [String] {
            guard let url = try? SafeFS.containedURL(for: path, in: clientRoot) else { return [] }
            return ((try? FileManager.default.contentsOfDirectory(atPath: url.path(percentEncoded: false))) ?? []).sorted()
        }
        func isDirectory(_ path: String) -> Bool {
            guard let url = try? SafeFS.containedURL(for: path, in: clientRoot) else { return false }
            return SafeFileInfo(lstatAt: url)?.isDirectory == true
        }
        func settings(in path: String) -> [String] {
            entries(path).filter { names.contains($0.lowercased()) }.map { "\(path)/\($0)" }
        }
        var found: [String] = []
        for account in entries("WTF/Account") where isDirectory("WTF/Account/\(account)") {
            let accountPath = "WTF/Account/\(account)"
            found += settings(in: "\(accountPath)/SavedVariables")
            for realm in entries(accountPath) where realm != "SavedVariables" && isDirectory("\(accountPath)/\(realm)") {
                for character in entries("\(accountPath)/\(realm)") where isDirectory("\(accountPath)/\(realm)/\(character)") {
                    found += settings(in: "\(accountPath)/\(realm)/\(character)/SavedVariables")
                }
            }
        }
        return found
    }

    private static func installedCopy(
        of addon: InstalledAddon,
        in clientRoot: URL,
        transports: Set<String>
    ) throws -> (folder: URL, checkout: GitCheckout, address: String) {
        guard SafeFS.isSafeComponent(addon.folder) else { throw AddonError.notAGitCheckout(addon.title) }
        let installed = try SafeFS.containedURL(for: "Interface/AddOns/\(addon.folder)", in: clientRoot)
        guard let checkout = GitCheckout(at: installed) else { throw AddonError.notAGitCheckout(addon.title) }
        guard let address = usableAddress(checkout.remote, transports: transports) else {
            throw AddonError.unsupportedAddress(checkout.remote)
        }
        return (installed, checkout, address)
    }

    private static func clone(_ address: String, branch: String?, into folder: URL) async throws {
        var arguments = ["clone", "--depth", "1", "--quiet"]
        if let branch { arguments += ["--branch", branch] }
        arguments += ["--", address, folder.path(percentEncoded: false)]
        try await runGit(arguments, "Downloading the addon", timeout: .seconds(300))
        try validateCheckout(at: folder)
    }

    private static func validateCheckout(at folder: URL) throws {
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { throw AddonError.noToc }
        for case let file as URL in files {
            if SafeFileInfo(lstatAt: file)?.isSymlink == true { throw SafeFSError.symlinkDetected(file.lastPathComponent) }
        }
    }

    /// Runs git with stripped `GIT_*` environment, non-interactive prompts, and `cwd = /`.
    @discardableResult
    static func runGit(_ arguments: [String], _ what: String, timeout: Duration = .seconds(60)) async throws -> String {
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment["GIT_ASKPASS"] = "/usr/bin/false"
        environment["SSH_ASKPASS"] = "/usr/bin/false"
        guard FileManager.default.isExecutableFile(atPath: git.path(percentEncoded: false)) else { throw AddonError.gitUnavailable }
        let result = try await ToolRunner.run(git, arguments, environment: environment, currentDirectory: URL(filePath: "/"), timeout: timeout)
        guard result.succeeded else {
            throw AddonError.git(what, output: result.timedOut ? "it took too long" : result.output)
        }
        return result.output
    }
}

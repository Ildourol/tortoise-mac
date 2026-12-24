import Foundation

/// An addon kept in Favorites: one from a catalog, an installed one, or one added by its git URL.
/// It needn't be installed.
public struct FavoriteAddon: Sendable, Codable, Identifiable, Equatable {
    /// The repository it installs from; nil for an addon that was installed by hand.
    public let git: String?
    /// Validated branch name (checked via `GitCheckout.isUsableBranch`); nil when omitted or invalid.
    public let branch: String?
    /// Its folder in `Interface/AddOns`; nil for one added by its git URL,
    /// whose folder comes from its `.toc` when it's installed.
    public let folder: String?
    /// Its title when it was added, shown when it's neither installed nor in a catalog.
    public let title: String

    public init(git: String?, branch: String?, folder: String?, title: String) {
        self.git = Self.nonEmpty(git)
        let normalizedBranch = Self.nonEmpty(branch)
        if let normalizedBranch, GitCheckout.isUsableBranch(normalizedBranch) {
            self.branch = normalizedBranch
        } else {
            self.branch = nil
        }
        self.folder = Self.nonEmpty(folder)
        self.title = title
    }

    public init(_ entry: CatalogAddon) {
        self.init(git: entry.git, branch: entry.branch, folder: entry.name, title: entry.title)
    }

    public init(_ addon: InstalledAddon) {
        self.init(git: addon.gitRemote, branch: addon.gitBranch, folder: addon.folder, title: addon.title)
    }

    /// One added by a git URL typed in: an HTTPS address of a repository without embedded credentials
    /// or control characters. Rejects invalid branch names if provided.
    public init?(gitURL: String, branch: String? = nil) {
        let text = gitURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !Self.hasControlCharacters(text),
              text.lowercased().hasPrefix("https://"),
              let url = URL(string: text),
              url.user == nil,
              url.password == nil,
              !Self.hasEmbeddedAuthorityCredentials(text),
              let host = url.host(), !host.isEmpty,
              !url.path(percentEncoded: false).split(separator: "/").isEmpty,
              let name = Self.repositoryName(text)
        else { return nil }

        if let rawBranch = Self.nonEmpty(branch), !GitCheckout.isUsableBranch(rawBranch) {
            return nil
        }
        self.init(git: text, branch: branch, folder: nil, title: name)
    }

    /// The favorites saved as JSON (what `JSONEncoder` makes of `[FavoriteAddon]`). One that can't
    /// be read is left out, and the others still load.
    public static func list(from data: Data) -> [FavoriteAddon] {
        struct Saved: Decodable {
            let favorite: FavoriteAddon?
            init(from decoder: any Decoder) throws { favorite = try? FavoriteAddon(from: decoder) }
        }
        return ((try? JSONDecoder().decode([Saved].self, from: data)) ?? []).compactMap(\.favorite)
    }

    /// Its repository (see `repositoryKey`), else its folder.
    public var id: String { git.map { Self.repositoryKey($0) } ?? "folder:" + (folder ?? title).lowercased() }

    /// Whether it's the addon with that repository and folder: the same repository when both are
    /// known, otherwise the same folder.
    public func isSame(git other: String?, folder otherFolder: String?, hostAliases: [String: String] = [:]) -> Bool {
        if let git, let other {
            return Self.repositoryKey(git, hostAliases: hostAliases) == Self.repositoryKey(other, hostAliases: hostAliases)
        }
        if let folder, let otherFolder { return folder.caseInsensitiveCompare(otherFolder) == .orderedSame }
        return false
    }

    public func isSame(as entry: CatalogAddon, hostAliases: [String: String] = [:]) -> Bool {
        isSame(git: entry.git, folder: entry.name, hostAliases: hostAliases)
    }

    public func isSame(as addon: InstalledAddon, hostAliases: [String: String] = [:]) -> Bool {
        isSame(git: addon.gitRemote, folder: addon.folder, hostAliases: hostAliases)
    }

    /// Whether the installed addon is this one, or sits in its folder (where installing this one
    /// would replace it).
    public func isInstalled(as addon: InstalledAddon, hostAliases: [String: String] = [:]) -> Bool {
        if let folder, folder.caseInsensitiveCompare(addon.folder) == .orderedSame { return true }
        guard let git, let remote = addon.gitRemote else { return false }
        return Self.repositoryKey(git, hostAliases: hostAliases) == Self.repositoryKey(remote, hostAliases: hostAliases)
    }

    /// A git URL normalized as host and path, the same for every way of writing one repository:
    /// `https://github.com/Owner/Addon.git`, `github.com/owner/addon/`, `git@github.com:owner/addon`.
    /// Optional `hostAliases` maps `[aliasHost: canonicalHost]` without any hardcoded OctoWoW defaults.
    public static func repositoryKey(_ git: String, hostAliases: [String: String] = [:]) -> String {
        var text = git.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let scheme = text.range(of: "://") {
            text = String(text[scheme.upperBound...])
        } else if let colon = text.firstIndex(of: ":"), !text[..<colon].contains("/") {
            text = String(text[..<colon]) + "/" + String(text[text.index(after: colon)...]) // [user@]host:path
        }
        if let at = text.firstIndex(of: "@"), !text[..<at].contains("/") {
            text = String(text[text.index(after: at)...])
        }
        while text.hasSuffix("/") { text.removeLast() }
        if text.hasSuffix(".git") { text.removeLast(4) }
        if text.hasPrefix("www.") { text.removeFirst(4) }

        if !hostAliases.isEmpty {
            let normalizedAliases = Dictionary(
                uniqueKeysWithValues: hostAliases.map { ($0.key.lowercased(), $0.value.lowercased()) }
            )
            if let slash = text.firstIndex(of: "/") {
                let host = String(text[..<slash])
                if let canonical = normalizedAliases[host] {
                    text = canonical + String(text[slash...])
                }
            } else if let canonical = normalizedAliases[text] {
                text = canonical
            }
        }
        return text
    }

    /// The last part of a git URL's path, without `.git`.
    static func repositoryName(_ git: String) -> String? {
        var name = git.trimmingCharacters(in: .whitespacesAndNewlines)
            .split { $0 == "/" || $0 == ":" }.last.map(String.init) ?? ""
        if name.lowercased().hasSuffix(".git") { name.removeLast(4) }
        return name.isEmpty ? nil : name
    }

    static func hasControlCharacters(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
    }

    static func hasEmbeddedAuthorityCredentials(_ text: String) -> Bool {
        guard let schemeEnd = text.range(of: "://")?.upperBound else { return false }
        let rest = text[schemeEnd...]
        let authority = rest.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        return authority.contains("@")
    }

    enum CodingKeys: String, CodingKey { case git, branch, folder, title }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawGit = Self.nonEmpty(try? c.decodeIfPresent(String.self, forKey: .git))
        let safeGit: String?
        if let rawGit,
           !rawGit.hasPrefix("-"),
           !Self.hasControlCharacters(rawGit),
           !Self.hasEmbeddedAuthorityCredentials(rawGit),
           rawGit.lowercased().hasPrefix("https://"),
           let url = URL(string: rawGit),
           url.scheme?.lowercased() == "https",
           url.user == nil,
           url.password == nil,
           let host = url.host(), !host.isEmpty,
           !OctoIsolation.isBlockedGameURL(url) {
            safeGit = rawGit
        } else {
            safeGit = nil
        }

        let folder = Self.nonEmpty(try? c.decodeIfPresent(String.self, forKey: .folder))
        guard safeGit != nil || folder != nil else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "No repository or folder"))
        }
        let title = Self.nonEmpty(try? c.decodeIfPresent(String.self, forKey: .title))
        self.init(
            git: safeGit,
            branch: try? c.decodeIfPresent(String.self, forKey: .branch),
            folder: folder,
            title: title ?? folder ?? safeGit.flatMap(Self.repositoryName) ?? "Addon"
        )
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}

extension Array where Element == FavoriteAddon {
    /// Whether the addon is in Favorites (see `FavoriteAddon.isSame`).
    public func includes(_ addon: FavoriteAddon, hostAliases: [String: String] = [:]) -> Bool {
        contains { $0.isSame(git: addon.git, folder: addon.folder, hostAliases: hostAliases) }
    }

    /// Adds the addon, or, when it's in already, takes out every favorite that's it.
    public mutating func toggle(_ addon: FavoriteAddon, hostAliases: [String: String] = [:]) {
        if includes(addon, hostAliases: hostAliases) {
            removeAll { $0.isSame(git: addon.git, folder: addon.folder, hostAliases: hostAliases) }
        } else {
            append(addon)
        }
    }
}

import Foundation

/// Where an addon's repository lives, from its git URL (decoupled from OctoWoW).
public enum AddonRepository: Sendable, Equatable {
    case github(owner: String, name: String)
    case gitlab(host: String, path: String)
    case codeberg(owner: String, name: String)
    case other(URL)

    public init?(git: String) {
        let trimmed = git.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let host = url.host()?.lowercased(),
              !host.isEmpty
        else { return nil }
        var parts = url.path(percentEncoded: false).split(separator: "/").map(String.init)
        if let last = parts.last, last.lowercased().hasSuffix(".git") {
            parts[parts.count - 1] = String(last.dropLast(4))
        }
        parts = parts.filter { !$0.isEmpty }
        if host == "github.com", parts.count >= 2 {
            self = .github(owner: parts[0], name: parts[1])
        } else if host == "gitlab.com", parts.count >= 2 {
            self = .gitlab(host: host, path: parts.joined(separator: "/"))
        } else if host == "codeberg.org", parts.count >= 2 {
            self = .codeberg(owner: parts[0], name: parts[1])
        } else {
            self = .other(url)
        }
    }

    /// The repository's web page.
    public var page: URL? {
        switch self {
        case .github(let owner, let name): URL(string: "https://github.com/\(owner)/\(name)")
        case .gitlab(let host, let path): URL(string: "https://\(host)/\(path)")
        case .codeberg(let owner, let name): URL(string: "https://codeberg.org/\(owner)/\(name)")
        case .other(let url): url.pathExtension.lowercased() == "git" ? url.deletingPathExtension() : url
        }
    }

    /// "github.com/owner/name"
    public var label: String {
        switch self {
        case .github(let owner, let name): "github.com/\(owner)/\(name)"
        case .gitlab(let host, let path): "\(host)/\(path)"
        case .codeberg(let owner, let name): "codeberg.org/\(owner)/\(name)"
        case .other(let url): (url.host() ?? "") + url.path(percentEncoded: false)
        }
    }
}

/// Multi-interface `.toc` compatibility and non-blocking OctoWoW-exclusive warning helpers (`P4-02`, `P4-04`).
public enum AddonMetadata {
    public static let defaultTargetInterfaces: Set<String> = ["11200"]

    private static let octoMarkers: [String] = [
        "octowow",
        "octologin",
        "octomac",
        "octo_",
    ]

    /// Parses comma-separated `## Interface:` values (and deduplicates while preserving order).
    public static func parseInterfaces(_ raw: String?) -> [String] {
        guard let raw else { return [] }
        return parseInterfaces([raw])
    }

    /// Parses one or more `## Interface:` header values (supporting both comma-separated and repeated headers).
    public static func parseInterfaces(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for value in values {
            for part in value.split(separator: ",") {
                let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, seen.insert(trimmed.lowercased()).inserted else { continue }
                result.append(trimmed)
            }
        }
        return result
    }

    /// Returns `true` when `interfaces` is empty (no `## Interface:` declared) or contains any target interface.
    public static func isCompatible(
        interfaces: [String],
        targetInterfaces: Set<String> = defaultTargetInterfaces
    ) -> Bool {
        guard !interfaces.isEmpty else { return true }
        let normalizedTargets = Set(targetInterfaces.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        return interfaces.contains { normalizedTargets.contains($0.lowercased()) }
    }

    /// Non-blocking informational warnings when an addon references OctoWoW infrastructure or Octo-exclusive APIs.
    public static func octoExclusiveWarnings(
        git: String? = nil,
        toc: [String: String] = [:],
        description: String? = nil
    ) -> [String] {
        var warnings: [String] = []
        if let git, let url = URL(string: git.trimmingCharacters(in: .whitespacesAndNewlines)), OctoIsolation.isBlockedGameURL(url) {
            warnings.append("Points to OctoWoW infrastructure (\(url.host() ?? git)); blocked from network downloads.")
        }
        let haystack = ([description] + [toc["Title"], toc["Notes"], toc["Dependencies"], toc["RequiredDeps"], toc["X-Website"], toc["URL"]])
            .compactMap { $0?.lowercased() }
            .joined(separator: " ")
        if octoMarkers.contains(where: { haystack.contains($0) }) {
            warnings.append("May rely on OctoWoW-specific client features or modules.")
        }
        return warnings
    }
}

extension CatalogAddon {
    /// Raw `Interface` `.toc` value.
    public var interface: String? { toc["Interface"] }
    /// All parsed interface numbers (supports comma-separated and repeated `## Interface:` headers).
    public var interfaces: [String] { AddonMetadata.parseInterfaces(interface) }

    public func isCompatible(with targetInterfaces: Set<String> = AddonMetadata.defaultTargetInterfaces) -> Bool {
        AddonMetadata.isCompatible(interfaces: interfaces, targetInterfaces: targetInterfaces)
    }

    public var madeForThisClient: Bool { isCompatible() }

    /// Non-blocking warnings if the catalog entry targets OctoWoW infrastructure or mentions Octo-specific features.
    public var octoExclusiveWarnings: [String] {
        AddonMetadata.octoExclusiveWarnings(git: git, toc: toc, description: description)
    }

    public var isOctoExclusive: Bool { !octoExclusiveWarnings.isEmpty }

    /// Addons it needs (`Dependencies`, `RequiredDeps`, `Dep…` lines of its `.toc`).
    public var dependencies: [String] {
        let keys = ["Dependencies", "RequiredDeps"] + toc.keys.filter { $0.hasPrefix("Dep") && $0 != "Dependencies" }.sorted()
        return keys.compactMap { toc[$0] }.flatMap(Self.list).uniqued()
    }
    /// Addons it works with when they're there.
    public var optionalDependencies: [String] { (toc["OptionalDeps"]).map(Self.list) ?? [] }
    /// The saved variables it keeps its settings in.
    public var savedVariables: [String] {
        [toc["SavedVariables"], toc["SavedVariablesPerCharacter"]].compactMap { $0 }.flatMap(Self.list).uniqued()
    }
    public var category: String? { toc["X-Category"].map(Addons.plainText).flatMap { $0.isEmpty ? nil : $0 } }
    public var website: URL? {
        (toc["X-Website"] ?? toc["URL"]).flatMap { URL(string: $0.trimmingCharacters(in: .whitespaces)) }
            .flatMap { url in
                guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
                      !OctoIsolation.isBlockedGameURL(url)
                else { return nil }
                return url
            }
    }
    public var repository: AddonRepository? { AddonRepository(git: git) }

    private static func list(_ value: String) -> [String] {
        value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

extension InstalledAddon {
    public var interfaces: [String] { AddonMetadata.parseInterfaces(interface) }

    public func isCompatible(with targetInterfaces: Set<String> = AddonMetadata.defaultTargetInterfaces) -> Bool {
        AddonMetadata.isCompatible(interfaces: interfaces, targetInterfaces: targetInterfaces)
    }

    public var madeForThisClient: Bool { isCompatible() }

    public var octoExclusiveWarnings: [String] {
        var syntheticToc: [String: String] = ["Title": title]
        if let notes { syntheticToc["Notes"] = notes }
        return AddonMetadata.octoExclusiveWarnings(git: gitRemote, toc: syntheticToc)
    }

    public var isOctoExclusive: Bool { !octoExclusiveWarnings.isEmpty }
}

private extension Array where Element == String {
    func uniqued() -> [String] {
        var seen = Set<String>()
        return filter { seen.insert($0.lowercased()).inserted }
    }
}

/// An addon's README, made ready to show.
public struct AddonReadme: Sendable, Equatable {
    /// Paragraphs and line breaks, with **bold** headings, • list items, [links](…), *emphasis*
    /// and `code` when `markdown`; plain text otherwise.
    public let text: String
    public let markdown: Bool
    /// The first picture in it that the launcher can load (HTTPS-only).
    public let image: URL?

    public init(text: String, markdown: Bool, image: URL?) {
        self.text = text
        self.markdown = markdown
        self.image = image
    }
}

/// Plain-HTTPS README fetcher and markdown simplifier (zero WKWebView or anti-bot proxy dependencies).
public enum AddonReadmes {
    /// Text shown at most; the rest is on the repository's page.
    public static let limit = 8000

    private static func defaultSession() -> URLSession {
        URLSession(configuration: .tortoiseDefault, delegate: HTTPSRedirectGuard(), delegateQueue: nil)
    }

    /// Fetches the README for a known repository host over plain HTTPS.
    public static func fetch(
        for repository: AddonRepository,
        branch: String? = nil,
        session: URLSession? = nil
    ) async throws -> AddonReadme? {
        if let branch, !branch.isEmpty, !GitCheckout.isUsableBranch(branch) {
            throw AddonError.unusableBranch(branch)
        }
        switch repository {
        case .github(let owner, let name):
            return try await github(owner: owner, name: name, branch: branch, session: session)
        case .gitlab(let host, let path):
            return try await gitlab(host: host, path: path, branch: branch, session: session)
        case .codeberg(let owner, let name):
            return try await codeberg(owner: owner, name: name, branch: branch, session: session)
        case .other:
            return nil
        }
    }

    /// The README GitHub has for the repository (whatever its name), or nil when there's none.
    public static func github(
        owner: String,
        name: String,
        branch: String?,
        session: URLSession? = nil,
        api: URL = URL(string: "https://api.github.com")!
    ) async throws -> AddonReadme? {
        guard OctoIsolation.isAllowedHTTPSDownload(api) else {
            throw TortoiseNetworkError.blockedOrInsecureURL(api)
        }
        var endpoint = api
        endpoint.append(component: "repos")
        endpoint.append(component: owner)
        endpoint.append(component: name)
        endpoint.append(component: "readme")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        if let branch, !branch.isEmpty {
            guard GitCheckout.isUsableBranch(branch) else { throw AddonError.unusableBranch(branch) }
            components.queryItems = [URLQueryItem(name: "ref", value: branch)]
        }
        guard let url = components.url, OctoIsolation.isAllowedHTTPSDownload(url) else {
            throw TortoiseNetworkError.blockedOrInsecureURL(api)
        }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue(LauncherIdentity.userAgent, forHTTPHeaderField: "User-Agent")

        let ownsSession = session == nil
        let activeSession = session ?? defaultSession()
        defer { if ownsSession { activeSession.finishTasksAndInvalidate() } }

        let (data, response) = try await activeSession.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return nil }
        guard status == 200 else { throw TortoiseNetworkError.httpStatus(status, url) }
        struct File: Decodable {
            let name: String
            let content: String
            let download_url: String?
        }
        let file = try JSONDecoder().decode(File.self, from: data)
        guard let bytes = Data(base64Encoded: file.content, options: .ignoreUnknownCharacters) else { return nil }
        let text = String(data: bytes, encoding: .utf8) ?? String(decoding: bytes, as: UTF8.self)
        let markdown = ["md", "markdown", "mdown"].contains((file.name as NSString).pathExtension.lowercased())
        let base = file.download_url.flatMap(URL.init(string:))?.deletingLastPathComponent()
        return readme(fromSource: text, markdown: markdown, base: base)
    }

    /// Fetches a raw README from GitLab over plain HTTPS.
    public static func gitlab(
        host: String = "gitlab.com",
        path: String,
        branch: String?,
        session: URLSession? = nil
    ) async throws -> AddonReadme? {
        if let branch, !branch.isEmpty, !GitCheckout.isUsableBranch(branch) {
            throw AddonError.unusableBranch(branch)
        }
        let refs = branch.flatMap { $0.isEmpty ? nil : [$0] } ?? ["main", "master"]
        let filenames = ["README.md", "README.markdown", "README.txt", "README"]
        guard let root = URL(string: "https://\(host)") else { return nil }
        let ownsSession = session == nil
        let activeSession = session ?? defaultSession()
        defer { if ownsSession { activeSession.finishTasksAndInvalidate() } }

        for ref in refs {
            for filename in filenames {
                var url = root
                for segment in path.split(separator: "/") {
                    url.append(component: String(segment))
                }
                url.append(component: "-")
                url.append(component: "raw")
                for segment in ref.split(separator: "/") {
                    url.append(component: String(segment))
                }
                url.append(component: filename)
                guard OctoIsolation.isAllowedHTTPSDownload(url) else { continue }
                if let fetched = try await fetchRaw(url: url, filename: filename, session: activeSession) {
                    return fetched
                }
            }
        }
        return nil
    }

    /// Fetches a raw README from Codeberg over plain HTTPS.
    public static func codeberg(
        owner: String,
        name: String,
        branch: String?,
        session: URLSession? = nil
    ) async throws -> AddonReadme? {
        if let branch, !branch.isEmpty, !GitCheckout.isUsableBranch(branch) {
            throw AddonError.unusableBranch(branch)
        }
        let refs = branch.flatMap { $0.isEmpty ? nil : [$0] } ?? ["main", "master"]
        let filenames = ["README.md", "README.markdown", "README.txt", "README"]
        let root = URL(string: "https://codeberg.org")!
        let ownsSession = session == nil
        let activeSession = session ?? defaultSession()
        defer { if ownsSession { activeSession.finishTasksAndInvalidate() } }

        for ref in refs {
            for filename in filenames {
                var url = root
                url.append(component: owner)
                url.append(component: name)
                url.append(component: "raw")
                url.append(component: "branch")
                for segment in ref.split(separator: "/") {
                    url.append(component: String(segment))
                }
                url.append(component: filename)
                guard OctoIsolation.isAllowedHTTPSDownload(url) else { continue }
                if let fetched = try await fetchRaw(url: url, filename: filename, session: activeSession) {
                    return fetched
                }
            }
        }
        return nil
    }

    private static func fetchRaw(url: URL, filename: String, session: URLSession) async throws -> AddonReadme? {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(LauncherIdentity.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return nil }
        guard status == 200 else { throw TortoiseNetworkError.httpStatus(status, url) }
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        let markdown = ["md", "markdown", "mdown"].contains((filename as NSString).pathExtension.lowercased())
        return readme(fromSource: text, markdown: markdown, base: url.deletingLastPathComponent())
    }

    /// A README's source, made ready to show: markdown simplified to what the launcher shows (see
    /// `AddonReadme`), the first picture taken out, plain text left as it is.
    public static func readme(fromSource source: String, markdown: Bool, base: URL?) -> AddonReadme {
        var text = source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        guard markdown else {
            return AddonReadme(text: cut(text.trimmingCharacters(in: .whitespacesAndNewlines)), markdown: false, image: nil)
        }
        text = text.replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: "", options: .regularExpression)
        let pictures = [#"!\[[^\]]*\]\(\s*<?([^)\s>]+)>?[^)]*\)"#, #"<img\b[^>]*\bsrc\s*=\s*["']([^"']+)["'][^>]*>"#]
            .map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
        let first = pictures.compactMap { $0.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) }
            .min { $0.range.location < $1.range.location }
        let image = first.flatMap { Range($0.range(at: 1), in: text) }.flatMap { picture(String(text[$0]), base: base) }
        for regex in pictures {
            text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }
        text = text.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)

        var lines: [String] = []
        var paragraph: [String] = []
        var inCode = false
        func flush() {
            if !paragraph.isEmpty { lines.append(paragraph.joined(separator: " ")) }
            paragraph = []
        }
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flush()
                inCode.toggle()
                continue
            }
            if inCode {
                lines.append(line)
                continue
            }
            if trimmed.isEmpty {
                flush()
                lines.append("")
                continue
            }
            if trimmed.range(of: #"^(\*\s*){3,}$|^(-\s*){3,}$|^(_\s*){3,}$|^=+$"#, options: .regularExpression) != nil {
                flush()
                continue
            }
            if let heading = trimmed.range(of: #"^#{1,6}\s+"#, options: .regularExpression) {
                flush()
                let title = trimmed[heading.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: "# "))
                if !title.isEmpty { lines.append("**\(title)**") }
                continue
            }
            if let bullet = line.range(of: #"^\s*([-*+]|\d+[.)])\s+"#, options: .regularExpression) {
                flush()
                let depth = line.prefix { $0 == " " || $0 == "\t" }.count / 2
                let marker = line[bullet].trimmingCharacters(in: .whitespaces)
                let item = line[bullet.upperBound...]
                lines.append(String(repeating: "  ", count: depth) + (marker.first?.isNumber == true ? "\(marker) \(item)" : "• \(item)"))
                continue
            }
            if line.hasSuffix("  ") || trimmed.hasSuffix("\\") {
                paragraph.append(trimmed.hasSuffix("\\") ? String(trimmed.dropLast()) : trimmed)
                flush()
                continue
            }
            paragraph.append(trimmed.hasPrefix(">") ? String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces) : trimmed)
        }
        flush()
        text = lines.joined(separator: "\n")
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return AddonReadme(text: cut(text), markdown: true, image: image)
    }

    /// A picture's address, resolved against the README's folder; enforces HTTPS-only and `OctoIsolation`.
    public static func picture(_ reference: String, base: URL?) -> URL? {
        guard let url = URL(string: reference, relativeTo: base)?.absoluteURL,
              url.scheme?.lowercased() == "https",
              let host = url.host()?.lowercased(),
              !host.isEmpty,
              !OctoIsolation.isBlockedGameURL(url)
        else { return nil }
        if host == "github.com", url.path(percentEncoded: false).contains("/blob/") {
            return URL(string: url.absoluteString.replacingOccurrences(of: "github.com/", with: "raw.githubusercontent.com/")
                .replacingOccurrences(of: "/blob/", with: "/"))
        }
        return url
    }

    public static func cut(_ text: String) -> String {
        guard text.count > limit else { return text }
        let head = text.prefix(limit)
        let end = head.lastIndex(of: "\n") ?? head.endIndex
        return String(head[..<end]) + "\n\n…"
    }
}

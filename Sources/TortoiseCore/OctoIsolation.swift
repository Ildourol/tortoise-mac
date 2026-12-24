import Foundation

/// Central policy preventing OctoWoW game-service traffic and enforcing HTTPS-only transport (`P2-02`, `P2-06`).
public enum OctoIsolation {
    /// Hosts strictly blocked for game client, manifest, update, realmlist, patch, and status operations.
    public static let blockedGameHosts: Set<String> = [
        "dl.octowow.st",
        "play.octowow.st",
        "octowow.st",
        "www.octowow.st",
    ]

    /// Upstream OctoMac/OctoWoW project slugs blocked as default update/mirror sources.
    public static let blockedReleasePaths: [String] = [
        "noinstances/octomac",
        "noinstances%2foctomac",
    ]

    /// Returns `true` if `host` belongs to blocked OctoWoW game infrastructure.
    public static func isBlockedGameHost(_ host: String) -> Bool {
        var normalized = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while normalized.hasSuffix(".") { normalized.removeLast() }
        if normalized.isEmpty { return false }
        if blockedGameHosts.contains(normalized) { return true }
        return normalized.hasSuffix(".octowow.st")
    }

    /// Returns `true` if a URL targets a blocked OctoWoW game service or upstream OctoMac game mirror.
    public static func isBlockedGameURL(_ url: URL) -> Bool {
        if let host = url.host?.lowercased(), isBlockedGameHost(host) {
            return true
        }
        let lower = url.absoluteString.lowercased()
        return blockedReleasePaths.contains(where: { lower.contains($0) })
    }

    /// Returns `true` when `url` uses HTTPS and is not a blocked OctoWoW game endpoint.
    public static func isAllowedHTTPSDownload(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil
        else { return false }
        return !isBlockedGameURL(url)
    }

    /// Returns `true` for loopback (`localhost`, `127.0.0.1`, `::1`) or RFC 1918 private LAN IPv4 addresses.
    public static func isLocalOrPrivateHost(_ host: String) -> Bool {
        var lower = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while lower.hasSuffix(".") { lower.removeLast() }
        if lower.isEmpty { return false }
        if lower == "localhost" || lower == "::1" || lower == "[::1]" { return true }
        let octets = lower.split(separator: ".", omittingEmptySubsequences: false).compactMap { Int($0) }
        guard octets.count == 4, octets.allSatisfy({ (0...255).contains($0) }) else { return false }
        if octets[0] == 127 { return true }
        if octets[0] == 10 { return true }
        if octets[0] == 172 && (16...31).contains(octets[1]) { return true }
        if octets[0] == 192 && octets[1] == 168 { return true }
        return false
    }

    /// Validates an optional user-configured server status endpoint.
    /// HTTPS is required by default; plain HTTP is allowed ONLY when explicitly opted in for a local/LAN host.
    public static func isAllowedStatusEndpoint(_ url: URL, allowInsecureLocal: Bool) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil
        else { return false }
        if isBlockedGameHost(host) { return false }
        if scheme == "https" { return true }
        if scheme == "http" && allowInsecureLocal && isLocalOrPrivateHost(host) { return true }
        return false
    }
}

/// Blocks HTTPS→HTTP downgrades and redirects to blocked OctoWoW game hosts (`SEC-06`).
public final class HTTPSRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    private let allowBlockedOverride: Bool

    public init(allowBlockedOverride: Bool = false) {
        self.allowBlockedOverride = allowBlockedOverride
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let target = request.url,
              let scheme = target.scheme?.lowercased(),
              scheme == "https"
        else {
            completionHandler(nil)
            return
        }
        if !allowBlockedOverride && OctoIsolation.isBlockedGameURL(target) {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

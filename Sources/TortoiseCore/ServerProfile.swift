import Foundation

/// User-configured server connection profile (`P2-04`).
/// Stored locally in `<AppSupport>/servers.json`; zero hardcoded server IPs exist in source.
public struct ServerProfile: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var host: String
    public var authPort: Int?
    public var clientDirectory: URL
    public var statusEndpoint: URL?
    /// Explicit per-profile opt-in allowing plain `http://` ONLY for loopback/RFC 1918 LAN status endpoints.
    public var allowInsecureLocalStatus: Bool
    /// Disabled by default so no external patchlist overrides the client.
    public var setPatchlist: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        host: String,
        authPort: Int? = nil,
        clientDirectory: URL,
        statusEndpoint: URL? = nil,
        allowInsecureLocalStatus: Bool = false,
        setPatchlist: Bool = false
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.authPort = authPort
        self.clientDirectory = clientDirectory
        self.statusEndpoint = statusEndpoint
        self.allowInsecureLocalStatus = allowInsecureLocalStatus
        self.setPatchlist = setPatchlist
    }

    /// Value written into `realmlist.wtf` and `WTF/Config.wtf` `realmList`.
    public var formattedAddress: String {
        if let authPort {
            return "\(host):\(authPort)"
        }
        return host
    }

    public func validate() throws {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw ServerProfileError.emptyName
        }
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard host == trimmedHost,
              !trimmedHost.isEmpty,
              !trimmedHost.contains("://"),
              !trimmedHost.contains(where: { $0.isWhitespace || $0.isNewline || $0 == "\"" || $0 == "'" || $0 == ";" || $0 == "/" })
        else {
            throw ServerProfileError.invalidHost(host)
        }
        if trimmedHost.contains(":") {
            let colonCount = trimmedHost.filter { $0 == ":" }.count
            let isIPv6Chars = trimmedHost.unicodeScalars.allSatisfy { scalar in
                (scalar.value >= 0x30 && scalar.value <= 0x39)
                    || (scalar.value >= 0x41 && scalar.value <= 0x46)
                    || (scalar.value >= 0x61 && scalar.value <= 0x66)
                    || scalar == ":" || scalar == "." || scalar == "[" || scalar == "]"
            }
            guard colonCount >= 2, isIPv6Chars else {
                throw ServerProfileError.invalidHost(host)
            }
        }
        if OctoIsolation.isBlockedGameHost(trimmedHost) {
            throw ServerProfileError.blockedOctoHost(trimmedHost)
        }
        if let authPort, !(1...65535).contains(authPort) {
            throw ServerProfileError.invalidPort(authPort)
        }
        if let statusEndpoint,
           !OctoIsolation.isAllowedStatusEndpoint(statusEndpoint, allowInsecureLocal: allowInsecureLocalStatus) {
            throw ServerProfileError.invalidStatusEndpoint(statusEndpoint.host ?? "unknown host")
        }
    }
}

public enum ServerProfileError: Error, Equatable, LocalizedError {
    case emptyName
    case invalidHost(String)
    case blockedOctoHost(String)
    case invalidPort(Int)
    case invalidStatusEndpoint(String)

    public var errorDescription: String? {
        switch self {
        case .emptyName: "Server profile name cannot be empty."
        case .invalidHost(let h): "Invalid server hostname or IP: \(h)"
        case .blockedOctoHost(let h): "OctoWoW server host is blocked by policy: \(h)"
        case .invalidPort(let p): "Authentication port must be between 1 and 65535 (got \(p))."
        case .invalidStatusEndpoint(let u): "Status endpoint must use HTTPS (or opted-in HTTP for local/LAN hosts only): \(u)"
        }
    }
}

/// Local JSON store for server profiles (`<AppSupport>/servers.json`).
public struct ServerProfileStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL = LauncherIdentity.standardServersFile) {
        self.fileURL = fileURL
    }

    public func load() throws -> [ServerProfile] {
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else {
            return []
        }
        let data = try Data(contentsOf: fileURL)
        let decoded = try JSONDecoder().decode([ServerProfile].self, from: data)
        return decoded.filter { (try? $0.validate()) != nil }
    }

    public func save(_ profiles: [ServerProfile]) throws {
        for profile in profiles {
            try profile.validate()
        }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(profiles).write(to: fileURL, options: .atomic)
    }
}

/// Optional status document supplied by the selected server operator.
public struct RealmSnapshot: Sendable, Decodable {
    public let online: Bool
    public let players: Int?
    public let announcement: String?

    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= 65536 else { throw URLError(.dataLengthExceedsMaximum) }
        let value = try JSONDecoder().decode(Self.self, from: data)
        guard (value.players ?? 0) >= 0, (value.announcement?.count ?? 0) <= 500 else {
            throw URLError(.cannotParseResponse)
        }
        return value
    }

    public static func fetch(_ profile: ServerProfile) async throws -> Self {
        try profile.validate()
        guard let url = profile.statusEndpoint, url.user == nil, url.password == nil else {
            throw URLError(.badURL)
        }
        let session = URLSession(configuration: .ephemeral, delegate: NoStatusRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 65536 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return try decode(data)
    }
}

private final class NoStatusRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

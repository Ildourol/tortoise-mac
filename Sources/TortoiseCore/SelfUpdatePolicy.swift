import Foundation

/// Decoupled, optional launcher self-update feed parser targeting GitHub Releases (`DEC-02`, `P2-06`).
/// Strictly separate from game client files; disabled safely when no feed URL is configured.
public struct LauncherReleaseInfo: Sendable, Equatable {
    public let tag: String
    public let name: String
    public let pageURL: URL
    public let archiveURL: URL
    public let checksumURL: URL

    public var isOfficialDMG: Bool {
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return SelfUpdatePolicy.components(tag) != nil &&
            archiveURL.absoluteString == "\(LauncherIdentity.repositoryURL.absoluteString)/releases/download/\(tag)/Tortoise-\(version)-macOS-arm64.dmg"
    }
}

public enum SelfUpdatePolicyError: Error, Equatable, LocalizedError {
    case insecureOrBlockedFeed(String)
    case malformedRelease

    public var errorDescription: String? {
        switch self {
        case .insecureOrBlockedFeed(let url):
            "Launcher update feed must be HTTPS and not an upstream Octo/OctoMac URL: \(url)"
        case .malformedRelease:
            "Release feed response did not contain a valid macOS arm64 release."
        }
    }
}

public enum SelfUpdatePolicy {
    static func components(_ tag: String) -> [Int]? {
        let parts = (tag.hasPrefix("v") ? tag.dropFirst() : tag[...]).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { return nil }
        let numbers = parts.compactMap { Int($0) }
        return numbers.count == 3 ? numbers : nil
    }

    public static func isNewer(_ tag: String, than current: String = LauncherIdentity.version) throws -> Bool {
        guard let next = components(tag), let installed = components(current) else { throw SelfUpdatePolicyError.malformedRelease }
        return installed.lexicographicallyPrecedes(next)
    }

    public static func validateFeedURL(_ url: URL) throws {
        guard OctoIsolation.isAllowedHTTPSDownload(url) else {
            throw SelfUpdatePolicyError.insecureOrBlockedFeed(url.absoluteString)
        }
    }

    /// Parses a GitHub Releases API JSON response (`/repos/<owner>/<repo>/releases/latest`).
    /// Enforces HTTPS-only on all returned links (`SEC-05`).
    public static func parseGitHubRelease(fromJSON data: Data) throws -> LauncherReleaseInfo {
        struct GHAsset: Decodable {
            let name: String
            let browserDownloadURL: String
            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
            }
        }
        struct GHRelease: Decodable {
            let draft: Bool?
            let prerelease: Bool?
            let tagName: String
            let name: String?
            let htmlURL: String
            let assets: [GHAsset]
            enum CodingKeys: String, CodingKey {
                case draft, prerelease
                case tagName = "tag_name"
                case name
                case htmlURL = "html_url"
                case assets
            }
        }
        guard let release = try? JSONDecoder().decode(GHRelease.self, from: data),
              release.draft != true, release.prerelease != true,
              let pageURL = URL(string: release.htmlURL),
              OctoIsolation.isAllowedHTTPSDownload(pageURL),
              let archive = release.assets.first(where: { $0.name.hasSuffix("-macOS-arm64.dmg") }) ?? release.assets.first(where: {
                  $0.name.hasSuffix("-macOS-arm64.zip") || $0.name.hasSuffix("-macOS-arm64.dmg")
              }),
              let archiveURL = URL(string: archive.browserDownloadURL),
              OctoIsolation.isAllowedHTTPSDownload(archiveURL)
        else { throw SelfUpdatePolicyError.malformedRelease }

        let checksumAsset = release.assets.first { $0.name == archive.name + ".sha256" }
        let checksumURL: URL
        if let raw = checksumAsset?.browserDownloadURL, let parsed = URL(string: raw), OctoIsolation.isAllowedHTTPSDownload(parsed) {
            checksumURL = parsed
        } else {
            checksumURL = archiveURL.appendingPathExtension("sha256")
        }
        return LauncherReleaseInfo(
            tag: release.tagName,
            name: release.name ?? "Tortoise \(release.tagName)",
            pageURL: pageURL,
            archiveURL: archiveURL,
            checksumURL: checksumURL
        )
    }
}

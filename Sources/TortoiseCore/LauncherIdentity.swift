import Foundation

/// Single source of truth for Tortoise launcher identity and directory conventions (ADR-002).
public enum LauncherIdentity {
    public static let appName = "Tortoise"
    public static let coreName = "TortoiseCore"
    public static let cliName = "tortoise"
    public static let bundleID = "org.tortoise.launcher"
    public static let appSupportFolderName = "Tortoise"
    public static let clientStateFolderName = ".tortoise"
    public static let envPrefix = "TORTOISE_"
    public static let userAgent = "Tortoise/0.4"
    public static let version = "0.4.0"

    /// GitHub hosting platform & release repository (`DEC-02`).
    public static let hostingPlatform = "GitHub"
    public static let repositoryURL = URL(string: "https://github.com/Ildourol/tortoise-mac")!
    public static let defaultReleaseFeed: URL? = URL(string: "https://api.github.com/repos/Ildourol/tortoise-mac/releases/latest")

    public static var standardAppSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appending(path: appSupportFolderName, directoryHint: .isDirectory)
    }

    public static var standardServersFile: URL {
        standardAppSupportDirectory.appending(path: "servers.json", directoryHint: .notDirectory)
    }
}

/// Manages launcher-owned paths outside the game client folder.
public struct LauncherPaths: Sendable, Hashable {
    public let root: URL

    public init(root: URL = LauncherIdentity.standardAppSupportDirectory) {
        self.root = root
    }

    public var runtimeDirectory: URL { root.appending(path: "Runtime", directoryHint: .isDirectory) }
    public var prefixDirectory: URL { root.appending(path: "Prefix", directoryHint: .isDirectory) }
    public var fexPrefixDirectory: URL { root.appending(path: "Prefix-FEX", directoryHint: .isDirectory) }
    public var wineHomeDirectory: URL { root.appending(path: "Home", directoryHint: .isDirectory) }
    public var downloadsDirectory: URL { root.appending(path: "Downloads", directoryHint: .isDirectory) }
    public var logsDirectory: URL { root.appending(path: "Logs", directoryHint: .isDirectory) }
    public var updatesDirectory: URL { root.appending(path: "Updates", directoryHint: .isDirectory) }
    public var fontsDirectory: URL { root.appending(path: "Fonts", directoryHint: .isDirectory) }
    public var serversFile: URL { root.appending(path: "servers.json", directoryHint: .notDirectory) }
    public var addonReposFile: URL { root.appending(path: "addon-repos.json", directoryHint: .notDirectory) }
}

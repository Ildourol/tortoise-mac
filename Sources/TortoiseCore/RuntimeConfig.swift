import Foundation

#if canImport(Darwin)
import Darwin
#endif

/// Host CPU and macOS capability probes (`P3-03`).
public enum HostPlatform {
    public static let rosettaRuntimeURL = URL(filePath: "/usr/libexec/rosetta/runtime")
    public static let rosettaLibraryURL = URL(filePath: "/Library/Apple/usr/libexec/oah/libRosettaRuntime")

    /// Explicitly checks Apple Silicon (arm64) rather than relying solely on Rosetta file presence.
    public static var isAppleSilicon: Bool {
        #if os(macOS)
        #if arch(arm64)
        return true
        #else
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 {
            return value == 1
        }
        return false
        #endif
        #else
        return false
        #endif
    }

    public static var rosettaInstalled: Bool {
        SafeFileInfo(lstatAt: rosettaRuntimeURL) != nil
            || SafeFileInfo(lstatAt: rosettaLibraryURL) != nil
    }

    public static var macOSVersionString: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    public static var supportsFEX: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 26, minorVersion: 5, patchVersion: 0)
        )
    }

    public struct CapabilityReport: Sendable, Equatable {
        public let isAppleSilicon: Bool
        public let macOSVersion: String
        public let rosettaInstalled: Bool
        public let fexSupported: Bool
    }

    public static var currentCapabilities: CapabilityReport {
        CapabilityReport(
            isAppleSilicon: isAppleSilicon,
            macOSVersion: macOSVersionString,
            rosettaInstalled: rosettaInstalled,
            fexSupported: supportsFEX
        )
    }
}

/// Which Wine translation runtime launches the game.
public enum WineRuntime: String, Codable, Sendable, CaseIterable {
    /// Legacy: x86_64 Wine 11.13 (`wine-runtime-r17`) under Rosetta 2 with optional `x87sidecar`.
    case rosetta
    /// Experimental: arm64 Wine 11.13 (`wine-fex-r18`) with FEX emulation. macOS 26.5+ only; Metal or DXVK.
    case fex

    public var isExperimental: Bool { self == .fex }

    public var displayName: String {
        switch self {
        case .rosetta: "Rosetta 2 (Wine 11.13 r17)"
        case .fex: "FEX (Experimental, arm64 Wine 11.13 r18)"
        }
    }

    public static var fexSupported: Bool { HostPlatform.supportsFEX }
}

/// A runtime artifact pinned to exact HTTPS URL, SHA-256, and byte size (`ADR-007`).
/// Zero dependency on upstream `noinstances/octomac` GitLab mirrors.
public struct PinnedDownload: Sendable, Hashable {
    public let url: URL
    public let sha256: String
    public let size: Int64
    public let mirrors: [URL]

    public init(url: URL, sha256: String, size: Int64, mirrors: [URL] = []) {
        self.url = url
        self.sha256 = sha256.lowercased()
        self.size = size
        self.mirrors = mirrors
    }

    public var fileName: String { url.lastPathComponent }
    public var sources: [URL] { [url] + mirrors }

    /// Wine 11.13 (WineAndAqua + WoWSilicon 3.2.2 patches), MoltenVK, and MTLd3D 0.7.0 builtin d3d9.
    /// x86_64 binary run under Rosetta 2.
    public static let wineRuntime = PinnedDownload(
        url: URL(string: "https://github.com/WoWSilicon/WoWSilicon/releases/download/wine-runtime-r17/WoWSilicon-WineRuntime-r17.tar.xz")!,
        sha256: "dc67cf0c2dd1e4c1cfaffe924f4737aaa594645b135a7973ac3505c83c70f882",
        size: 63_744_856
    )

    /// Experimental FEX runtime from WoWSilicon 3.3.0 Preview (arm64 Wine 11.13 + FEX + MTLd3D 0.13).
    /// **LGPL constraint**: NEVER mirror without complete corresponding source for unpublished arm64 patches 0014-0018.
    public static let fexRuntime = PinnedDownload(
        url: URL(string: "https://github.com/WoWSilicon/WoWSilicon/releases/download/Preview3.3.0/WoWSilicon_3.3.0_Preview.zip")!,
        sha256: "b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a",
        size: 199_199_827
    )

    /// WoWSilicon 3.2.2 DMG used strictly read-only as a file source for `winerosetta.dll`, `x87sidecar`, and D9VK `d3d9.dll`.
    /// `WoWSilicon.app` is NEVER launched.
    public static let payloadDMG = PinnedDownload(
        url: URL(string: "https://github.com/WoWSilicon/WoWSilicon/releases/download/v3.2.2/WoWSilicon-3.2.2.dmg")!,
        sha256: "53771ef7595371cdd31db1a1269df481750c4e33f479ad862bb94376427d894c",
        size: 160_097_681
    )
}

/// Optional kit files extracted from the pinned WoWSilicon 3.2.2 DMG.
public struct KitFile: Sendable, Hashable {
    public let name: String
    public let pathInPayload: String
    public let sha256: String
    public let size: Int64?
    public let executable: Bool

    public init(name: String, pathInPayload: String, sha256: String, size: Int64? = nil, executable: Bool) {
        self.name = name
        self.pathInPayload = pathInPayload
        self.sha256 = sha256.lowercased()
        self.size = size
        self.executable = executable
    }

    public static let payloadRoot = "WoWSilicon.app/Contents/Resources/WoWSilicon-swift_WoWSiliconSwift.bundle/Patching"

    /// Emulates instructions Rosetta 2 skips (ARPL, FCOMP). Opt-in only for clean Turtle WoW 1.18.1!
    public static let winerosetta = KitFile(
        name: "winerosetta.dll",
        pathInPayload: "winerosetta/winerosetta.dll",
        sha256: "6178fac1e7b00ce67b3fa9868b577789bb8d2911d97836b2bd06168cb1b6ec29",
        size: 11_264,
        executable: false
    )

    /// x87 floating-point accelerator for Rosetta 2 (v1.7.0, paired with runtime r17).
    public static let x87sidecar = KitFile(
        name: "x87sidecar",
        pathInPayload: "x87sidecar/x87sidecar",
        sha256: "30c151a7f5b583ca2a2b51f57b1b52d5ad3a3ede7b87d782c27c950486e9a10f",
        size: 527_344,
        executable: true
    )

    /// D9VK 1.10.3 (`d3d9.dll`) with hardware-cursor scaling patch (opt-in deployment for vanilla client).
    public static let d9vk = KitFile(
        name: "d3d9.dll",
        pathInPayload: "d9vk/d3d9.dll",
        sha256: "033cef34aafc409075c764684cd97751903f5850b4f8b9d9c09eb5b6e882045e",
        size: 3_399_680,
        executable: false
    )

    public static let all: [KitFile] = [.winerosetta, .x87sidecar, .d9vk]
}

public extension LauncherPaths {
    var kitDirectory: URL { runtimeDirectory.appending(path: "kit", directoryHint: .isDirectory) }
    var runtimeSettingsURL: URL { root.appending(path: "runtime.json", directoryHint: .notDirectory) }

    func kitFile(_ file: KitFile) -> URL {
        kitDirectory.appending(path: file.name, directoryHint: .notDirectory)
    }

    /// Separate runtime directories and Wine prefixes: arm64 Wine cannot reuse an x86_64 prefix.
    func wineDirectory(for runtime: WineRuntime) -> URL {
        runtime == .rosetta
            ? runtimeDirectory.appending(path: "wine-r17", directoryHint: .isDirectory)
            : runtimeDirectory.appending(path: "wine-fex-r18", directoryHint: .isDirectory)
    }

    func prefixDirectory(for runtime: WineRuntime) -> URL {
        runtime == .rosetta ? prefixDirectory : fexPrefixDirectory
    }

    var launchLogURL: URL {
        logsDirectory.appending(path: "last-launch.log", directoryHint: .notDirectory)
    }
}

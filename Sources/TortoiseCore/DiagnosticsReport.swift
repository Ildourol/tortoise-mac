import Foundation

/// Zero-network local diagnostics snapshot for troubleshooting on Apple Silicon (`P3-01` / Phase 5 UI).
public struct DiagnosticsSnapshot: Sendable, Equatable {
    public let launcherVersion: String
    public let capabilities: HostPlatform.CapabilityReport
    public let wineRosettaInstalled: Bool
    public let wineFexInstalled: Bool
    public let installedKitFiles: [String]
    public let rosettaPrefixReady: Bool
    public let fexPrefixReady: Bool
    public let clientSummary: String?
    public let redactedLogTail: String

    public static func collect(
        paths: LauncherPaths = LauncherPaths(),
        clientRoot: URL? = nil,
        namesToRedact: [String] = []
    ) -> DiagnosticsSnapshot {
        let installer = RuntimeInstaller(paths: paths)
        let rosettaLauncher = GameLauncher(paths: paths, runtime: .rosetta)
        let fexLauncher = GameLauncher(paths: paths, runtime: .fex)

        var summary: String?
        if let clientRoot {
            if let report = try? ClientInspector.inspect(clientRoot: clientRoot) {
                summary = [
                    "WoW.exe SHA-256: \(report.exeInfo.sha256) (\(report.exeInfo.fileSize) B)",
                    "Build strings: \(report.buildStringAt0x437C04 ?? "n/a") / \(report.buildNumberAt0x437BFC ?? "n/a")",
                    "Data MPQs: \(report.dataArchives.count) | VanillaFixes: \(report.hasVanillaFixes) | d3d9.dll: \(report.hasD3D9)",
                    "Binary patches allowed: \(report.binaryPatchesAllowed)",
                    "Warnings: \(report.warnings.count)",
                ].joined(separator: "\n")
            } else {
                summary = "Client inspection failed for provided directory."
            }
        }

        let rawTail = rosettaLauncher.logTail(lines: 40)
        return DiagnosticsSnapshot(
            launcherVersion: LauncherIdentity.version,
            capabilities: HostPlatform.currentCapabilities,
            wineRosettaInstalled: installer.wineInstalled,
            wineFexInstalled: installer.fexInstalled,
            installedKitFiles: installer.installedKitFiles().map(\.name),
            rosettaPrefixReady: rosettaLauncher.prefixReady,
            fexPrefixReady: fexLauncher.prefixReady,
            clientSummary: summary.map { LogRedactor.redact($0, namesToRedact: namesToRedact) },
            redactedLogTail: LogRedactor.redact(rawTail, namesToRedact: namesToRedact)
        )
    }

    public func formatted() -> String {
        var lines: [String] = [
            "Tortoise \(launcherVersion)",
            "Apple Silicon: \(capabilities.isAppleSilicon) | macOS: \(capabilities.macOSVersion) | Rosetta 2: \(capabilities.rosettaInstalled) | FEX supported: \(capabilities.fexSupported)",
            "Wine r17 (Rosetta 2): \(wineRosettaInstalled) (prefix ready: \(rosettaPrefixReady))",
            "Wine r18 (FEX, experimental): \(wineFexInstalled) (prefix ready: \(fexPrefixReady))",
            "Kit files installed: \(installedKitFiles.isEmpty ? "none" : installedKitFiles.joined(separator: ", "))",
        ]
        if let clientSummary {
            lines.append("\nClient:\n\(clientSummary)")
        }
        if !redactedLogTail.isEmpty {
            lines.append("\nRecent Launch Log (redacted):\n\(redactedLogTail)")
        }
        return lines.joined(separator: "\n")
    }
}

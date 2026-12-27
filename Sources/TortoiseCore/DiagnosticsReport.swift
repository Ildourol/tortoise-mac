import Foundation

/// Zero-network local diagnostics snapshot for troubleshooting on Apple Silicon (`P3-01` / Phase 5 UI).
public struct DiagnosticsSnapshot: Sendable, Equatable {
    public let launcherVersion: String
    public let capabilities: HostPlatform.CapabilityReport
    public let wineFexInstalled: Bool
    public let fexPrefixReady: Bool
    public let clientSummary: String?
    public let redactedLogTail: String

    public static func collect(
        paths: LauncherPaths = LauncherPaths(),
        clientRoot: URL? = nil,
        namesToRedact: [String] = [],
        inspection: ClientInspectionReport? = nil
    ) -> DiagnosticsSnapshot {
        let installer = RuntimeInstaller(paths: paths)
        let fexLauncher = GameLauncher(paths: paths, runtime: .fex)

        var summary: String?
        if let clientRoot {
            let cached = inspection?.root == clientRoot.standardizedFileURL ? inspection : nil
            if let report = cached ?? (try? ClientInspector.inspect(clientRoot: clientRoot)) {
                let profileName: String
                switch report.signatureDecision {
                case .matchedProfile(let profile): profileName = profile.displayName
                case .unknownBinary: profileName = "Unrecognized"
                }
                summary = [
                    "Client profile: \(profileName)",
                    "VanillaFixes.exe: \(report.compatibility.loader.identity)",
                    "VfPatcher.dll: \(report.compatibility.patcher.identity)",
                    "WoW.exe SHA-256: \(report.exeInfo.sha256) (\(report.exeInfo.fileSize) B)",
                    "Executable baseline: \(report.executableBaseline)",
                    "Build strings: \(report.buildStringAt0x437C04 ?? "n/a") / \(report.buildNumberAt0x437BFC ?? "n/a")",
                    "Data MPQs: \(report.dataArchives.count) | VanillaFixes: \(report.hasVanillaFixes) | d3d9.dll: \(report.hasD3D9)",
                    "Binary patches allowed: \(report.binaryPatchesAllowed)",
                    "Warnings: \(report.warnings.count)",
                ].joined(separator: "\n")
            } else {
                summary = "Client inspection failed for provided directory."
            }
        }

        let rawTail = fexLauncher.logTail(lines: 40)
        return DiagnosticsSnapshot(
            launcherVersion: LauncherIdentity.version,
            capabilities: HostPlatform.currentCapabilities,
            wineFexInstalled: installer.fexInstalled,
            fexPrefixReady: fexLauncher.prefixReady,
            clientSummary: summary.map { LogRedactor.redact($0, namesToRedact: namesToRedact) },
            redactedLogTail: LogRedactor.redact(rawTail, namesToRedact: namesToRedact)
        )
    }

    public func formatted() -> String {
        var lines: [String] = [
            "Tortoise \(launcherVersion)",
            "Apple Silicon: \(capabilities.isAppleSilicon) | macOS: \(capabilities.macOSVersion) | FEX supported: \(capabilities.fexSupported)",
            "Wine r18 (FEX, experimental): \(wineFexInstalled) (prefix ready: \(fexPrefixReady))",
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

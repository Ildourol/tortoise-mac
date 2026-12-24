import ArgumentParser
import Foundation
import TortoiseCore

@main
struct TortoiseCLI: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: LauncherIdentity.cliName,
        abstract: "Tortoise — standalone Apple Silicon WoW client & server manager (no OctoWoW game services).",
        version: LauncherIdentity.version,
        subcommands: [
            InspectCommand.self,
            ImportCommand.self,
            InstallZipCommand.self,
            VerifyCommand.self,
            ServerCommand.self,
            RealmlistCommand.self,
            RuntimeCommand.self,
            LaunchCommand.self,
            AddonsCommand.self,
            PatchesCommand.self,
            FontCommand.self,
            DiagnosticsCommand.self,
            UninstallCommand.self,
        ]
    )
}

struct InspectCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "inspect",
        abstract: "Read-only inspection of a local WoW client folder (PE headers, SHA-256, Data/, realmlist, warnings)."
    )

    @Argument(help: "Path to the client directory.")
    var path: String

    mutating func run() throws {
        let report = try ClientInspector.inspect(clientRoot: URL(fileURLWithPath: path))
        print("Client root: \(report.root.path(percentEncoded: false))")
        print("WoW.exe size: \(report.exeInfo.fileSize) bytes")
        print("WoW.exe SHA-256: \(report.exeInfo.sha256)")
        print("PE arch: \(report.exeInfo.architecture.rawValue) | PE32+: \(report.exeInfo.isPE32Plus) | Subsystem: \(report.exeInfo.subsystem)")
        print("PE FileVersion: \(report.exeInfo.fileVersion ?? "none")")
        print("Build strings (@0x437C04 / @0x437BFC): \(report.buildStringAt0x437C04 ?? "n/a") / \(report.buildNumberAt0x437BFC ?? "n/a")")
        switch report.signatureDecision {
        case .matchedProfile(let profile):
            print("Matched profile: \(profile.displayName) (binary patches allowed: \(profile.binaryPatchesAllowed))")
        case .unknownBinary:
            print("Matched profile: NONE (binary patches OFF)")
        }
        print("Data MPQs (\(report.dataArchives.count)): \(report.dataArchives.joined(separator: ", "))")
        print("Locale folders: \(report.localeDirectories.isEmpty ? "none (flat Data/)" : report.localeDirectories.joined(separator: ", "))")
        print("realmlist.wtf: \(report.realmlistPreview ?? "missing")")
        print("Config.wtf realmList: \(report.configRealmList ?? "unset") | realmName: \(report.configRealmName ?? "unset")")
        print("VanillaFixes.exe: \(report.hasVanillaFixes) | d3d9.dll: \(report.hasD3D9) | dlls.txt: \(report.dllsTxtEntries.joined(separator: ", "))")
        print("Companions: \(report.companionFiles.isEmpty ? "none" : report.companionFiles.joined(separator: ", "))")
        if !report.warnings.isEmpty {
            print("\nWarnings:")
            for warning in report.warnings {
                print("  - \(warning)")
            }
        }
    }
}

struct ImportCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "import",
        abstract: "Import a clean local client folder (in-place read-only registration, or verified copy to --destination)."
    )

    @Argument(help: "Source client folder (never modified).")
    var source: String

    @Option(name: .long, help: "Optional destination folder (copies and verifies files; supports external SSDs).")
    var destination: String?

    mutating func run() throws {
        let srcURL = URL(fileURLWithPath: source)
        let result: ClientImporter.ImportResult
        if let destination {
            let dstURL = URL(fileURLWithPath: destination)
            result = try ClientImporter.copyClient(from: srcURL, to: dstURL) { done, total, rel in
                print("[\(done)/\(total)] \(rel)")
            }
        } else {
            result = try ClientImporter.importInPlace(sourceFolder: srcURL) { done, total, rel in
                print("[\(done)/\(total)] \(rel)")
            }
        }
        print("Imported \(result.manifest.entries.count) files (\(result.totalBytes) bytes) at \(result.clientRoot.path(percentEncoded: false)).")
        print("Copied files: \(result.copiedFiles) | Binary patches allowed: \(result.inspection.binaryPatchesAllowed)")
    }
}

struct InstallZipCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "install-zip",
        abstract: "Validate and install a user-supplied WoW client ZIP archive."
    )

    @Argument(help: "Path to the user-supplied .zip archive.")
    var archive: String

    @Option(name: .long, help: "Destination installation folder.")
    var destination: String

    @Flag(name: .long, help: "Run security pre-flight check only without extracting.")
    var preflightOnly = false

    mutating func run() throws {
        let zipURL = URL(fileURLWithPath: archive)
        if preflightOnly {
            let report = try ZipInstaller.preflight(archiveURL: zipURL)
            print("ZIP OK: \(report.entries.count) entries, \(report.totalUncompressedBytes) bytes uncompressed.")
            if let wrapper = report.strippedWrapperFolder {
                print("Single top-level folder detected: \(wrapper)")
            }
            return
        }
        let result = try ZipInstaller.install(archiveURL: zipURL, to: URL(fileURLWithPath: destination))
        print("Installed \(result.manifest.entries.count) files into \(result.clientRoot.path(percentEncoded: false)).")
    }
}

struct VerifyCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "verify",
        abstract: "Verify a managed client folder against its import-time SHA-256 manifest."
    )

    @Argument(help: "Path to the managed client directory.")
    var path: String

    mutating func run() throws {
        let root = URL(fileURLWithPath: path)
        let manifest = try IntegrityManifest.load(from: root)
        let report = try manifest.verify(in: root)
        print("Verified: \(report.verified.count) | Missing: \(report.missing.count) | Modified: \(report.modified.count) | Symlink violations: \(report.symlinkViolations.count) | Unexpected: \(report.unexpectedFiles.count)")
        for label in [
            ("Missing", report.missing),
            ("Modified", report.modified),
            ("Symlink violation", report.symlinkViolations),
            ("Unexpected (NOT deleted)", report.unexpectedFiles),
        ] where !label.1.isEmpty {
            print("\n\(label.0):")
            for item in label.1 { print("  - \(item)") }
        }
        if !report.baseIntegrityOK {
            throw ExitCode.failure
        }
    }
}

struct ServerCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "server",
        abstract: "Manage local server profiles stored in Tortoise's app support folder.",
        subcommands: [Add.self, List.self]
    )

    struct Add: ParsableCommand {
        static let configuration = CommandConfiguration(commandName: "add", abstract: "Add or update a server profile.")

        @Option(name: .long) var name: String
        @Option(name: .long) var host: String
        @Option(name: .long) var port: Int?
        @Option(name: .long) var client: String
        @Option(name: .long) var statusURL: String?
        @Flag(name: .long) var allowInsecureLocalStatus = false

        mutating func run() throws {
            let store = ServerProfileStore()
            var profiles = try store.load()
            let parsedStatus = statusURL.flatMap(URL.init(string:))
            let profile = ServerProfile(
                name: name,
                host: host,
                authPort: port,
                clientDirectory: URL(fileURLWithPath: client),
                statusEndpoint: parsedStatus,
                allowInsecureLocalStatus: allowInsecureLocalStatus
            )
            try profile.validate()
            profiles.removeAll { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            profiles.append(profile)
            try store.save(profiles)
            print("Saved server profile '\(profile.name)' -> \(profile.formattedAddress)")
        }
    }

    struct List: ParsableCommand {
        static let configuration = CommandConfiguration(commandName: "list", abstract: "List saved server profiles.")

        mutating func run() throws {
            let profiles = try ServerProfileStore().load()
            if profiles.isEmpty {
                print("No server profiles configured.")
                return
            }
            for p in profiles {
                print("- \(p.name): \(p.formattedAddress) (client: \(p.clientDirectory.path(percentEncoded: false)))")
            }
        }
    }
}

struct RealmlistCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "realmlist",
        abstract: "Audit, apply, or restore realmlist.wtf and WTF/Config.wtf realmList.",
        subcommands: [Audit.self, Apply.self, Restore.self]
    )

    struct Audit: ParsableCommand {
        @Argument var client: String
        mutating func run() throws {
            let report = try RealmlistManager.audit(in: URL(fileURLWithPath: client))
            print("realmlist.wtf: \(report.realmlistValue ?? "unset")")
            print("Config.wtf realmList: \(report.configRealmListValue ?? "unset")")
            print("Config.wtf realmName: \(report.configRealmNameValue ?? "unset")")
            print("patchlist directives: \(report.patchlistDirectives.isEmpty ? "none" : report.patchlistDirectives.joined(separator: "; "))")
            print("OctoWoW override detected: \(report.hasOctoOverride)")
        }
    }

    struct Apply: ParsableCommand {
        @Argument var client: String
        @Option(name: .long) var host: String
        @Option(name: .long) var port: Int?
        @Option(name: .long) var name: String = "Custom Server"
        mutating func run() throws {
            let root = URL(fileURLWithPath: client)
            let profile = ServerProfile(name: name, host: host, authPort: port, clientDirectory: root)
            let result = try RealmlistManager.apply(profile, to: root)
            print("Updated realmlist.wtf: \(result.updatedRealmlist) | Updated Config.wtf realmList: \(result.updatedConfigRealmList)")
            if !result.commentedOutPatchlists.isEmpty {
                print("Commented out patchlist directives: \(result.commentedOutPatchlists.joined(separator: "; "))")
            }
        }
    }

    struct Restore: ParsableCommand {
        @Argument var client: String
        mutating func run() throws {
            let restored = try RealmlistManager.restoreOriginalBackups(in: URL(fileURLWithPath: client))
            print(restored ? "Restored original backup(s)." : "No backups found to restore.")
        }
    }
}

struct RuntimeCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "runtime",
        abstract: "Inspect, install, or dry-run plan Apple Silicon Wine runtimes (Rosetta 2 / experimental FEX).",
        subcommands: [Status.self, Install.self, Plan.self]
    )

    struct Status: ParsableCommand {
        static let configuration = CommandConfiguration(commandName: "status", abstract: "Show host capabilities and installed runtime components.")

        mutating func run() throws {
            let caps = HostPlatform.currentCapabilities
            let installer = RuntimeInstaller()
            let rosetta = GameLauncher(runtime: .rosetta)
            let fex = GameLauncher(runtime: .fex)
            print("Host: Apple Silicon=\(caps.isAppleSilicon) | macOS=\(caps.macOSVersion) | Rosetta 2=\(caps.rosettaInstalled) | FEX supported=\(caps.fexSupported)")
            print("Rosetta Wine r17: \(installer.wineInstalled) (prefix ready: \(rosetta.prefixReady))")
            print("FEX Wine r18 (experimental): \(installer.fexInstalled) (prefix ready: \(fex.prefixReady))")
            let kit = installer.installedKitFiles().map(\.name)
            print("Kit files: \(kit.isEmpty ? "none" : kit.joined(separator: ", "))")
            print("Runtime download needed (Rosetta, wine only): \(installer.downloadSize(runtime: .rosetta, includeKit: false)) B")
            print("Runtime download needed (Rosetta, wine + kit): \(installer.downloadSize(runtime: .rosetta, includeKit: true)) B")
        }
    }

    struct Install: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "install", abstract: "Download and SHA-256-verify a pinned WoWSilicon Wine runtime.")

        @Option(name: .long, help: "Runtime: fex (experimental, macOS 26.5+).")
        var runtime: String = "fex"

        @Flag(name: .long, help: "Also download/extract optional WoWSilicon 3.2.2 kit (x87sidecar, winerosetta.dll, D9VK d3d9.dll).")
        var withKit = false

        mutating func run() async throws {
            guard let selected = WineRuntime(rawValue: runtime.lowercased()), selected == .fex else {
                throw ValidationError("Invalid --runtime value '\(runtime)'. Use fex..")
            }
            try RuntimeInstaller.validateHost(for: selected)
            let installer = RuntimeInstaller()
            switch selected {
            case .rosetta:
                try await installer.install(includeKit: withKit) { progress in
                    print("\(progress.step): \(progress.bytesDone)/\(progress.bytesTotal)")
                }
            case .fex:
                try await installer.installFEX { progress in
                    print("\(progress.step): \(progress.bytesDone)/\(progress.bytesTotal)")
                }
            }
            print("Installed \(selected.displayName).")
        }
    }

    struct Plan: ParsableCommand {
        static let configuration = CommandConfiguration(commandName: "plan", abstract: "Dry-run print the launch plan for a clean client without launching Wine.")

        @Argument var client: String
        @Option(name: .long) var runtime: String = "fex"
        @Option(name: .long) var renderer: String = "automatic"
        @Option(name: .long) var d9vk: String = "none"
        @Option(name: .long) var winerosetta: String = "none"
        @Flag(name: .long) var vanillaFixes = false
        @Flag(name: .long) var metalHud = false
        @Option(name: .long) var fps: Int = 0
        @Flag(name: .long) var battery = false

        mutating func run() throws {
            guard let selectedRuntime = WineRuntime(rawValue: runtime.lowercased()), selectedRuntime == .fex else {
                throw ValidationError("Invalid --runtime '\(runtime)'.")
            }
            guard let selectedRenderer = Renderer(rawValue: renderer.lowercased()) else {
                throw ValidationError("Invalid --renderer '\(renderer)'.")
            }
            guard let d9vkPolicy = parseD9VK(d9vk) else {
                throw ValidationError("Invalid --d9vk '\(d9vk)'. Use none, existing, or deploy.")
            }
            guard let wrPolicy = parseWineRosetta(winerosetta) else {
                throw ValidationError("Invalid --winerosetta '\(winerosetta)'. Use none or deploy.")
            }
            let root = URL(fileURLWithPath: client)
            let launcher = GameLauncher(runtime: selectedRuntime)
            let opts = LaunchOptions(
                renderer: selectedRenderer,
                d9vkPolicy: d9vkPolicy,
                wineRosettaPolicy: wrPolicy,
                useVanillaFixesIfPresent: vanillaFixes,
                clearWDBBeforeLaunch: false,
                serverProfile: nil
            )
            let prepared = try launcher.prepareClient(root, options: opts)
            let display = DisplayOptions(frameRateLimit: fps)
            let plan = launcher.plan(for: root, client: prepared, x87: .none, metalHUD: metalHud, display: display, onBattery: battery)
            print("Executable: \(plan.executable.path(percentEncoded: false))")
            print("Arguments: \(plan.arguments.joined(separator: " "))")
            print("Working dir: \(plan.workingDirectory.path(percentEncoded: false))")
            print("Resolved renderer: \(prepared.renderer.rawValue) | VanillaFixes: \(prepared.viaVanillaFixes)")
            for note in prepared.notes { print("Note: \(note)") }
            for key in ["WINEPREFIX", "WINEDLLOVERRIDES", "MTLD3D_CONFIG", "DXVK_ASYNC", "DXVK_FRAME_RATE", "VK_DRIVER_FILES", "MTL_HUD_ENABLED", "MTL_HUD_ALIGNMENT", "X87_SIDECAR_PATH", "FEX_HOSTFEATURES"] {
                if let val = plan.environment[key] {
                    print("ENV \(key)=\(val)")
                }
            }
        }
    }
}

struct LaunchCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "launch",
        abstract: "Prepare prefix/realmlist and launch a clean WoW client via Wine on Apple Silicon."
    )

    @Argument var client: String
    @Option(name: .long) var host: String?
    @Option(name: .long) var port: Int?
    @Option(name: .long) var serverName: String = "Local Server"
    @Option(name: .long) var runtime: String = "fex"
    @Option(name: .long) var renderer: String = "automatic"
    @Option(name: .long) var d9vk: String = "none"
    @Option(name: .long) var winerosetta: String = "none"
    @Flag(name: .long) var vanillaFixes = false
    @Flag(name: .long) var metalHud = false
    @Option(name: .long) var fps: Int = 0
    @Flag(name: .long) var noClearWdb = false

    mutating func run() async throws {
        guard let selectedRuntime = WineRuntime(rawValue: runtime.lowercased()), selectedRuntime == .fex else {
            throw ValidationError("Invalid --runtime '\(runtime)'.")
        }
        guard let selectedRenderer = Renderer(rawValue: renderer.lowercased()) else {
            throw ValidationError("Invalid --renderer '\(renderer)'.")
        }
        guard let d9vkPolicy = parseD9VK(d9vk) else {
            throw ValidationError("Invalid --d9vk '\(d9vk)'. Use none, existing, or deploy.")
        }
        guard let wrPolicy = parseWineRosetta(winerosetta) else {
            throw ValidationError("Invalid --winerosetta '\(winerosetta)'. Use none or deploy.")
        }
        try RuntimeInstaller.validateHost(for: selectedRuntime)
        let root = URL(fileURLWithPath: client)
        let installer = RuntimeInstaller()
        guard installer.isInstalled(runtime: selectedRuntime) else {
            throw RuntimeError.runtimeNotInstalled(selectedRuntime)
        }
        let launcher = GameLauncher(runtime: selectedRuntime)
        try await launcher.ensurePrefix()
        let x87 = await launcher.x87Engine()
        let profile = host.map { ServerProfile(name: serverName, host: $0, authPort: port, clientDirectory: root) }
        let prepared = try launcher.prepareClient(root, options: LaunchOptions(
            renderer: selectedRenderer,
            d9vkPolicy: d9vkPolicy,
            wineRosettaPolicy: wrPolicy,
            useVanillaFixesIfPresent: vanillaFixes,
            clearWDBBeforeLaunch: !noClearWdb,
            serverProfile: profile
        ))
        let display = DisplayOptions(frameRateLimit: fps)
        let plan = launcher.plan(
            for: root,
            client: prepared,
            x87: x87.engine,
            metalHUD: metalHud,
            display: display,
            onBattery: PowerSource.isOnBattery
        )
        let header = [
            "Tortoise \(LauncherIdentity.version)",
            "Runtime: \(selectedRuntime.displayName)",
            "Renderer: \(prepared.renderer.rawValue) | x87: \(x87.engine.rawValue) (\(x87.reason))",
            prepared.cacheLine,
        ] + prepared.notes
        let started = try await launcher.start(plan, header: header)
        print("Launched \(plan.arguments.joined(separator: " ")) (viaVanillaFixes: \(started.viaVanillaFixes)). Log: \(launcher.logURL.displayPath)")
        let status = await started.launcherExit.value
        print("Launcher process exited with status \(status).")
        if status != 0 {
            if let crash = launcher.crashReport(in: root, since: Date().addingTimeInterval(-120)) {
                print(crash)
            }
            throw ExitCode(status)
        }
    }
}

struct AddonsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "addons",
        abstract: "Manage addons and custom addon repositories decoupled from OctoWoW game services.",
        subcommands: [List.self, Install.self, Remove.self, Repos.self]
    )

    struct List: ParsableCommand {
        @Argument var client: String
        mutating func run() throws {
            let list = Addons.installed(in: URL(fileURLWithPath: client))
            if list.isEmpty {
                print("No addons installed.")
                return
            }
            for addon in list {
                let compat = addon.interface ?? "unknown"
                let repo = addon.gitRemote ?? "local"
                print("- \(addon.folder) (\(addon.title)) | version: \(addon.version ?? "n/a") | interface: \(compat) | git: \(repo)")
            }
        }
    }

    struct Install: AsyncParsableCommand {
        @Argument var client: String
        @Argument var gitURL: String
        @Option(name: .long) var branch: String?
        @Option(name: .long) var name: String?
        mutating func run() async throws {
            let installedName = try await Addons.install(
                gitURL: gitURL,
                branch: branch,
                name: name,
                in: URL(fileURLWithPath: client)
            )
            print("Installed addon '\(installedName)'.")
        }
    }

    struct Remove: ParsableCommand {
        @Argument var client: String
        @Argument var folder: String
        @Flag(name: .long, help: "Also move SavedVariables files for this addon to Trash.")
        var settings = false
        mutating func run() throws {
            let root = URL(fileURLWithPath: client)
            guard let addon = Addons.installed(in: root).first(where: { $0.folder.caseInsensitiveCompare(folder) == .orderedSame }) else {
                throw ValidationError("Addon '\(folder)' is not installed.")
            }
            let trashed = try Addons.remove(addon, in: root, settings: settings)
            print("Moved \(trashed.count) item(s) to Trash.")
        }
    }

    struct Repos: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "repos",
            abstract: "Manage custom addon catalog repositories (addon-repos.json).",
            subcommands: [RepoList.self, RepoAdd.self, RepoRemove.self]
        )

        struct RepoList: ParsableCommand {
            static let configuration = CommandConfiguration(commandName: "list")
            mutating func run() throws {
                let repos = try AddonRepositoryStore().load()
                if repos.isEmpty {
                    print("No custom addon repositories configured.")
                    return
                }
                for r in repos {
                    print("- [\(r.isEnabled ? "on" : "off")] \(r.id): \(r.name) (\(r.kind.rawValue)) -> \(r.url.absoluteString)")
                }
            }
        }

        struct RepoAdd: ParsableCommand {
            static let configuration = CommandConfiguration(commandName: "add")
            @Option(name: .long) var name: String
            @Option(name: .long) var url: String
            mutating func run() throws {
                guard let parsed = URL(string: url) else {
                    throw ValidationError("Invalid URL '\(url)'.")
                }
                let config = try AddonRepositoryConfig(name: name, url: parsed)
                try AddonRepositoryStore().add(config)
                print("Added addon repository '\(config.name)' (\(config.id)).")
            }
        }

        struct RepoRemove: ParsableCommand {
            static let configuration = CommandConfiguration(commandName: "remove")
            @Argument var id: String
            mutating func run() throws {
                try AddonRepositoryStore().remove(id: id)
                print("Removed addon repository '\(id)'.")
            }
        }
    }
}

struct PatchesCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "patches",
        abstract: "Manage optional custom MPQ patches (zero optional patches installed by default).",
        subcommands: [List.self, Import.self, Enable.self, Disable.self, Remove.self, Conflicts.self, Backups.self, Rollback.self]
    )

    struct List: ParsableCommand {
        @Argument var client: String
        mutating func run() throws {
            let patches = PatchManager.listPatches(in: URL(fileURLWithPath: client))
            if patches.isEmpty {
                print("No MPQ patches found in Data/.")
                return
            }
            for p in patches {
                let tag = p.isBaseClientProtected ? "base-protected" : (p.record != nil ? "managed" : "unmanaged")
                let state = p.isEnabled ? "enabled" : "disabled"
                print("- [\(state)] [\(tag)] \(p.diskFilename) (\(p.size) B)")
            }
        }
    }

    struct Import: ParsableCommand {
        @Argument var client: String
        @Argument var sourceMPQ: String
        @Option(name: .long, help: "Target filename matching patch-<slug>.mpq") var name: String
        @Option(name: .long) var title: String?
        @Option(name: .long) var description: String = ""
        @Option(name: .long) var version: String = "1.0.0"
        mutating func run() throws {
            let record = try PatchManager.importLocalPatch(
                from: URL(fileURLWithPath: sourceMPQ),
                filename: name,
                displayName: title,
                description: description,
                version: version,
                in: URL(fileURLWithPath: client)
            )
            print("Imported \(record.filename) (\(record.size) B, SHA-256: \(record.sha256)).")
        }
    }

    struct Enable: ParsableCommand {
        @Argument var client: String
        @Argument var filename: String
        mutating func run() throws {
            try PatchManager.setEnabled(true, filename: filename, in: URL(fileURLWithPath: client))
            print("Enabled \(filename).")
        }
    }

    struct Disable: ParsableCommand {
        @Argument var client: String
        @Argument var filename: String
        mutating func run() throws {
            try PatchManager.setEnabled(false, filename: filename, in: URL(fileURLWithPath: client))
            print("Disabled \(filename).")
        }
    }

    struct Remove: ParsableCommand {
        @Argument var client: String
        @Argument var filename: String
        mutating func run() throws {
            let backup = try PatchManager.remove(filename: filename, in: URL(fileURLWithPath: client))
            print("Removed \(filename) to Trash (backup ID: \(backup.id)).")
        }
    }

    struct Conflicts: ParsableCommand {
        @Argument var client: String
        mutating func run() throws {
            let conflicts = PatchManager.detectConflicts(in: URL(fileURLWithPath: client))
            if conflicts.isEmpty {
                print("No patch conflicts detected.")
                return
            }
            for c in conflicts {
                print("- [\(c.kind.rawValue)] \(c.patchFilename): \(c.message)")
            }
        }
    }

    struct Backups: ParsableCommand {
        @Argument var client: String
        mutating func run() throws {
            let backups = PatchManager.listBackups(in: URL(fileURLWithPath: client))
            if backups.isEmpty {
                print("No patch backups available.")
                return
            }
            for b in backups {
                print("- \(b.id): \(b.filename) (\(b.size) B, SHA-256: \(b.sha256))")
            }
        }
    }

    struct Rollback: ParsableCommand {
        @Argument var client: String
        @Argument var backupID: String
        mutating func run() throws {
            let record = try PatchManager.rollback(backupID: backupID, in: URL(fileURLWithPath: client))
            print("Rolled back \(record.filename) from backup \(backupID).")
        }
    }
}

struct FontCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "font",
        abstract: "Extract Friz Quadrata locally from the user's own Data/fonts.MPQ (never downloaded).",
        subcommands: [Extract.self]
    )

    struct Extract: ParsableCommand {
        @Argument var client: String
        mutating func run() throws {
            if let extracted = try GameFonts.extractFrizQuadrata(fromClientRoot: URL(fileURLWithPath: client), paths: LauncherPaths()) {
                print("Extracted font locally to \(extracted.displayPath).")
            } else {
                print("Data/fonts.MPQ not found in client folder; nothing extracted.")
            }
        }
    }
}

struct DiagnosticsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "diagnostics",
        abstract: "Print a redacted local diagnostics report (host capabilities, runtimes, optional client)."
    )

    @Option(name: .long) var client: String?

    mutating func run() throws {
        let snapshot = DiagnosticsSnapshot.collect(clientRoot: client.map(URL.init(fileURLWithPath:)))
        print(snapshot.formatted())
    }
}

private func parseD9VK(_ raw: String) -> D9VKPolicy? {
    switch raw.lowercased() {
    case "none": D9VKPolicy.none
    case "existing": .useExistingIfPinned
    case "deploy": .deployFromKit
    default: nil
    }
}

private func parseWineRosetta(_ raw: String) -> WineRosettaPolicy? {
    switch raw.lowercased() {
    case "none": WineRosettaPolicy.none
    case "deploy": .deployToMods
    default: nil
    }
}

struct UninstallCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "uninstall",
        abstract: "Remove Tortoise launcher data while preserving your game client folder by default."
    )

    @Option(name: .long) var client: String?
    @Flag(name: .long) var keepServers = false

    mutating func run() throws {
        let res = try ClientImporter.uninstallLauncherData(
            clientRoot: client.map(URL.init(fileURLWithPath:)),
            keepServersConfig: keepServers,
            deleteGameClient: false
        )
        print("Removed: \(res.removedPaths.count) path(s) | Restored realmlist: \(res.restoredRealmlist)")
        for kept in res.skippedPaths {
            print("Preserved game client: \(kept)")
        }
    }
}

import Metal
import AppKit
import Foundation
import Observation
import TortoiseCore

/// Central state and orchestration model for the Tortoise SwiftUI app.
/// Mirrors OctoMac's UX model while enforcing zero OctoWoW game coupling,
/// clean vanilla Turtle WoW `1.18.1-7272` defaults, and `TortoiseCore` safety checks.
@MainActor
@Observable
final class LauncherModel {
    enum Activity: Equatable {
        case idle
        case inspecting
        case importing(String)
        case verifying
        case preparing(String)
        case starting
        case playing
    }

    enum ClientHealth: Equatable {
        case noFolder
        case invalid(String)
        case ready(ClientInspectionReport)
    }

    struct Notice: Equatable {
        let title: String
        let detail: String?
        let revealURL: URL?
        let isError: Bool
    }

    /// Persisted user preferences (`UserDefaults`, zero hardcoded server IPs).
    private enum Keys {
        static let clientFolder = "clientFolder"
        static let selectedServerID = "selectedServerID"
        static let renderer = "fexRendererV2"
        static let useVanillaFixes = "useVanillaFixesIfPresent"
        static let clearWDB = "clearWDBBeforeLaunch"
        static let metalHUD = "metalHUD"
        static let displayOptions = "displayOptions"
        static let favoriteAddons = "favoriteAddons"
        static let checkLauncherUpdates = "checkLauncherUpdates"
        static let releaseFeedURL = "releaseFeedURL"
    }

    let paths = LauncherPaths()
    let serverStore: ServerProfileStore
    let addonRepoStore: AddonRepositoryStore
    let defaults = UserDefaults.standard

    // MARK: - Core State

    var clientFolder: URL? {
        didSet {
            defaults.set(clientFolder?.path(percentEncoded: false), forKey: Keys.clientFolder)
            if clientFolder != oldValue {
                launchProblem = nil
                helperTrial = nil
                modTrial = nil
                addonUpdates = []
                addonMessage = nil
                addonError = nil
            }
        }
    }
    var inspection: ClientInspectionReport?
    private var historyRevision = 0
    private func historyKey(_ folder: URL) -> String {
        "modHistory." + folder.standardizedFileURL.path
    }

    func history(in folder: URL) -> ModHistory {
        _ = historyRevision
        guard let data = defaults.data(forKey: historyKey(folder)),
              let value = try? JSONDecoder().decode(ModHistory.self, from: data) else { return ModHistory() }
        return value
    }

    func recordMods(_ session: ModSession, in folder: URL, result: ModHistory.Outcome) {
        var value = history(in: folder)
        value.record(session, outcome: result)
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: historyKey(folder))
            historyRevision += 1
        }
    }

    var modTrial: ModSession?
    var health: ClientHealth = .noFolder
    var activity: Activity = .idle
    var notice: Notice?
    var errorMessage: String?
    var lastStartedAt: Date?
    var gameIsRunning = false
    var vanillaSession = false
    var launchProblem: String?
    var waitingInBackground = false
    var quitRequested = false

    // MARK: - Server Profiles

    var servers: [ServerProfile] = []
    var selectedServerID: UUID? {
        didSet { defaults.set(selectedServerID?.uuidString, forKey: Keys.selectedServerID) }
    }
    var realmlistAudit: RealmlistManager.AuditReport?

    var selectedServer: ServerProfile? {
        servers.first { $0.id == selectedServerID } ?? servers.first
    }

    // MARK: - Runtime & Display

    let runtime: WineRuntime = .fex
    var renderer: Renderer {
        didSet { defaults.set(renderer.rawValue, forKey: Keys.renderer) }
    }
    var helperTrial: ClientInspectionReport?
    var useVanillaFixesIfPresent: Bool {
        didSet { defaults.set(useVanillaFixesIfPresent, forKey: Keys.useVanillaFixes) }
    }
    var clearWDBBeforeLaunch: Bool {
        didSet { defaults.set(clearWDBBeforeLaunch, forKey: Keys.clearWDB) }
    }
    var metalHUD: Bool {
        didSet { defaults.set(metalHUD, forKey: Keys.metalHUD) }
    }
    var displayOptions: DisplayOptions {
        didSet {
            if let data = try? JSONEncoder().encode(displayOptions) {
                defaults.set(data, forKey: Keys.displayOptions)
            }
        }
    }
    var hostCapabilities: HostPlatform.CapabilityReport = HostPlatform.currentCapabilities
    var wineFexInstalled = false
    var runtimeProgress: RuntimeProgress?

    // MARK: - Addons & Custom Repos

    var installedAddons: [InstalledAddon] = []
    var catalogAddons: [CatalogAddon] = []
    var addonRepos: [AddonRepositoryConfig] = []
    var addonRepoErrors: [String: String] = [:]
    var favoriteAddons: [FavoriteAddon] = [] {
        didSet {
            if let data = try? JSONEncoder().encode(favoriteAddons) {
                defaults.set(data, forKey: Keys.favoriteAddons)
            }
        }
    }
    var gitAvailable = false
    var addonUpdates: Set<String> = []
    var addonBusy = false
    var addonMessage: String?
    var addonError: String?

    // MARK: - Custom MPQ Patches

    var patches: [ManagedPatch] = []
    var patchConflicts: [PatchConflict] = []
    var patchBackups: [PatchBackup] = []
    var patchBusy = false
    var patchMessage: String?
    var patchError: String?

    // MARK: - Diagnostics & Optional Launcher Self-Update

    var diagnostics: DiagnosticsSnapshot?
    var collectingLogs = false
    var checkLauncherUpdates: Bool {
        didSet { defaults.set(checkLauncherUpdates, forKey: Keys.checkLauncherUpdates) }
    }
    var releaseFeedURLString: String {
        didSet { defaults.set(releaseFeedURLString, forKey: Keys.releaseFeedURL); availableRelease = nil; updateCheckStatus = "Feed changed. Check for updates." }
    }
    var availableRelease: LauncherReleaseInfo?
    var updateCheckStatus: String = "No update check yet."

    private var started = false
    private var watchTask: Task<Void, Never>?
    private var catalogRefreshTask: Task<Void, Never>?
    private var runtimeProgressGeneration: UInt64 = 0

    var mainDisplay: DisplayInfo? {
        guard let screen = NSScreen.screens.first else { return nil }
        let scale = screen.backingScaleFactor
        return DisplayInfo(
            pixelWidth: Int((screen.frame.width * scale).rounded()),
            pixelHeight: Int((screen.frame.height * scale).rounded()),
            pointWidth: Int(screen.frame.width.rounded()),
            pointHeight: Int(screen.frame.height.rounded())
        )
    }

    init() {
        self.serverStore = ServerProfileStore(fileURL: paths.serversFile)
        self.addonRepoStore = AddonRepositoryStore(fileURL: paths.addonReposFile)

        self.clientFolder = defaults.string(forKey: Keys.clientFolder).map { URL(filePath: $0, directoryHint: .isDirectory) }
        self.selectedServerID = defaults.string(forKey: Keys.selectedServerID).flatMap(UUID.init(uuidString:))

        self.renderer = defaults.string(forKey: Keys.renderer).flatMap(Renderer.init(rawValue:)) ?? .automatic
        self.useVanillaFixesIfPresent = defaults.bool(forKey: Keys.useVanillaFixes)
        self.clearWDBBeforeLaunch = defaults.object(forKey: Keys.clearWDB) as? Bool ?? false
        self.metalHUD = defaults.bool(forKey: Keys.metalHUD)
        self.displayOptions = defaults.data(forKey: Keys.displayOptions)
            .flatMap { try? JSONDecoder().decode(DisplayOptions.self, from: $0) } ?? Self.recommendedDisplay()
        self.favoriteAddons = defaults.data(forKey: Keys.favoriteAddons).map(FavoriteAddon.list(from:)) ?? []
        self.checkLauncherUpdates = defaults.bool(forKey: Keys.checkLauncherUpdates)
        self.releaseFeedURLString = defaults.string(forKey: Keys.releaseFeedURL) ?? LauncherIdentity.defaultReleaseFeed?.absoluteString ?? ""
    }

    // MARK: - Lifecycle

    func start() async {
        guard !started else { return }
        started = true
        loadServers()
        loadAddonRepos()
        refreshRuntimeStatus()
        await refreshClientStatus()
        activity = .inspecting
        let running = await GameLauncher.runtimesRunning(paths: paths)
        if !running.isEmpty {
            gameIsRunning = true
            activity = .playing
            watchRunningWine()
        } else {
            activity = .idle
        }
        await loadAddons()
        reloadPatches()
        refreshDiagnostics()
        if checkLauncherUpdates && !releaseFeedURLString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Task { await checkForLauncherUpdate() }
        }
    }

    func waitInBackground() {
        waitingInBackground = true
    }

    func returnFromBackground() {
        waitingInBackground = false
        refreshRuntimeStatus()
        refreshDiagnostics()
    }

    // MARK: - Client Management

    func chooseClientFolder(_ url: URL) async {
        guard !addonBusy, !patchBusy, activity == .idle else { return }
        clientFolder = url.standardizedFileURL
        errorMessage = nil
        notice = nil
        await refreshClientStatus()
        await loadAddons()
        reloadPatches()
        refreshDiagnostics()
    }

    func refreshClientStatus() async {
        guard let folder = clientFolder else {
            inspection = nil
            realmlistAudit = nil
            health = .noFolder
            return
        }
        if activity == .playing {
            let expected = selectedServer
            let audit = await Task.detached {
                try? RealmlistManager.audit(in: folder, expectedProfile: expected)
            }.value
            realmlistAudit = audit
            return
        }
        guard activity == .idle else { return }
        activity = .inspecting
        let expected = selectedServer
        let launcherPaths = paths
        let outcome = await Task.detached { () -> (ClientInspectionReport?, RealmlistManager.AuditReport?, String?) in
            do {
                let report = try ClientInspector.inspect(clientRoot: folder)
                let audit = try? RealmlistManager.audit(in: folder, expectedProfile: expected)
                _ = try? GameFonts.extractFrizQuadrata(fromClientRoot: folder, paths: launcherPaths)
                return (report, audit, nil)
            } catch {
                return (nil, nil, error.localizedDescription)
            }
        }.value
        if activity == .inspecting {
            activity = .idle
        }
        guard folder == clientFolder else { return }
        if let report = outcome.0 {
            inspection = report
            realmlistAudit = outcome.1
            health = .ready(report)
        } else {
            inspection = nil
            realmlistAudit = nil
            health = .invalid(outcome.2 ?? "Could not inspect selected folder.")
        }
    }

    func importInPlace() async {
        guard activity == .idle, !gameIsRunning, !addonBusy, !patchBusy, let folder = clientFolder else { return }
        activity = .importing("Registering client in place…")
        errorMessage = nil
        do {
            let result = try await Task.detached {
                try ClientImporter.importInPlace(sourceFolder: folder)
            }.value
            notice = Notice(
                title: "Client registered",
                detail: "\(result.manifest.entries.count) files hashed in \(LauncherIdentity.clientStateFolderName)/import-manifest.json (original files untouched).",
                revealURL: result.clientRoot,
                isError: false
            )
            activity = .idle
            await refreshClientStatus()
        } catch {
            errorMessage = error.localizedDescription
            activity = .idle
        }
    }

    func copyClient(to destination: URL) async {
        guard activity == .idle, !gameIsRunning, !addonBusy, !patchBusy, let source = clientFolder else { return }
        activity = .importing("Copying client…")
        errorMessage = nil
        do {
            let result = try await Task.detached {
                try ClientImporter.copyClient(from: source, to: destination)
            }.value
            clientFolder = result.clientRoot
            notice = Notice(
                title: "Client copied & verified",
                detail: "\(result.copiedFiles) files copied safely to \(result.clientRoot.displayPath). Original folder untouched.",
                revealURL: result.clientRoot,
                isError: false
            )
            activity = .idle
            await refreshClientStatus()
            await loadAddons()
            reloadPatches()
            refreshDiagnostics()
        } catch {
            errorMessage = error.localizedDescription
            activity = .idle
        }
    }

    func installFromZip(archive: URL, destination: URL) async {
        guard activity == .idle, !gameIsRunning, !addonBusy, !patchBusy else { return }
        activity = .importing("Validating & extracting ZIP…")
        errorMessage = nil
        do {
            let result = try await Task.detached {
                try ZipInstaller.install(archiveURL: archive, to: destination)
            }.value
            clientFolder = result.clientRoot
            notice = Notice(
                title: "ZIP installed",
                detail: "\(result.manifest.entries.count) files extracted and verified at \(result.clientRoot.displayPath).",
                revealURL: result.clientRoot,
                isError: false
            )
            activity = .idle
            await refreshClientStatus()
            await loadAddons()
            reloadPatches()
            refreshDiagnostics()
        } catch {
            errorMessage = error.localizedDescription
            activity = .idle
        }
    }

    func verifyClientIntegrity() async {
        guard activity == .idle, !gameIsRunning, !addonBusy, !patchBusy, let folder = clientFolder else { return }
        activity = .verifying
        errorMessage = nil
        do {
            let report = try await Task.detached { () -> IntegrityManifest.VerificationReport in
                let manifest = try IntegrityManifest.load(from: folder)
                return try manifest.verify(in: folder)
            }.value
            notice = Notice(
                title: report.baseIntegrityOK ? "Integrity verified" : "Integrity issues found",
                detail: "OK: \(report.verified.count) · Missing: \(report.missing.count) · Modified: \(report.modified.count) · Symlinks: \(report.symlinkViolations.count) · Unexpected (kept): \(report.unexpectedFiles.count)",
                revealURL: folder,
                isError: !report.baseIntegrityOK
            )
        } catch {
            errorMessage = error.localizedDescription
        }
        activity = .idle
    }

    func uninstallLauncherData(keepServers: Bool) async {
        guard activity == .idle, !gameIsRunning, !addonBusy, !patchBusy else { return }
        activity = .preparing("Removing launcher data…")
        let folder = clientFolder
        let paths = self.paths
        do {
            let res = try await Task.detached {
                try ClientImporter.uninstallLauncherData(
                    paths: paths,
                    clientRoot: folder,
                    keepServersConfig: keepServers,
                    deleteGameClient: false
                )
            }.value
            notice = Notice(
                title: "Launcher data removed",
                detail: "Removed \(res.removedPaths.count) launcher item(s). Your game client folder was preserved.",
                revealURL: folder,
                isError: false
            )
            activity = .idle
            loadServers()
            loadAddonRepos()
            refreshRuntimeStatus()
            await refreshClientStatus()
            await loadAddons()
            reloadPatches()
            refreshDiagnostics()
        } catch {
            activity = .idle
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Server Configuration & Realmlist

    func loadServers() {
        servers = (try? serverStore.load()) ?? []
        if selectedServerID == nil {
            selectedServerID = servers.first?.id
        }
    }

    func saveServer(_ profile: ServerProfile) throws {
        try profile.validate()
        var next = servers
        if let idx = next.firstIndex(where: { $0.id == profile.id }) {
            next[idx] = profile
        } else {
            next.append(profile)
        }
        try serverStore.save(next)
        servers = next
        selectedServerID = profile.id
        if let folder = clientFolder {
            realmlistAudit = try? RealmlistManager.audit(in: folder, expectedProfile: profile)
        }
    }

    func deleteServer(id: UUID) {
        var next = servers
        next.removeAll { $0.id == id }
        try? serverStore.save(next)
        servers = next
        if selectedServerID == id {
            selectedServerID = servers.first?.id
        }
        if let folder = clientFolder {
            realmlistAudit = try? RealmlistManager.audit(in: folder, expectedProfile: selectedServer)
        }
    }

    func applySelectedServerRealmlist(clearPatchlists: Bool = false) {
        guard activity == .idle, !gameIsRunning, !addonBusy, !patchBusy else { return }
        guard let folder = clientFolder, let profile = selectedServer else { return }
        do {
            let res = try RealmlistManager.apply(profile, to: folder, clearPatchlists: clearPatchlists)
            Task { await refreshClientStatus() }
            realmlistAudit = try? RealmlistManager.audit(in: folder, expectedProfile: profile)
            var notes = ["Applied \(profile.formattedAddress) to realmlist.wtf and WTF/Config.wtf."]
            if !res.commentedOutPatchlists.isEmpty {
                notes.append("Commented out \(res.commentedOutPatchlists.count) patchlist line(s).")
            }
            notice = Notice(title: "Realmlist updated", detail: notes.joined(separator: " "), revealURL: folder, isError: false)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func restoreOriginalRealmlist() {
        guard activity == .idle, !gameIsRunning, !addonBusy, !patchBusy else { return }
        guard let folder = clientFolder else { return }
        do {
            let restored = try RealmlistManager.restoreOriginalBackups(in: folder)
            Task { await refreshClientStatus() }
            realmlistAudit = try? RealmlistManager.audit(in: folder, expectedProfile: selectedServer)
            notice = Notice(
                title: restored ? "Backups restored" : "No backups found",
                detail: restored ? "Restored original realmlist.wtf / WTF/Config.wtf." : "Nothing was backed up yet.",
                revealURL: folder,
                isError: false
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Runtime & Play

    func refreshRuntimeStatus() {
        hostCapabilities = HostPlatform.currentCapabilities
        let installer = RuntimeInstaller(paths: paths)
        wineFexInstalled = installer.fexInstalled
    }

    static func recommendedDisplay() -> DisplayOptions {
        let device = MTLCreateSystemDefaultDevice()
        return DisplayOptions.recommended(
            memory: ProcessInfo.processInfo.physicalMemory,
            graphicsBudget: device?.recommendedMaxWorkingSetSize,
            chip: device?.name ?? "",
            refreshHz: NSScreen.main?.maximumFramesPerSecond ?? 60
        )
    }

    func applyGraphicsRecommendation() {
        let preset = Self.recommendedDisplay()
        displayOptions.retina = preset.retina
        displayOptions.frameRateLimit = preset.frameRateLimit
        displayOptions.limitOnBatteryOnly = preset.limitOnBatteryOnly
    }

    let graphicsDevice = MTLCreateSystemDefaultDevice()?.name ?? "Metal unavailable"
    var refreshHz: Int { NSScreen.main?.maximumFramesPerSecond ?? 60 }
    var performanceSummary: String {
        displayOptions.performanceSummary(renderer: renderer, onBattery: PowerSource.isOnBattery)
    }

    enum Maintenance: String, Identifiable {
        case repair = "Repair Runtime"
        case reset = "Reset Wine Environment"
        case remove = "Remove FEX Runtime"
        var id: String { rawValue }
    }

    func maintain(_ action: Maintenance) async {
        guard activity == .idle, !gameIsRunning else { return }
        activity = .preparing(action.rawValue)
        defer { activity = .idle; refreshRuntimeStatus(); refreshDiagnostics() }
        errorMessage = nil
        do {
            guard await GameLauncher.runtimesRunning(paths: paths).isEmpty else {
                throw RuntimeError.toolFailed("Wine", "Quit the game before maintenance.")
            }
            let installer = RuntimeInstaller(paths: paths)
            if action == .repair {
                try await installer.installFEX()
            } else {
                try installer.removeFEX(resetPrefix: action == .reset)
            }
            notice = Notice(title: action.rawValue, detail: action == .repair
                ? "Critical files verified." : "Play will recreate missing files.", revealURL: nil, isError: false)
        } catch { errorMessage = error.localizedDescription }
    }

    func play(direct: Bool = false) async {
        guard activity == .idle, !gameIsRunning, !addonBusy, !patchBusy, let folder = clientFolder else { return }
        let useLoader = !direct && useVanillaFixesIfPresent
        launchProblem = nil
        errorMessage = nil
        notice = nil
        do {
            try RuntimeInstaller.validateHost(for: runtime)
            let installer = RuntimeInstaller(paths: paths)
            guard MTLCreateSystemDefaultDevice() != nil else {
                throw RuntimeError.toolFailed("Graphics", "A Metal device is required.")
            }
            activity = .preparing(installer.fexInstalled ? "Verifying FEX…" : "Downloading FEX…")
            runtimeProgressGeneration &+= 1
            let progressGeneration = runtimeProgressGeneration
            do {
                try await installer.installFEX { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self, self.runtimeProgressGeneration == progressGeneration else { return }
                        self.runtimeProgress = progress
                    }
                }
                runtimeProgressGeneration &+= 1
                runtimeProgress = nil
                refreshRuntimeStatus()
            }

            let launcher = GameLauncher(paths: paths, runtime: runtime)
            if !launcher.prefixReady {
                activity = .preparing("Creating Wine prefix (first start only)…")
                try await launcher.ensurePrefix()
                runtimeProgress = nil
            }

            activity = .preparing(useLoader ? "Checking VanillaFixes and DLLs…" : "Preparing WoW.exe…")
            let x87 = await launcher.x87Engine()
            let expected = inspection.map { ModSession($0) }
            if useLoader, let expected, inspection?.hasVanillaFixes == true {
                let prior = history(in: folder)
                if prior.requiresTrial(expected), modTrial != expected {
                    throw RuntimeError.toolFailed("VanillaFixes", "Review the changed or failed configuration in Mods and allow one test launch.")
                }
            }
            let opts = LaunchOptions(
                renderer: renderer,
                useVanillaFixesIfPresent: useLoader,
                helperTrial: helperTrial,
                expectedMods: expected,
                clearWDBBeforeLaunch: clearWDBBeforeLaunch,
                serverProfile: selectedServer
            )
            helperTrial = nil
            modTrial = nil
            let prepared = try await Task.detached {
                try launcher.prepareClient(folder, options: opts)
            }.value

            var effective = displayOptions
            if let display = mainDisplay {
                effective.retina = effective.plan(for: display).retina ? .on : .off
                _ = try await launcher.matchDisplay(display, options: effective, for: folder)
            }

            activity = .starting
            let onBattery = PowerSource.isOnBattery
            let plan = launcher.plan(
                for: folder,
                client: prepared,
                x87: x87.engine,
                metalHUD: metalHUD,
                display: effective,
                onBattery: onBattery
            )
            let header = [
                "\(LauncherIdentity.appName) \(LauncherIdentity.version)",
                "Runtime: \(runtime.displayName)",
                "Renderer: \(prepared.renderer.rawValue) | x87: \(x87.engine.rawValue) (\(x87.reason))",
                effective.performanceSummary(renderer: prepared.renderer, onBattery: onBattery),
                prepared.cacheLine,
                prepared.viaVanillaFixes ? "Launch: VanillaFixes 1.5.3 · \(prepared.modSession?.files.dropFirst(2).count ?? 0) listed DLLs" : "Launch: WoW.exe directly",
            ] + prepared.notes

            let startedAt = Date()
            lastStartedAt = startedAt
            let started = try await launcher.start(plan, header: header)
            if let session = prepared.modSession { recordMods(session, in: folder, result: .started) }
            vanillaSession = started.viaVanillaFixes
            gameIsRunning = true
            quitRequested = false
            activity = .playing
            if !prepared.notes.isEmpty {
                notice = Notice(title: "Launch requested", detail: prepared.notes.joined(separator: "\n"), revealURL: launcher.logURL, isError: false)
            }
            watchTask?.cancel()
            watchTask = Task {
                let status = await started.launcherExit.value
                guard !Task.isCancelled else { return }
                if started.viaVanillaFixes && status != 0 && !quitRequested {
                    launchProblem = GameLauncher.vanillaExitMessage(status: status, elapsed: 0)
                }
                await waitUntilWineStops()
                guard !Task.isCancelled else { return }
                let crash = quitRequested ? nil : launcher.crashReport(in: folder, since: startedAt)
                launcher.recordSessionEnd(status: status, elapsed: Date().timeIntervalSince(startedAt),
                                          userQuit: quitRequested, crash: crash != nil)
                vanillaSession = false
                notice = nil
                if !quitRequested {
                    let exitReason = started.viaVanillaFixes
                        ? GameLauncher.vanillaExitMessage(status: status, elapsed: Date().timeIntervalSince(startedAt))
                        : (status == 0 ? nil : "WoW.exe exited with status \(status).")
                    launchProblem = crash ?? exitReason
                    if let session = prepared.modSession {
                        if status == GameLauncher.StartedGame.cancelledStatus && crash == nil {
                            recordMods(session, in: folder, result: .cancelled)
                        } else if status == 0 && crash == nil && exitReason != nil {
                            recordMods(session, in: folder, result: .unconfirmed)
                        } else {
                            recordMods(session, in: folder, result: launchProblem == nil ? .exited : .failed)
                        }
                    }
                    if let message = launchProblem {
                        errorMessage = message
                    }
                }
                gameIsRunning = false
                activity = .idle
                refreshDiagnostics()
            }
        } catch {
            runtimeProgressGeneration &+= 1
            runtimeProgress = nil
            launchProblem = error.localizedDescription
            try? GameLauncher(paths: paths, runtime: runtime).recordBlockedLaunch(error.localizedDescription, vanillaFixes: useLoader)
            errorMessage = error.localizedDescription
            activity = .idle
        }
    }

    func quitGame() {
        quitRequested = true
        Task {
            await GameLauncher(paths: paths, runtime: runtime).stopGame()
        }
    }

    func quitGameAndWait() async {
        watchTask?.cancel()
        watchTask = nil
        quitRequested = true
        await GameLauncher(paths: paths, runtime: runtime).stopGame()
        await waitUntilWineStops()
        vanillaSession = false
        gameIsRunning = false
        activity = .idle
    }

    private func watchRunningWine() {
        watchTask?.cancel()
        watchTask = Task {
            await waitUntilWineStops()
            guard !Task.isCancelled else { return }
            gameIsRunning = false
            activity = .idle
        }
    }

    private func waitUntilWineStops() async {
        var quiet = 0
        while quiet < 2 && !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(2))
            } catch {
                break
            }
            let running = await GameLauncher.runtimesRunning(paths: paths)
            quiet = running.isEmpty ? (quiet + 1) : 0
        }
    }

    // MARK: - Addons & Custom Repos

    func loadAddonRepos() {
        addonRepos = (try? addonRepoStore.load()) ?? []
    }

    func loadAddons() async {
        gitAvailable = await Addons.gitAvailable()
        if let folder = clientFolder {
            installedAddons = Addons.installed(in: folder)
        } else {
            installedAddons = []
        }
        await refreshAddonCatalogs()
    }

    func scheduleCatalogRefresh() {
        catalogRefreshTask?.cancel()
        catalogRefreshTask = Task {
            let store = addonRepoStore
            let result = await store.fetchAllCatalogs()
            guard !Task.isCancelled else { return }
            let custom = Set(result.addons.map(\.id))
            catalogAddons = result.addons + StarterAddon.all.map(\.entry).filter { !custom.contains($0.id) }
            addonRepoErrors = result.errorsByRepoID
        }
    }

    func refreshAddonCatalogs() async {
        scheduleCatalogRefresh()
        await catalogRefreshTask?.value
    }

    func addAddonRepo(name: String, url: URL) {
        addonError = nil
        do {
            let cfg = try AddonRepositoryConfig(name: name, url: url)
            try addonRepoStore.add(cfg)
            loadAddonRepos()
            scheduleCatalogRefresh()
        } catch {
            addonError = error.localizedDescription
        }
    }

    func removeAddonRepo(id: String) {
        do { try addonRepoStore.remove(id: id) } catch { addonError = error.localizedDescription; return }
        loadAddonRepos()
        scheduleCatalogRefresh()
    }

    func toggleAddonRepo(id: String, enabled: Bool) {
        do { try addonRepoStore.setEnabled(id: id, isEnabled: enabled) } catch { addonError = error.localizedDescription; return }
        loadAddonRepos()
        scheduleCatalogRefresh()
    }

    func installAddon(gitURL: String, branch: String? = nil, name: String? = nil) async {
        guard !addonBusy, !gameIsRunning, activity == .idle, !patchBusy, let folder = clientFolder else {
            addonError = "Wait for the game or current operation to finish."
            return
        }
        addonBusy = true
        addonMessage = nil
        addonError = nil
        do {
            let installedName: String
            if !gitAvailable, let snapshot = StarterAddon.match(gitURL, branch: branch) {
                try await snapshot.install(in: folder)
                installedName = snapshot.name
            } else {
                installedName = try await Addons.install(gitURL: gitURL, branch: branch, name: name, in: folder)
            }
            installedAddons = Addons.installed(in: folder)
            addonMessage = "Installed \(installedName)."
        } catch {
            addonError = error.localizedDescription
        }
        addonBusy = false
    }

    func checkAddonUpdates() async {
        guard !addonBusy, !gameIsRunning, activity == .idle, !patchBusy, let folder = clientFolder else {
            addonError = "Wait for the game or current operation to finish."
            return
        }
        addonBusy = true
        addonMessage = nil
        addonError = nil
        var found: Set<String> = []
        var failures: [String] = []
        let candidates = installedAddons.filter(\.canUpdate)
        for addon in candidates {
            do {
                if try await Addons.hasUpdate(addon, in: folder) { found.insert(addon.id) }
            } catch { failures.append("\(addon.folder): \(error.localizedDescription)") }
        }
        addonUpdates = found
        if !failures.isEmpty { addonError = failures.joined(separator: "\n") }
        addonMessage = candidates.isEmpty ? "No Git checkouts to update." :
            "Checked \(candidates.count - failures.count) of \(candidates.count) Git addons. \(found.count) updates available."
        addonBusy = false
    }

    func updateAddon(_ addon: InstalledAddon) async {
        guard !addonBusy, !gameIsRunning, activity == .idle, !patchBusy, let folder = clientFolder else {
            addonError = "Wait for the game or current operation to finish."
            return
        }
        addonBusy = true
        addonMessage = nil
        addonError = nil
        do {
            let report = try await Addons.update(addon, in: folder)
            installedAddons = Addons.installed(in: folder)
            addonUpdates.remove(addon.id)
            var msg = "Updated \(addon.folder)."
            if !report.edited.isEmpty { msg += " Moved \(report.edited.count) edited file(s) to Trash." }
            addonMessage = msg
        } catch {
            addonError = error.localizedDescription
        }
        addonBusy = false
    }

    func updateAllAddons(_ addons: [InstalledAddon]) async {
        guard !addonBusy, !gameIsRunning, activity == .idle, !patchBusy, let folder = clientFolder else {
            addonError = "Wait for the game or current operation to finish."
            return
        }
        let targets = addons.filter { addonUpdates.contains($0.id) }
        guard !targets.isEmpty else { return }
        addonBusy = true
        addonMessage = nil
        addonError = nil
        var updatedCount = 0
        var editedCount = 0
        var failures: [String] = []
        for addon in targets {
            do {
                let report = try await Addons.update(addon, in: folder)
                addonUpdates.remove(addon.id)
                updatedCount += 1
                editedCount += report.edited.count
            } catch {
                failures.append("\(addon.folder): \(error.localizedDescription)")
            }
        }
        installedAddons = Addons.installed(in: folder)
        if !failures.isEmpty {
            addonError = failures.joined(separator: "\n")
        }
        var msg = "Updated \(updatedCount) of \(targets.count) addon(s)."
        if editedCount > 0 { msg += " Moved \(editedCount) edited file(s) to Trash." }
        addonMessage = msg
        addonBusy = false
    }

    func removeAddon(_ addon: InstalledAddon, removeSettings: Bool) {
        guard !addonBusy, !gameIsRunning, activity == .idle, !patchBusy, let folder = clientFolder else {
            addonError = "Wait for the game or current operation to finish."
            return
        }
        addonMessage = nil
        addonError = nil
        do {
            _ = try Addons.remove(addon, in: folder, settings: removeSettings)
            installedAddons = Addons.installed(in: folder)
            addonUpdates.remove(addon.id)
            addonMessage = "Moved \(addon.folder) to Trash."
        } catch {
            addonError = error.localizedDescription
        }
    }

    func toggleFavorite(_ favorite: FavoriteAddon) {
        favoriteAddons.toggle(favorite)
    }

    // MARK: - Custom MPQ Patches

    func reloadPatches() {
        guard let folder = clientFolder else {
            patches = []
            patchConflicts = []
            patchBackups = []
            return
        }
        patches = PatchManager.listPatches(in: folder)
        patchConflicts = PatchManager.detectConflicts(in: folder)
        patchBackups = PatchManager.listBackups(in: folder)
    }

    func importPatch(from sourceURL: URL, filename: String, title: String, description: String, version: String) {
        guard activity == .idle, !gameIsRunning, !addonBusy, !patchBusy, let folder = clientFolder else { return }
        patchBusy = true
        patchError = nil
        do {
            let rec = try PatchManager.importLocalPatch(
                from: sourceURL,
                filename: filename,
                displayName: title.isEmpty ? nil : title,
                description: description,
                version: version.isEmpty ? "1.0.0" : version,
                in: folder
            )
            patchMessage = "Imported \(rec.filename) (\(rec.size) B)."
            reloadPatches()
        } catch {
            patchError = error.localizedDescription
        }
        patchBusy = false
    }

    func setPatchEnabled(_ enabled: Bool, filename: String) {
        guard activity == .idle, !gameIsRunning, !addonBusy, !patchBusy, let folder = clientFolder else { return }
        patchError = nil
        do {
            try PatchManager.setEnabled(enabled, filename: filename, in: folder)
            reloadPatches()
        } catch {
            patchError = error.localizedDescription
        }
    }

    func removePatch(filename: String) {
        guard activity == .idle, !gameIsRunning, !addonBusy, !patchBusy, let folder = clientFolder else { return }
        patchError = nil
        do {
            let backup = try PatchManager.remove(filename: filename, in: folder)
            patchMessage = "Moved \(filename) to Trash (backup: \(backup.id))."
            reloadPatches()
        } catch {
            patchError = error.localizedDescription
        }
    }

    func rollbackPatch(backupID: String) {
        guard activity == .idle, !gameIsRunning, !addonBusy, !patchBusy, let folder = clientFolder else { return }
        patchError = nil
        do {
            let rec = try PatchManager.rollback(backupID: backupID, in: folder)
            patchMessage = "Restored \(rec.filename) from backup."
            reloadPatches()
        } catch {
            patchError = error.localizedDescription
        }
    }

    // MARK: - Diagnostics & Self-Update

    func refreshDiagnostics() {
        diagnostics = DiagnosticsSnapshot.collect(paths: paths, clientRoot: clientFolder, inspection: inspection)
    }

    func showLaunchLog() {
        let logURL = GameLauncher(paths: paths, runtime: runtime).logURL
        if FileManager.default.fileExists(atPath: logURL.path(percentEncoded: false)) {
            NSWorkspace.shared.open(logURL)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([paths.logsDirectory])
        }
    }

    func exportRedactedDiagnostics() {
        collectingLogs = true
        refreshDiagnostics()
        let text = (diagnostics?.formatted() ?? "No diagnostics available.") + "\nNext launch: " + performanceSummary
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Tortoise-diagnostics.txt"
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try Data(text.utf8).write(to: url, options: .atomic)
                notice = Notice(title: "Diagnostics saved", detail: "Saved redacted report to \(url.displayPath).", revealURL: url, isError: false)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        collectingLogs = false
    }

    func checkForLauncherUpdate() async {
        let trimmed = releaseFeedURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else {
            updateCheckStatus = "Self-updates disabled (no feed configured)"
            availableRelease = nil
            return
        }
        do {
            try SelfUpdatePolicy.validateFeedURL(url)
            let config = URLSessionConfiguration.tortoiseDefault
            let session = URLSession(configuration: config, delegate: HTTPSRedirectGuard(), delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            availableRelease = nil
            let (bytes, response) = try await session.bytes(from: url)
            var data = Data()
            for try await byte in bytes {
                guard data.count < 1 << 20 else { throw SelfUpdatePolicyError.malformedRelease }
                data.append(byte)
            }
            guard trimmed == releaseFeedURLString.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                updateCheckStatus = "Release feed returned non-200 response."
                return
            }
            let release = try SelfUpdatePolicy.parseGitHubRelease(fromJSON: data)
            if url == LauncherIdentity.defaultReleaseFeed {
                guard release.isOfficialDMG, release.pageURL.absoluteString == "\(LauncherIdentity.repositoryURL.absoluteString)/releases/tag/\(release.tag)" else {
                    throw SelfUpdatePolicyError.malformedRelease
                }
            }
            guard try SelfUpdatePolicy.isNewer(release.tag) else {
                updateCheckStatus = "No newer stable version available."
                return
            }
            if release.isOfficialDMG && notice == nil {
                notice = Notice(title: "Tortoise \(release.tag) available", detail: "Open Settings → Launcher Updates to download the DMG.", revealURL: nil, isError: false)
            }
            availableRelease = release
            updateCheckStatus = "Latest release: \(release.tag)"
        } catch {
            updateCheckStatus = error.localizedDescription
            availableRelease = nil
        }
    }
}

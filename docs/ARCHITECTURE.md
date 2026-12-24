# Architecture

Target architecture for the standalone, open-source Apple Silicon macOS launcher derived from OctoMac (`upstream/octomac` @ `248bb41`, `OctoMacLauncher 0.1.17`) and referencing WoWSilicon (`https://github.com/WoWSilicon/WoWSilicon`).

---

## 1. Architectural Principles

1. **Preserve working foundations**: Keep OctoMac's Swift 6 / macOS 15+ SwiftPM architecture with zero third-party dependencies in the core library (`upstream/octomac/Package.swift:1-31`).
2. **Hard isolation from OctoWoW game services**: No game client download, manifest sync, automatic game update, patch-list sync, executable replacement, client repair, realm status scraper, forum news scraper, or server redirect reaches OctoWoW.
3. **Local-source authoritative client**: The user's clean Turtle WoW 1.18.1 client (folder or ZIP) is imported read-only and never mutated in place.
4. **Protocol boundaries for all external integrations**: Addons, optional launcher self-updates, optional server status checks, and future custom patch repositories sit behind clean protocols injected via configuration.
5. **Safety by default**: Unverified executable patches, unverified DLL mods, and custom MPQs all default to OFF.
6. **Upstream syncability**: Keep `upstream/octomac/` strictly read-only and isolate project-specific branding, server profiles, client import, and custom patch logic from reusable runtime/utility modules.

---

## 2. Target Module Graph

```mermaid
flowchart TD
    UI["TortoiseApp (SwiftUI, macOS 15+, 14 files)"] --> Core["TortoiseCore (Swift 6, zero external deps, 30 files)"]
    CLI["tortoise CLI (swift-argument-parser)"] --> Core

    subgraph CoreModules["TortoiseCore Subsystems"]
        Client["Client Management\n(ClientInspector, ClientImporter,\nZipInstaller, IntegrityManifest,\nSafeFS)"]
        Server["Server & Realmlist\n(ServerProfile, RealmlistManager,\nRealmSnapshot, OctoIsolation)"]
        Runtime["Apple Silicon Runtime\n(RuntimeConfig, RuntimeInstaller,\nGameLauncher, DisplayMatch,\nMacCrashReport)"]
        Mods["Mods & Community\n(DllsTxt, Community,\nPEInspector, ExeSignatureGate)"]
        Addons["Addons\n(Addons, AddonCheckout,\nAddonInfo, FavoriteAddons,\nCommunity.StarterAddon)"]
        Patches["Custom MPQ Patches\n(MPQ, PatchManager)"]
        Updates["Optional Self-Update\n(SelfUpdatePolicy)"]
        Util["Core Utilities\n(NetworkDownloader, ToolRunner,\nLogRedactor, DiagnosticsReport)"]
    end

    Core --> Client
    Core --> Server
    Core --> Runtime
    Core --> Mods
    Core --> Addons
    Core --> Patches
    Core --> Updates
    Core --> Util

    Runtime -->|"FEX (0.3.0 default, macOS 26.5+)\nMTLd3D / DXVK 3.1.1 + KosmicKrisp"| Game["Turtle WoW 1.18.1 Client\n(User-supplied copy)"]
    Addons -.->|"HTTPS git / JSON catalog /\npinned codeload snapshots"| AddonRepos["Public, Starter & Custom Addon Repos"]
    Updates -.->|"Optional HTTPS release feed\n(GitHub releases/latest)"| OwnReleases["Ildourol/tortoise-mac Releases"]
    Server -.->|"Optional opt-in RealmSnapshot\n(user-configured)"| UserServer["User Server (<server-host>)"]
```

---

## 3. Mapping from Upstream `OctoMacLauncher` to Tortoise `0.3.0` (`eff9980`)

| Layer | Upstream (`upstream/octomac/`) | Tortoise `0.3.0` (`Package.swift`) |
|---|---|---|
| **Core Library** | `OctoCore` (30 Swift files, zero third-party deps) | **`TortoiseCore`** (30 Swift files in `Sources/TortoiseCore/`, zero third-party deps): includes `ClientInspector`, `ClientImporter`, `ZipInstaller`, `ServerProfile` (`RealmSnapshot`), `RealmlistManager`, `PatchManager`, `Community` (`StarterAddon`, `CommunityMod`, `ClientTweak`), `OctoIsolation`, `SafeFS`, `RuntimeConfig`, `RuntimeInstaller`, `GameLauncher`. |
| **GUI App** | `OctoMacLauncher` (15 SwiftUI files) | **`TortoiseApp`** (14 SwiftUI files in `Sources/Tortoise/`, installed as `Tortoise.app/Contents/MacOS/Tortoise`): 10 sidebar screens (`Play, Addons, Mods, Patches, Tweaks, Display, Settings, Server, Diagnostics, About` — `⌘1`–`⌘0`), `TweaksView.swift` (non-binary `Config.wtf` allowlist), `LauncherModel` (`runtime = .fex`, `fexRendererV2`). |
| **CLI** | `octo` (`Sources/octo/Octo.swift`) | **`tortoise`** (`Sources/TortoiseCLI/TortoiseCLI.swift`, `swift-argument-parser`): local `inspect`, `import`, `verify`, `realmlist`, `patch`, `runtime`, `addon`, `mod`, `tweak` commands. |
| **Build & Release** | `scripts/*.sh`, `scripts/*.swift` | `scripts/build-app.sh` & `scripts/package-release.sh` (`hdiutil verify`, leak check, `.sha256`), `.github/workflows/release.yml` (`VERSION` `0.3.0`, bundle ID `org.tortoise.launcher`). |
| **Tests** | `OctoCoreTests` (21 files, 221 `@Test` functions) | **`TortoiseCoreTests`** (9 files, 66 `@Test` functions @ `eff9980`, offline `StubServer`/`StubURLProtocol` + env-gated `liveCommunity` and `liveFEXSetup`). |

---

## 4. Boundary Rules & Data Separation

### 4.1 Three Independent Update Domains
Upstream `UpdateMonitor` / `LauncherModel` already keep game updates, launcher self-updates, and mod/addon checks somewhat distinct, yet share Octo infrastructure and UI panels. Target architecture enforces strict separation:

1. **Game client files (`WoW.exe`, `Data/`, base client)**: **Never updated by external services.** Managed solely by user local import, verification against import-time SHA-256 manifest, and user-initiated repair from their own source.
2. **Addons & optional mods**: Managed explicitly via `AddonService` (public JSON catalog + custom addon repos + HTTPS git URLs) and `ModReleases` (only verified/enabled mods). Never allowed to mutate `WoW.exe`, `Data/`, or `realmlist.wtf`.
3. **Launcher self-updates**: Optional `SelfUpdatePolicy` targeting **`https://api.github.com/repos/Ildourol/tortoise-mac/releases/latest`** (`LauncherIdentity.swift`), independently toggleable, verified by SHA-256 + code signature, disabled safely when turned off.

### 4.2 State Directories (`LauncherPaths` & `.tortoise/`)
Tortoise stores launcher state outside the client in `~/Library/Application Support/Tortoise/` (`LauncherIdentity.swift`) and inside the client in `.tortoise/`:

- **App Support (`~/Library/Application Support/Tortoise/`)**:
  - `Runtime/` (`wine-fex-r18/`, legacy `wine-r17/`, `kit/`)
  - `Prefix/` (legacy Rosetta) and `Prefix-FEX/` (arm64 Wine prefix with `.tortoise-ready` marker)
  - `Home/` (`WINEHOME`, keeping `$HOME/Wine` out of user's home directory)
  - `Downloads/`, `Logs/`, `Updates/`, `Fonts/` (extracted locally from player's `Data/fonts.MPQ`)
  - `servers.json` (user server profiles — never committed or synced externally) and `addon-repos.json`
- **Inside Managed Client Folder (`<Client>/.tortoise/`)**:
  - `import-manifest.json` (SHA-256 baseline computed at import)
  - `backups/` (`realmlist.wtf` original backup, `Config.wtf` touched-key backup, `mods/` backups including `.previous` DLLs and `dlls.txt` snapshots)
  - `patches.json` (custom MPQ metadata & checksums)
  - `incoming/` (atomic staging directory)

---

## 5. Key Architectural Decisions Linked

See [DECISIONS.md](DECISIONS.md) for ADRs:
- `ADR-001` Keep `OctoCore` Swift 6 / macOS 15+ zero-dependency design
- `ADR-002` Rebrand & separate launcher identity (values pending `DEC-01`)
- `ADR-003` Local-only client source; eliminate OctoWoW game services
- `ADR-004` Whole-file SHA-256 build signature gate for all executable/DLL binary patches
- `ADR-005` Decouple addon integration & disable hidden `WKWebView` anti-bot scraping
- `ADR-006` Zero optional MPQs by default; generic `PatchManager`
- `ADR-007` Runtime pinning, HTTPS-only, and LGPL non-mirroring for FEX arm64
- `ADR-008` Preserve original client and back up realmlist/Config.wtf before mutation
- `ADR-009` Offline-first Swift Testing harness with env-gated real-client tests
- `ADR-010` Separate `LauncherCore` UI models by domain (split `LauncherModel.swift`)

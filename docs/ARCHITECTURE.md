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
    UI["LauncherApp (SwiftUI, macOS 15+)"] --> Core["LauncherCore (Swift 6, zero external deps)"]
    CLI["LauncherCLI (swift-argument-parser)"] --> Core

    subgraph CoreModules["LauncherCore Subsystems"]
        Client["Client Management\n(ClientFolder, ClientInspector,\nClientImporter, ZipInstaller,\nIntegrityManifest, Trash)"]
        Server["Server & Realmlist\n(ServerProfile, RealmlistManager,\nServerStatusProvider)"]
        Runtime["Apple Silicon Runtime\n(LauncherHome, RuntimeInstaller,\nGameLauncher, DisplayMatch,\nMacCrashReport)"]
        Mods["Mods & Binary Gating\n(DllsTxt, ModReleases, DllMods,\nPEVersion, ExeSignatureGate)"]
        Addons["Addons\n(AddonService, AddonCheckout,\nAddonInfo, FavoriteAddons,\nCustomRepoProvider)"]
        Patches["Custom MPQ Patches\n(MPQ, PatchManager,\nPatchCatalogProvider)"]
        Updates["Optional Self-Update\n(SelfUpdate, ReleaseFeedProvider)"]
        Util["Core Utilities\n(Networking, Tools, LogBundle,\nBencode, PieceVerifier)"]
    end

    Core --> Client
    Core --> Server
    Core --> Runtime
    Core --> Mods
    Core --> Addons
    Core --> Patches
    Core --> Updates
    Core --> Util

    Runtime -->|"Wine / Rosetta 2 / FEX\nMTLd3D / D9VK / x87sidecar"| Game["Turtle WoW 1.18.1 Client\n(User-supplied copy)"]
    Addons -.->|"HTTPS git / JSON catalog\n(decoupled from game services)"| AddonRepos["Public & Custom Addon Repos"]
    Updates -.->|"Optional HTTPS release feed\n(disabled when unset)"| OwnReleases["Project Release Repo (TBD)"]
    Server -.->|"Optional status endpoint\n(user-configured)"| UserServer["User Server (<server-host>)"]
```

---

## 3. Mapping from Upstream `OctoMacLauncher` to Target Architecture

| Upstream Layer | Current Files (`upstream/octomac/`) | Target Disposition |
|---|---|---|
| **Core Library** (`OctoCore`) | 30 Swift files, zero third-party deps | **Reuse & reorganize**: keep working codecs/readers/helpers; disable/replace OctoWoW game-service modules; add `ClientInspector`, `ClientImporter`, `ZipInstaller`, `ServerProfile`, `RealmlistManager`, `PatchManager`. |
| **GUI App** (`OctoMacLauncher`) | 15 SwiftUI files; `LauncherModel.swift` is ~1,422 lines | **Reuse shell + split model**: keep `Theme.swift` and `DisplayView.swift`; rebrand views; disable `OctoSite.swift` & `AnnouncementsMonitor.swift`; replace `RealmStatusMonitor.swift`; add Client Installation, Server Configuration, Runtime Selection, Diagnostics, and About & Credits screens. |
| **CLI** (`octo`) | `Sources/octo/Octo.swift` (`swift-argument-parser 1.8.2`) | **Modify**: replace `manifest`/`sync` OctoWoW commands with local `inspect`, `import`, `verify`, `realmlist`, `patch` commands while keeping offline utilities. |
| **Build & Release** | `scripts/*.sh`, `scripts/*.swift` | **Modify / Replace**: keep `build-app.sh` / `package-release.sh` patterns (`ditto`, UTC zip, leak check, SHA-256); rename bundle ID & signing identity; add DMG packaging, Developer ID signing, hardened runtime, and notarization docs; disable `publish-mirror.swift` unless own LGPL-compliant mirror is created. |
| **Tests** (`OctoCoreTests`) | 21 files, 221 `@Test` functions (Swift Testing, `StubServer`) | **Reuse harness + expand**: keep `TestSupport.swift` offline pattern; update fixtures to remove Octo branding; add import/ZIP/realmlist/Octo-isolation/custom-MPQ regression tests. |

> Note: Exact target Swift package/module/bundle names are **TBD** (pending `DEC-01` in [TASKS.md](../TASKS.md) and [DECISIONS.md](DECISIONS.md)).

---

## 4. Boundary Rules & Data Separation

### 4.1 Three Independent Update Domains
Upstream `UpdateMonitor` / `LauncherModel` already keep game updates, launcher self-updates, and mod/addon checks somewhat distinct, yet share Octo infrastructure and UI panels. Target architecture enforces strict separation:

1. **Game client files (`WoW.exe`, `Data/`, base client)**: **Never updated by external services.** Managed solely by user local import, verification against import-time SHA-256 manifest, and user-initiated repair from their own source.
2. **Addons & optional mods**: Managed explicitly via `AddonService` (public JSON catalog + custom addon repos + HTTPS git URLs) and `ModReleases` (only verified/enabled mods). Never allowed to mutate `WoW.exe`, `Data/`, or `realmlist.wtf`.
3. **Launcher self-updates**: Optional `SelfUpdate` targeting **this project's own future HTTPS release repository** (`TBD`), independently toggleable, verified by SHA-256 + code signature, disabled safely when no feed URL is configured.

### 4.2 State Directories (Target Design)
Upstream stores launcher state outside the client in `~/Library/Application Support/OctoMacLauncher/` (`LauncherHome.swift:12-15`) and inside the client in `.octomaclauncher/` (`ClientFolder.swift`). Target preserves this clean two-tier split (exact renamed folder names `TBD` per `DEC-01`):

- **App Support (`<LauncherAppSupport>/`)**:
  - `Runtime/` (`wine-r17/`, `wine-fex-r18/`, `kit/`)
  - `Prefix/` and `Prefix-FEX/` (separate Wine prefixes — arm64 Wine cannot share an x86_64 prefix, `LauncherHome.swift:39-47`)
  - `Home/` (`WINEHOME`, keeping `$HOME/Wine` out of user's home directory)
  - `Downloads/`, `Logs/`, `Updates/`, `Fonts/` (extracted locally from player's `Data/fonts.MPQ`)
  - `servers.json` (user server profiles — never committed or synced externally)
- **Inside Managed Client Folder (`<Client>/<state-dir>/`)**:
  - `import-manifest.json` (SHA-256 baseline computed at import)
  - `backups/` (`realmlist.wtf` original backup, `Config.wtf` touched-key backup, patch backups)
  - `patches.json` (custom MPQ metadata & checksums)
  - `incoming/` (atomic staging directory using unambiguous keys, fixing `/` → `__` flattening)
  - `previous/` (previous DLL mod copies for rollback)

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

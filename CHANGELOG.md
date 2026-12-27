# Changelog

## 0.4.5 (unreleased)

Recognize the tweaked 1.18.1 build 7272 client by exact size and SHA-256. Report the client profile and both VanillaFixes components in diagnostics.

## 0.4.4 (unreleased)

Show launch errors above Play, capture blocked attempts and early exits, and offer direct launch for one session. FEX now lets VanillaFixes resolve the default game path.

## 0.4.3 (unreleased)

Added local VanillaFixes session history, change detection, PE import inspection and a live official 1.5.3 preflight test.

## 0.4.2 (unreleased)

Added local DLL inspection, reversible load-list controls and FEX preflight checks. VanillaFixes on FEX now requires the matching 1.5.3 loader and patcher.

All notable changes to this project will be documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and future releases will follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.4.1]

- Preserve patchlists on Play, confirm server repairs and validate original backups.
- Check DLL conflicts before VanillaFixes launches and report local executable changes separately from publisher verification.
- Make client actions adaptive, confirm copy destinations and offer optional startup checks for stable releases.

## [0.4.0]

- Show inspection warnings on Play and Diagnostics. Add four graphics presets and frame budget summaries. Reuse client inspections and avoid a full executable copy when parsing PE metadata.

- Add chip-aware Retina and FPS presets, raw mouse input, DXVK cursor sizing, shader caching and frame pacing. Bound launch log reads and avoid copying the entire executable for version labels.


## [0.3.0]

- Fix the server editor build and refresh mod status after changes. Keep launch controls locked while detecting or stopping Wine.
- Validate extracted clients before modifying existing installations and restore verified MPQ backups even after cancellation.
- Preserve legacy settings encodings, handle duplicate realm directives and protect custom Direct3D libraries during DXVK setup.
- Harden runtime integrity checks, addon imports, DLL load ordering and server configuration validation.
- Restore OctoMac-style dashboard cards, update actions, Tweaks and section order. Add on-demand custom realm status.
- Include five starter addons, pinned ZIP fallback and opt-in management for three mod releases. Protect existing folders, report failed updates and keep DLL list backups.
- Synchronize root documentation (`AGENTS.md`, `README.md`, `ROADMAP.md`, `TASKS.md`, `CHANGELOG.md`, `THIRD_PARTY_NOTICES.md`) and `agents/*.md` role guides with `0.3.0` (`eff9980`).

### 0.2.1 FEX recovery preview
- Verify critical files before Play and repair damaged runtimes. Validate Wine startup, preserve WDB by default and reset legacy renderer selections to Automatic. Add separate repair, reset and removal controls.

### 0.2.0 FEX preview
- Automatic FEX installation on Play, Metal by default, optional verified DXVK with KosmicKrisp and memory-aware display defaults.

### Release build and archive safety
- Use the Intel macOS runner by default to cross-compile arm64. Mount the DMG and extract the ZIP on macOS to validate signatures, executable permissions, version and binary contents.
- Parse Windows line endings in client files and honor explicit CLI none choices for D9VK and WineRosetta.
- Separate GUI and CLI SwiftPM outputs and restore executable script modes. Allow macOS runner selection, target arm64 explicitly, and verify the image and checksums.
- Reject overflowing ZIP64 offsets, handle infinite compression ratios in diagnostics, and drain extraction errors before waiting for ditto.

### Fixed & Added — WoWSilicon Reference Audit + Swift 6 CI Fixes (2026-12-24)
- Cloned `https://github.com/WoWSilicon/WoWSilicon` (`2d383ff`) into read-only gitignored `upstream/wowsilicon/` and completed two parallel `agy` audits covering patches `0001`–`0013`, runtime/x87sidecar locks, DXVK 3.1/KosmicKrisp, `wowsilicon-audio.c`, release notes `3.0.0`–`3.2.2`, Swift services, and patching resources.
- Updated `AGENTS.md`, `agents/{runtime,compatibility,architecture}.md`, `docs/{RUNTIME,UPSTREAM_SYNC,SECURITY}.md`, `THIRD_PARTY_NOTICES.md`, and `TASKS.md` with:
  - Explicit **GPL-3.0-or-later clean-room wall** (do not copy WoWSilicon Swift source into MIT-licensed Tortoise).
  - Explicit **zero-telemetry ban** (never adopt `TelemetryService`).
  - Documented `MTLd3D v0.7.0` rollback in WoWSilicon `3.2.2`, cooperative `x87sidecar` (`0003`), `rosettax87` missing-license warning, and clean-room backlog (`P6-W01`–`P6-W07`).
- Fixed the only 2 Swift 6 compiler errors surfaced by the first `macos-15` GitHub Actions run (`v0.1.0`):
  - `Sources/TortoiseCore/Addons.swift:460`: made `static let https` `public`.
  - `Sources/TortoiseCore/GameLauncher.swift:93`: `.unknownBinary(sha256: "", size: 0)`.

### Added — Phase 5: Tortoise SwiftUI App & Packaging Scripts (2026-12-24)
- Updated `Package.swift` with the `Tortoise` SwiftUI executable target (zero third-party deps in both `TortoiseCore` and `Tortoise`).
- Copied MIT-licensed OctoMac Nebula Vista visual assets into `assets/` (`AppIcon.icns`, `AppIcon.png`, `art/emblem.png`, `art/vista.jpg`, `fonts/Cinzel.ttf`, `fonts/OFL.txt`).
- Built shared `@Observable @MainActor` `LauncherModel.swift` and all 12 SwiftUI views matching OctoMac's exact 214pt dark-glass sidebar layout (rebranded **Tortoise**, zero OctoWoW/OctoSite/Reforged defaults):
  - `Theme.swift`, `TortoiseApp.swift`, `ContentView.swift` (`⌘1`–`⌘9`: Play, Server, Addons, Mods, Patches, Display, Settings, Diagnostics, About), `PlayView.swift`, `ServerView.swift`, `AddonsView.swift`, `ModsView.swift`, `PatchesView.swift`, `DisplayView.swift`, `SettingsView.swift`, `DiagnosticsView.swift`, `AboutView.swift`.
- Added macOS build/signing/packaging scripts: `scripts/build-app.sh`, `scripts/make-signing-cert.sh`, and `scripts/package-release.sh` (ZIP + optional `--dmg`, SHA-256 checksums, forbidden game-file check, path-leak check).
- `swift build`, `swift test`, SwiftUI rendering, and app packaging require the MacBook Air M4.

### Added — Phase 4: Decoupled Addons, Hardened MPQ & Custom PatchManager (2026-12-24)
- Built in parallel across healthy Antigravity (`gemini-4-hydrogen`, `medium`) workers on disjoint file sets:
  - **Addons & Custom Repos** (`AddonCheckout.swift`, `AddonInfo.swift`, `FavoriteAddons.swift`, `Addons.swift`, `AddonsAndReposTests.swift`): data-only `.git` reader with `lstat` symlink rejection across all `.git/*` metadata files; plain-HTTPS README fetch (GitHub/GitLab/Codeberg) with zero `OctoSite.swift` / `WKWebView` anti-bot code; HTTPS-only README images; multi-interface `.toc` parsing + bounded `256 KiB` read + non-blocking OctoWoW-exclusive warnings; branch & embedded-credential validation; configurable host aliases; `AddonCatalogProvider` protocol + `AddonRepositoryStore` (`addon-repos.json`, HTTPS + local `file://` JSON, per-repo error isolation, zero OctoWoW defaults); canonical repo matching; symlink-safe updates with preserved backup if Trash fails.
  - **Hardened MPQ Reader & Local Fonts** (`MPQ.swift`, `MPQTests.swift`): read-only MPQ v1 with `lstat` symlink rejection, `sectorShift` bounds (`0...15`), header/table bounds validation, `64 MiB` extraction cap, `#if canImport(Compression)` zlib guard, `hasValidMPQMagic(at:)`, and local-only `GameFonts.extractFrizQuadrata` (OctoWoW web-seed fallback removed).
  - **Generic Custom MPQ `PatchManager`** (`PatchManager.swift`, `PatchManagerTests.swift`): zero default MPQs (`defaultPatches = []`), zero default repos (`defaultRepositories = []`), zero OctoWoW/Project Reforged URLs; `IntegrityManifest` base-client protection (including `Data/patch-6.mpq`, `patch-7.mpq`, `WoW.exe`, etc.); safe `patch-<slug>.mpq` validation; local MPQ import with magic + SHA-256 + space checks + atomic promote; enable/disable; remove-with-backup to Trash; rollback; conflict detection; opt-in HTTPS-only custom repo schema with mandatory SHA-256 and atomic multi-patch rollback.
- Extended `tortoise` CLI (`Sources/tortoise/TortoiseCLI.swift`) with `addons list|install|remove|repos`, `patches list|import|enable|disable|remove|conflicts|backups|rollback`, and `font extract`.
- `swift build` / `swift test` cannot execute on Windows and are pending verification on the MacBook Air M4.

### Added — Phase 3: Clean-Vanilla Apple Silicon Runtime Stack (2026-12-24)
- Implemented clean-vanilla runtime, installer, display, launch, crash-report, and diagnostics modules in `TortoiseCore`:
  - `ToolRunner.swift`, `NetworkDownloader.swift` (HTTPS-only + redirect guard, resumable `.part` downloads), `RuntimeConfig.swift` (`HostPlatform`, `WineRuntime`, `PinnedDownload` with zero `noinstances/octomac` mirrors, `KitFile`, `LauncherPaths` runtime extensions), `MacCrashReport.swift`.
  - `RuntimeInstaller.swift`: installs pinned WoWSilicon `wine-runtime-r17` (and optional 3.2.2 kit) or experimental `wine-fex-r18` (`Preview3.3.0`, macOS 26.5+ & Apple Silicon gated, LGPL non-mirroring rule enforced), quarantine removal after SHA-256 verification, atomic directory swap with rollback.
  - `DisplayMatch.swift`: `PowerSource` (macOS-guarded IOKit), `DisplayInfo`, `DisplayOptions` (window mode, resolution, Retina, MTLd3D color space, Metal HUD position, battery-aware FPS cap), and `GameLauncher.matchDisplay` reusing `ConfigWtf` with original `Config.wtf` backup.
  - `GameLauncher.swift`: clean vanilla `WoW.exe` launch by default (zero `OctoExe`, zero `WoW_Octo.exe`, zero `transmogfix.dll`, zero `OctoLogin.dll`, preserves `twdiscord.dll`/`twloader.dll`/`TurtleWoW.exe`/`TWPatcher.exe`), explicit opt-in `D9VKPolicy` (`.none` default, `.useExistingIfPinned`, `.deployFromKit` + `rollbackD9VK`), opt-in `WineRosettaPolicy` (`.none` default, `.deployToMods`), opt-in `useVanillaFixesIfPresent` (default `false`), built-in `RealmlistManager` backup & OctoWoW override block before launch, symlink-safe `WDB` clear, `x87sidecar --probe` cache, separate Rosetta/FEX prefixes, log rotation, and crash detection.
  - `DiagnosticsReport.swift`: zero-network redacted diagnostics snapshot (`LogRedactor`).
- Extended `tortoise` CLI (`Sources/tortoise/TortoiseCLI.swift`) with `runtime status|install|plan`, `launch`, and `diagnostics` (migrated root command to `AsyncParsableCommand`).
- Added offline Swift Testing suite `Tests/TortoiseCoreTests/RuntimeAndLaunchTests.swift` (10 tests covering pinned downloads, runtime/prefix separation, host capability validation, display options, clean vanilla preparation, realmlist protection, Rosetta vs FEX env vars, opt-in VanillaFixes, crash/ps parsing, and installer download sizes).
- `swift build`, `swift test`, and live Wine/Rosetta/MTLd3D/D9VK/FEX runs cannot execute on Windows and are pending verification on the MacBook Air M4.

### Added — Phase 2: Standalone Tortoise Core & CLI (`0.1.0`, 2026-12-24)
- Confirmed project identity **`Tortoise`** (`org.tortoise.launcher`, App Support `Tortoise`, state dir `.tortoise`), **GitHub** hosting (`DEC-02`), and **MacBook Air M4** test target (`DEC-05`).
- Completed strictly read-only inspection of the supplied clean **Turtle WoW `1.18.1-7272-Hotfix-2026-04-12`** client (`DEC-04`):
  - Recorded `WoW.exe` SHA-256 (`6c511221c8e6a685cb2bb660ee0d5dc2b7a24ccd75f27ce03d8b81e4d4b6ee0d`, `4,907,008 B`, PE32 i386 GUI).
  - Discovered critical `oldClientArchives` exact-size collision (`Data/patch-6.mpq` and `patch-7.mpq`), confirmed both `realmlist.wtf` and `WTF/Config.wtf` `realmList` store the realm address, and confirmed `farClip=777`, `fieldOfView=90°`, and `soundInBackground=false` differ from Octo's `WoW.exe`.
  - Confirmed `VanillaFixes.exe`, `d3d9.dll`, and `mods/` are absent; `TurtleWoW.exe`, `TWPatcher.exe`, `twloader.dll`, `twdiscord.dll`, and `dlls.txt` (`twdiscord.dll`) are present.
- Scaffolded standalone SwiftPM package (`Package.swift`, `Package.resolved` pinning `swift-argument-parser 1.8.2`, `VERSION = 0.1.0`) with zero external dependencies in `TortoiseCore`.
- Implemented 15 `TortoiseCore` modules (`LauncherIdentity`, `SafeFS`, `OctoIsolation`, `ConfigWtf`, `DllsTxt`, `PEInspector`, `ExeSignatureGate`, `ClientInspector`, `IntegrityManifest`, `ClientImporter`, `ZipInstaller`, `ServerProfile`, `RealmlistManager`, `SelfUpdatePolicy`, `LogRedactor`), the `tortoise` CLI (`inspect`, `import`, `install-zip`, `verify`, `server`, `realmlist`, `uninstall`), and 4 offline Swift Testing suites (+ `TestSupport.swift`).
- `swift build` / `swift test` cannot execute on Windows and are pending verification on the MacBook Air M4.

### Added — Phase 1: Repository Audit & Project Initialization (2026-12-24)
- Completed full read-only audit of upstream `octomac` (`upstream/octomac`, commit `248bb41`, OctoMacLauncher `0.1.17`) across 5 parallel DeepSeek audit workers covering package/scripts/docs, `OctoCore` client/server/utilities, runtime/patches/mods, addons/MPQ/patches, UI, and all 21 test files (221 `@Test` declarations).
- Added project governance and agent instructions: `AGENTS.md` and `agents/{architecture,compatibility,runtime,client-management,integration,ui,qa-security,documentation}.md`.
- Added root documentation: `README.md`, `ROADMAP.md`, `TASKS.md`, `CHANGELOG.md`, `LICENSE` (preserving MIT `Copyright (c) 2026 noinstances`), and `THIRD_PARTY_NOTICES.md` (adding omitted `swift-argument-parser 1.8.2` attribution).
- Added complete `docs/` suite:
  - `ARCHITECTURE.md`, `REQUIREMENTS.md`, `UPSTREAM_AUDIT.md`, `CLIENT_COMPATIBILITY.md`, `CLIENT_MANAGEMENT.md`, `RUNTIME.md`, `ADDON_INTEGRATION.md`, `SERVER_CONFIGURATION.md`, `PATCH_MANAGEMENT.md`, `DEVELOPMENT.md`, `BUILD_AND_RELEASE.md`, `TESTING.md`, `SECURITY.md`, `UPSTREAM_SYNC.md`, `DECISIONS.md`.
- Identified all OctoWoW-specific endpoints, branding, binary patch assumptions (`OctoExe` 1.18.1 build `7272` without whole-exe SHA-256), `wow_turbo`/`transmogfix.dll`/`OctoLogin.dll` coupling, `OctoSite.swift` JS anti-bot `WKWebView`, Project Reforged/raid-visuals patch catalog, and security/integrity hardening gaps.
- No modifications made to `upstream/octomac/`. No launcher executable code ported yet.

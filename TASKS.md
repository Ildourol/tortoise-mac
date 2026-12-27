# Task Backlog

## Executable recognition

- [x] Test exact tweaked WoW.exe and VanillaFixes 1.5.3 identities and reject mismatches.

## Startup troubleshooting

- [x] Surface blocked launches, cancellation and early exit. Add direct launch recovery.
- [ ] Verify the affected client on Apple Silicon.

## Mod sessions

- [x] Record file identities and distinguish clean exits, user confirmation and failures.
- [ ] Validate gameplay on the user’s client.

## DLL compatibility

- [x] Inspect local files, check the loader pair and back up individual list changes.
- [ ] Test each mod alone and together in-game on Apple Silicon.

Prioritized engineering backlog synchronized with [ROADMAP.md](ROADMAP.md).

Legend: `[x]` Done · `[ ]` Pending · `[!]` Blocked / Needs user input or Apple Silicon hardware

---

## Phase 1 — Repository Audit & Project Initialization (Complete)

- [x] **P1-01** Pin read-only upstream `octomac` (`248bb41`, v0.1.17) and inventory all files.
- [x] **P1-02** Audit `Package.swift`, `Package.resolved`, `VERSION`, `LICENSE`, `THIRD-PARTY.md`, `README.md`, CLI, and `scripts/*`.
- [x] **P1-03** Audit `OctoCore` client management, manifest, updater, verification, realmlist/realm status, self-update, and utilities.
- [x] **P1-04** Audit `OctoCore` runtime (`GameLauncher`, `RuntimeInstaller`, `DisplayMatch`), binary patches (`OctoExe`, `ExeTweaks`), and DLL mods (`DllMods`, `DllsTxt`, `ModReleases`).
- [x] **P1-05** Audit `OctoCore` addons (`Addons`, `AddonCheckout`, `AddonInfo`, `FavoriteAddons`), `MPQ`, and `Patches`.
- [x] **P1-06** Audit all 15 `OctoMacLauncher` UI files and all 21 `OctoCoreTests` test files.
- [x] **P1-07** Research WoWSilicon components (Rosetta/x87sidecar, FEX, MTLd3D, D9VK, KosmicKrisp, `libSiliconPatch`) and Turtle WoW 1.18.1 context.
- [x] **P1-08** Create root files (`AGENTS.md`, `README.md`, `ROADMAP.md`, `CHANGELOG.md`, `TASKS.md`, `LICENSE`, `THIRD_PARTY_NOTICES.md`).
- [x] **P1-09** Create all 15 `docs/*.md` documents and all 8 `agents/*.md` role guides.
- [x] **P1-10** Cross-check links, upstream citations, consistency, and confirm `upstream/octomac/` remains untouched.

---

## User Decisions / Inputs (Resolved)

- [x] **DEC-01** Project/app name = **`Tortoise`**, bundle ID `org.tortoise.launcher`, app-support dir `Tortoise`, hidden client state dir `.tortoise`, env-var prefix `TORTOISE_`.
- [x] **DEC-02** Hosting platform = **GitHub** (`https://github.com/<owner>/tortoise`; owner slug TBD for future release/self-update URL).
- [x] **DEC-03** Private local server test address confirmed (kept strictly in local user `servers.json`; never hardcoded as a default in source).
- [x] **DEC-04** Clean Turtle WoW `1.18.1-7272-Hotfix-2026-04-12` inspected read-only (`WoW.exe` `4,907,008 B`, SHA-256 `6c511221c8e6a685cb2bb660ee0d5dc2b7a24ccd75f27ce03d8b81e4d4b6ee0d`, `Data/patch-6.mpq` & `patch-7.mpq` exact-size collision confirmed, both `realmlist.wtf` and `WTF/Config.wtf` `realmList` confirmed, no `VanillaFixes.exe`/`d3d9.dll`/`mods/`). Recorded in [docs/CLIENT_COMPATIBILITY.md](docs/CLIENT_COMPATIBILITY.md).
- [x] **DEC-05** Apple Silicon hardware available: **MacBook Air M4** (for testing after build).

---

## Phase 2 — Standalone Client & Server Management

*(Source implemented on Windows; `swift build` / `swift test` pending on MacBook Air M4)*

### P0 — Critical Isolation & Safety
- [x] **P2-01** Scaffold standalone SwiftPM package (`TortoiseCore`, `tortoise` CLI, `TortoiseCoreTests`, `Package.resolved`, `VERSION`) while keeping `upstream/octomac/` untouched.
- [x] **P2-02** Disable/block all OctoWoW game-client endpoints (`OctoIsolation` blocks `dl.octowow.st`, `play.octowow.st`, `octowow.st`, `noinstances/octomac`; no `oldClientArchives` deletion).
- [x] **P2-03** Implement `ExeSignatureGate` gating binary patches behind exact whole-exe SHA-256 profiles (Turtle `1.18.1-7272` registered with `binaryPatchesAllowed: false`).
- [x] **P2-04** Implement `ServerProfile` & `ServerProfileStore` (`servers.json` local, no hardcoded IP, port validation, OctoWoW host blocking, LAN HTTP status opt-in).
- [x] **P2-05** Implement `RealmlistManager` (verbatim `.original` backups, updates **both** `realmlist.wtf` and `WTF/Config.wtf` `realmList`, comments out `set patchlist`, audits OctoWoW overrides, restores exact bytes).
- [x] **P2-06** Enforce HTTPS-only in `OctoIsolation`, `HTTPSRedirectGuard`, and `SelfUpdatePolicy` (GitHub Releases JSON parser, `nil` disabled by default).

### P1 — Local Client Installation & Verification
- [x] **P2-07** Implement `PEInspector` & `ClientInspector` (PE32/PE32+, `VS_FIXEDFILEINFO`, SHA-256, build strings, `Data/` inventory, warnings without deleting unexpected files).
- [x] **P2-08** Implement `ClientImporter` (in-place read-only import & verified copy-to-destination with staging + SHA-256 check + atomic promote).
- [x] **P2-09** Implement `ZipInstaller` (streaming central-directory pre-flight blocking Zip Slip / symlinks / special files / zip bombs, ZIP64 support, wrapper unwrap, macOS `ditto` extraction).
- [x] **P2-10** Implement `SafeFS.usableSpace` & `ensureSpace` (full payload + `max(1 GiB, 10%)` headroom for external SSDs).
- [x] **P2-11** Implement `IntegrityManifest` (import-time SHA-256 baseline, streaming verify, unexpected file report without deletion).
- [x] **P2-12** Implement `ClientImporter.uninstallLauncherData` (preserves game client by default, optional `servers.json` keep & realmlist restore).

### P1 — Security Hardening & Tests
- [x] **P2-13** Implement `SafeFileInfo` (`lstat`) and `SafeFS.containedURL` symlink containment checks.
- [x] **P2-14** Implement SHA-256 collision-free `SafeFS.stagingKey(for:)` (fixes `a/b` vs `a__b`).
- [x] **P2-15** Implement `SafeFS.moveToTrash` (never silently deletes permanently) and `LogRedactor` (IPv4, username, token, account/password redaction, 8 MiB `.ips` cap).
- [x] **P2-16** Add offline Swift Testing suites (`SafeFSAndIsolationTests`, `ClientInspectorAndGateTests`, `ImportAndZipTests`, `ServerAndRealmlistTests`) — **pending `swift test` execution on MacBook Air M4**.

---

## Phase 3 — Runtime Integration

*(Source implemented on Windows for clean vanilla Turtle WoW `1.18.1-7272`; hardware/runtime verification pending on MacBook Air M4)*

- [x] **P3-00** Port clean-vanilla Phase 3 runtime core into `TortoiseCore` (`ToolRunner`, `NetworkDownloader`, `RuntimeConfig`, `MacCrashReport`, `RuntimeInstaller`, `DisplayMatch`, `GameLauncher`, `DiagnosticsReport`), CLI (`runtime status|install|plan`, `launch`, `diagnostics`), and `RuntimeAndLaunchTests` — zero `OctoExe`, zero `WoW_Octo.exe`, zero `transmogfix.dll`, zero `noinstances/octomac` mirrors.
- [ ] **P3-01** Validate `wine-runtime-r17` + Rosetta 2 (+ optional `x87sidecar` v1.7.0 / `winerosetta.dll`) with clean Turtle WoW `1.18.1-7272` on MacBook Air M4.
- [x] **P3-02** Implement explicit opt-in `D9VKPolicy` (`.none` default keeping clean client untouched on MTLd3D, `.useExistingIfPinned`, `.deployFromKit` with backup & `rollbackD9VK`).
- [x] **P3-03** Add explicit `HostPlatform.isAppleSilicon` CPU architecture check and `RuntimeInstaller.validateHost(for:capabilities:)` (Apple Silicon + Rosetta 2 / macOS 26.5+ FEX).
- [ ] **P3-04** Validate `wine-fex-r18` (`Preview3.3.0`, macOS 26.5+ gate) behavior and keep marked experimental; LGPL non-mirroring rule enforced (`mirrors: []`).
- [ ] **P3-05** Track/evaluate WoWSilicon upstream updates (newer DXVK/D9VK, MTLd3D, KosmicKrisp, Wine runtime) without promoting unverified components to stable.
- [ ] **P3-06** Verify `DisplayMatch` (`Config.wtf` `gxResolution`/`gxWindow`/`gxMaximize`, Retina mode, cursor scaling, Metal HUD, FPS limiter, battery-only cap) on Turtle WoW `1.18.1-7272` (MacBook Air M4).
- [ ] **P3-07** Evaluate each DLL mod individually on Turtle WoW `1.18.1-7272` (`VanillaFixes`, `nampower`, `UnitXP SP3`, `VanillaHelpers`, `wow_turbo`, `Lexara`, `libSiliconPatch`, `ClassicAPI`, `VanillaMultiMonitorFix`). Update [docs/CLIENT_COMPATIBILITY.md](docs/CLIENT_COMPATIBILITY.md).
- [ ] **P3-08** Document verified `winerosetta.dll` behavior with clean Turtle WoW `1.18.1-7272` (opt-in `WineRosettaPolicy.deployToMods`, default `.none` until tested).

---

## Phase 4 — Addons & Custom Patches

*(Source implemented on Windows via multi-agy agents; `swift test` execution pending on MacBook Air M4)*

- [x] **P4-01** Extract `AddonCatalogProvider` protocol cleanly separated from game services.
- [x] **P4-02** Remove `OctoSite.swift` hidden `WKWebView` anti-bot scraping; support plain-HTTPS README fetching (GitHub/GitLab/Codeberg), custom HTTPS/`file://` JSON catalogs (`addon-repos.json`), and per-repo error isolation (zero OctoWoW defaults).
- [x] **P4-03** Upgrade `.toc` parsing: bounded read size (`256 KiB`), comma-separated & repeated `## Interface:`, configurable target interfaces (default `["11200"]`), and non-blocking OctoWoW-exclusive warning flags.
- [x] **P4-04** Canonicalize installed addon repo URL matching (`FavoriteAddon.repositoryKey`), reject embedded credentials & control chars, validate `branch` with `GitCheckout.isUsableBranch`, harden `AddonCheckout`/`Addons` against `.git/*` metadata symlinks and update symlink traversal, and preserve backup copy when Trash fails.
- [x] **P4-05** Add offline unit tests `AddonsAndReposTests.swift` covering `.git` symlinks, multi-interface `.toc`, bounded reads, credential rejection, custom repos, and error isolation — **pending `swift test` on MacBook Air M4**.
- [x] **P4-06** Harden `MPQ.swift` (`lstat`, `sectorShift` bounds `0...15`, header/table bounds, `maxExtractBytes = 64 MiB`, `#if canImport(Compression)`, `hasValidMPQMagic(at:)`) and remove OctoWoW web-seed fallback from `GameFonts` (local `Data/fonts.MPQ` only). Add `MPQTests.swift` — **pending `swift test` on MacBook Air M4**.
- [x] **P4-07** Remove all hardcoded Octo `patch-O.mpq` and Project Reforged R2 catalog references (`defaultPatches = []`, `defaultRepositories = []`).
- [x] **P4-08** Implement generic `PatchManager`: base-client archive protection (from `IntegrityManifest` + hard-protected system files), safe `patch-<slug>.mpq` validation, local MPQ import with SHA-256 & magic check, enable/disable, remove-with-backup to Trash, rollback, conflict detection, and opt-in HTTPS-only custom patch repo schema with mandatory SHA-256 and atomic multi-patch rollback.
- [x] **P4-09** Add offline unit tests `PatchManagerTests.swift` covering zero defaults, base-client protection, invalid MPQ/traversal/symlink/collision rejection, lifecycle/rollback, repo validation, and atomic multi-patch rollback — **pending `swift test` on MacBook Air M4**.
- [x] **P4-10** Wire `addons`, `patches`, and `font extract` commands into `TortoiseCLI.swift`.

---

## Phase 5 — Interface & Distribution

*(Source implemented on Windows via multi-agy agents matching OctoMac's exact Nebula Vista dark-glass layout; MacBook Air M4 build/UI testing pending)*

- [x] **P5-01** Replace all OctoWoW / `OctoMacLauncher` / `local.octomaclauncher` branding, bundle ID (`org.tortoise.launcher`), notification IDs, and help links; copy MIT-licensed generic theme assets (`assets/`).
- [x] **P5-02** Build full SwiftUI `Tortoise` app target in `Package.swift` covering all 9 sidebar screens in OctoMac's exact 214pt glass sidebar layout: Play, Server, Addons, Mods, Patches, Display, Settings, Diagnostics, About.
- [x] **P5-03** Build Play screen (`PlayView.swift`) displaying selected server profile, client inspection/build status, active runtime config, `CastBar` progress, `MessageBanner`, and glowing `.play` primary button.
- [x] **P5-04** Decouple optional launcher self-update feed (`SettingsView.swift` GitHub Releases HTTPS URL, disabled by default) completely from game client, addons, mods, and patches.
- [x] **P5-05** Build standalone `DiagnosticsView.swift` (host capabilities, runtime/prefix status, client summary, redacted log tail, Show Launch Log, Export Redacted Report).
- [x] **P5-06** Build `AboutView.swift` surfacing version, MIT license preserving `Copyright (c) 2026 noinstances`, full credits, and no-game-files disclaimer.
- [x] **P5-07** Create `scripts/build-app.sh`, `scripts/make-signing-cert.sh`, and `scripts/package-release.sh [--dmg]` (ZIP + optional DMG, SHA-256 checksums, forbidden game-file guard, absolute-path leak guard, LF line endings).
- [ ] **P5-08** Add Developer ID signing, hardened runtime/entitlements, notarization, and optional GitHub Actions CI release workflow once GitHub owner slug (`DEC-02`) is finalized.

---

## Phase 6 — Testing & Optimization

- [ ] **P6-01** Run full offline test suite (`swift test`) on Apple Silicon macOS with 0 failures.
- [ ] **P6-02** Test clean Turtle WoW 1.18.1 import from folder, ZIP, and onto an external SSD.
- [ ] **P6-03** Test local LAN server and remote server login flows + realmlist backup/restore.
- [ ] **P6-04** Network-monitor test confirming zero requests to `dl.octowow.st` / `play.octowow.st` / `octowow.st` game endpoints during install, verify, launch, and play.
- [ ] **P6-05** Test runtime switching (Rosetta 2 ↔ FEX on macOS 26.5+, MTLd3D ↔ D9VK) and display/HUD/FPS/battery controls.
- [ ] **P6-06** Test addon browse/search/install/update/remove/favorites/custom repo workflows.
- [ ] **P6-07** Test custom MPQ import, enable/disable, conflict detection, and rollback.
- [ ] **P6-08** Record verified Apple Silicon hardware benchmarks and compatibility sign-offs in `docs/TESTING.md` and `docs/CLIENT_COMPATIBILITY.md`.

### Optional Clean-Room Additions (Inspired by `upstream/wowsilicon` @ `2d383ff`, zero GPL-3.0 code copy)
- [x] **P6-W01** Fix `macos-15` Swift 6 CI compiler errors (`Addons.swift:460` `public static let https`, `GameLauncher.swift:93` `.unknownBinary(sha256:size:)`) and verify green DMG release packaging.
- [ ] **P6-W02** Verify the arm64 DMG on physical Apple Silicon after CI packaging, including launch, Rosetta (`v0.1.1`), FEX (`0.2.x`/`0.3.0`), and Metal HUD.
- [ ] **P6-W03** Confirm mounted DMG and ZIP checks on the default branch and verify release downloads (`TORTOISE_LIVE_COMMUNITY=1`, `TORTOISE_LIVE_FEX=1` on `macos-26`).
- [ ] **P6-W04** Add clean-room **Option-as-Alt** toggle (`LeftOptionIsAlt` / `RightOptionIsAlt` under `HKCU\Software\Wine\Mac Driver`).
- [ ] **P6-W05** Add clean-room **`dxvk.conf` (`d3d9.enlargeHardwareCursor`) & `mtld3d.conf` (`cursor.scale`, HDR)** generator for crisp Retina cursors.
- [ ] **P6-W06** Expose **Spatial Audio & Audio Normalization** toggles writing control files (already wired in `GameLauncher.swift`).
- [ ] **P6-W07** Add **custom `KEY=VALUE` env-var editor** (stripping protected keys) and **Wine bottle path safety guard** (reject `/`, `~`, system dirs).
- [ ] **P6-W08** Add active folder R/W troubleshooting probes and local `os.OSSignposter` launch profiling.
- [ ] **P6-W09** Evaluate `wowsilicon-audio.exe` device picker, `KosmicKrisp` (macOS 26+), and `libDllLdr.dll` on MacBook Air M4.
## FEX preview
- [ ] Verify first Play, DXVK, cursor size, Metal HUD and frame times on macOS 26.5+ without Rosetta.
## 0.2.1
- [ ] Verify actual gameplay, performance and cursor sizing on Apple Silicon using a compatible local client.
## 0.4.1
- [x] Protect copy destinations and patchlists, check DLL conflicts and separate local baselines from verified profiles.

## 0.4.0
- [x] Make inspection warnings accessible and add display presets, frame budget diagnostics and regression tests.

## 0.3.0

- [ ] Measure input latency and frame times on physical Apple Silicon across Metal and DXVK after the display controls update.

- [x] Repair the server editor build, audit launcher state transitions and add regression coverage for cancelled patch updates and incomplete imports.
- [x] Sync root docs (`AGENTS.md`, `README.md`, `ROADMAP.md`, `TASKS.md`, `CHANGELOG.md`, `THIRD_PARTY_NOTICES.md`) and `agents/*.md` to `0.3.0` (`eff9980`).
- [ ] Verify optional mods, starter addons, `Tweaks`, `RealmSnapshot`, and `swift test` (66+ tests) with a real Turtle 1.18.1 client on Apple Silicon and an authorized server. Do not advertise in-game compatibility based on file checks.

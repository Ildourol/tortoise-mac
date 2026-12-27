# Development Roadmap

## Executable profiles

0.4.5 distinguishes the tweaked 7272 build from the stock client. Investigating the reported shutdown crash remains separate.

## Startup recovery

Give users a direct launch option and record startup outcomes before diagnosing individual mod failures.

## Local compatibility history

Stage two compares active file versions and records local outcomes. Future work includes broader runtime testing.

## Local DLL support

Stage one covers identity, configuration and preflight checks. Stage two requires on-device gameplay evidence before marking any mod compatible.

Phased plan for building the standalone, open-source macOS launcher based on OctoMac (`upstream/octomac` @ `248bb41`, v0.1.17) and referencing WoWSilicon.

---

## Phase Overview

0.4.1 adds confirmed server repairs and local import comparisons. Additional verified profiles require independently sourced client hashes.

0.4.0 adds graphics presets and target frame times. Measure actual performance with the HUD on physical Macs.

Display tuning now includes model-based recommendations. Physical mouse and frame pacing measurements remain pending.


| Phase | Title | Status | Gate / Exit Criteria |
|---|---|---|---|
| **Phase 1** | Repository Audit & Project Initialization | **Done** | Full audit of OctoMac complete, project docs, `AGENTS.md`, `agents/*`, ADRs, compatibility matrix, roadmap, and task backlog committed |
| **Phase 2** | Standalone Client & Server Management | **Code Complete (macOS build/test pending)** | Local folder/ZIP import, PE/SHA-256 verification, configurable server/realmlist with backup, zero OctoWoW game-update calls |
| **Phase 3** | Runtime Integration | **Code Complete (MacBook Air M4 testing pending)** | Rosetta 2 baseline shipped in `v0.1.1`; `0.2.0`/`0.2.1` transitioned to FEX-only (macOS 26.5+) with Metal default, opt-in DXVK 3.1.1 over KosmicKrisp, critical-file verification, and WDB preservation (`clearWDBBeforeLaunch = false`); MacBook Air M4 gameplay testing pending |
| **Phase 4** | Addons & Custom Patches | **Code Complete (MacBook Air M4 testing pending)** | Decoupled addons + custom repos + hardened MPQ + generic custom MPQ `PatchManager` (zero default MPQs) + CLI commands & offline tests implemented |
| **Phase 5** | Interface & Distribution | **Code Complete (MacBook Air M4 build/UI test pending)** | Full SwiftUI `TortoiseApp` matching OctoMac's dark-glass layout (`Play`, `Addons`, `Mods`, `Patches`, `Tweaks`, `Display`, `Settings`, `Server`, `Diagnostics`, `About`, `⌘1`–`⌘0`) + `0.3.0` community features (`Community.swift`, `TweaksView.swift`, `RealmSnapshot`) + `build-app.sh` / `make-signing-cert.sh` / `package-release.sh [--dmg]` |
| **Phase 6** | Testing & Optimization | In progress | End-to-end Apple Silicon verification: clean install, local/remote server, runtime switch, addons, patch rollback, protection against external mutation |

---

## Phase 1 — Repository Audit & Project Initialization (Done)

- Clone/pin read-only `upstream/octomac` (`248bb41`, OctoMacLauncher `0.1.17`).
- Run 5 parallel DeepSeek read-only audit workers covering 100% of `upstream/octomac` source, scripts, tests, and docs.
- Research WoWSilicon architecture (`wine-runtime-r17`, `v3.2.2`, `Preview3.3.0` FEX, MTLd3D, D9VK/MoltenVK, `libSiliconPatch`) and Turtle WoW 1.18.1 ecosystem.
- Document every hardcoded OctoWoW dependency, binary patch, DLL mod, addon coupling, and security finding with exact file:line citations.
- Create `AGENTS.md`, `README.md`, `ROADMAP.md`, `CHANGELOG.md`, `TASKS.md`, `LICENSE`, `THIRD_PARTY_NOTICES.md`, 15 `docs/*.md` files, and 8 `agents/*.md` files.

---

## Phase 2 — Standalone Client & Server Management

- Decide final project name, bundle ID, app-support folder, and state folder name (ADR-001 / ADR-002).
- Scaffold the working SwiftPM launcher package from audited OctoMac modules (keeping `upstream/octomac/` read-only).
- Remove/disable OctoWoW game client manifest fetching (`ManifestFetcher.officialURL`), torrent sync triggers, old Octo archive deletion (`patch-6..a`), `transmogfix.dll` forced removal, and `OctoLogin.dll` assumptions.
- Implement **local client inspection & verification** (`ClientInspector`): PE32 header/arch check, version resource check, file version strings, SHA-256 fingerprint, known-file inventory, unexpected file reporting (never auto-delete).
- Implement **local installation sources**: import existing folder, install from user-supplied ZIP archive, copy to destination (including external SSD), disk-space check (including archive extraction headroom), progress reporting, launcher-managed repair, clean uninstall.
- Implement **server configuration & realmlist manager**: user-editable server name, host/IP, optional auth port, client dir, optional status endpoint; backup original `realmlist.wtf` (and inspect `WTF/Config.wtf` + `patchlist` handling); write before launch; verify no upstream override.
- Strengthen core security: HTTPS-only downloads, symlink containment checks (`lstat`/realpath), staging collision fix (`/` flattening), safe trash/rollback.
- Add offline Swift Testing suites for import, ZIP safety, verification, realmlist backup/protection, and OctoWoW-isolation regression tests.

---

## Phase 3 — Runtime Integration

- Validate Rosetta 2 + Wine 11.13 (`wine-runtime-r17`) + `x87sidecar` v1.7.0 + `winerosetta.dll` on Apple Silicon macOS with a clean Turtle WoW 1.18.1 client.
- Fix D9VK client-folder deployment decision (currently OctoMac checks client `d3d9.dll` hash without copying from kit).
- Audit/test FEX runtime (`wine-fex-r18`, macOS 26.5+ requirement) and document unsupported macOS fallback cleanly.
- Evaluate KosmicKrisp and newer DXVK/MTLd3D releases from WoWSilicon without marking experimental components stable before testing.
- Enforce **strict build signature gating** before applying any `OctoExe` / `ExeTweaks` / `wow_turbo` patches; keep all unverified patches disabled by default.
- Verify Retina, display scaling, cursor scaling, Metal HUD, FPS limiter, battery-only cap, and fullscreen/windowed modes on Turtle WoW 1.18.1.

---

## Phase 4 — Addons & Custom Patches

- Separate addon service adapter from game services completely; remove `OctoSite.swift` anti-bot hidden `WKWebView` coupling from core flows (only use clean public endpoints / user-configured repos).
- Preserve addon catalog browsing, search, install/update/remove, git checkout (`AddonCheckout.swift` data-only safety), favorites, and saved-settings cleanup.
- Add **custom addon repository** support (multiple catalog URLs / local JSON catalogs / direct HTTPS git URLs).
- Upgrade `.toc` interface compatibility validation for Turtle WoW 1.18.1 (comma-separated/repeated `## Interface:`, configurable target interface, multi-TOC repos, canonical repo matching, credential stripping, symlink hardening).
- Harden `MPQ.swift` (validate `sectorShift`, cap allocations, optional CRC check).
- Refactor `Patches.swift` to remove/isolate hardcoded Octo `patch-O.mpq` and Project Reforged R2 catalog; implement generic local custom MPQ manager supporting import, enable/disable, description, version tracking, SHA-256 verification, conflict detection, backups, rollback, and future custom patch repository schema (zero optional MPQs installed by default).

---

## Phase 5 — Interface & Distribution

- Apply final project branding, app icon/emblem, bundle ID, Info.plist, and copy cleanup across all SwiftUI views and `octo` CLI replacement.
- Implement/organize all target screens: Play, Client Installation, Server Configuration, Addons, Mods, Custom Patches, Graphics & Performance, Runtime Selection, Settings, Diagnostics, About & Credits.
- Ensure Play screen prominently displays selected server, client verification status, and active runtime configuration.
- Decouple launcher self-update toggle from addon/mod/patch checks; support configurable release repository URL (HTTPS-only) and optional disable mode.
- Add DMG + ZIP reproducible packaging, SHA-256 checksums, build-leak checks, hardened runtime/entitlements templates, Developer ID signing & notarization documentation, and release workflow.
- Validate cross-compiled arm64 artifacts on Apple Silicon before declaring runtime compatibility.

---

## Phase 6 — Testing & Optimization

- Execute full Apple Silicon hardware test matrix (M1/M2/M3/M4+, macOS 15+ and macOS 26.5+ if available).
- Verify clean Turtle WoW 1.18.1 import from folder and ZIP, plus external SSD install & clean launcher uninstall.
- Verify local LAN and remote server connections and confirm realmlist backup/restore and zero OctoWoW network traffic.
- Verify Rosetta 2 vs FEX switching, MTLd3D vs D9VK rendering, HUD, FPS limits, battery mode, and Retina scaling.
- Test addon install/update/remove/favorites/custom repos and custom MPQ enable/disable/conflict/rollback.
- Confirm external services cannot mutate `WoW.exe`, `Data/`, `realmlist.wtf`, or custom patches.
- Benchmark and document verified performance results (never extrapolate unmeasured FPS claims).
## FEX preview
Test gameplay on Apple Silicon before promoting 0.2.0 to stable.
## 0.2.1
Validate recovery and prefix initialization before gameplay benchmarks.
## Community preview
Test server status, addon compatibility and optional DLL loading independently from the installation checks.

# Architectural Decision Records (ADRs)

Record of significant architectural decisions, context, consequences, and open decisions.

---

## ADR-001 — Keep Swift 6 / macOS 15+ Zero-Dependency Core Library
- **Status**: Accepted
- **Context**: `upstream/octomac/Package.swift:1-31` compiles `OctoCore` with Swift 6.0, macOS 15.0+, and **zero third-party SwiftPM dependencies**. Only the `octo` CLI depends on `swift-argument-parser 1.8.2` (`Package.resolved:1-15`).
- **Decision**: Retain this exact separation. No third-party SwiftPM dependencies may be added to the core library without a new ADR and `THIRD_PARTY_NOTICES.md` update.
- **Consequences**: Fast builds, minimal supply-chain risk, easy offline testing, clean upstream cherry-picking.

## ADR-002 — Rebrand & Separate Launcher Identity (`Tortoise`)
- **Status**: Accepted (`DEC-01`, `DEC-02` confirmed by user)
- **Context**: Upstream hardcodes `OctoMacLauncher`, `local.octomaclauncher`, `~/Library/Application Support/OctoMacLauncher/`, `.octomaclauncher/`, `OCTOMACLAUNCHER_*`, and `noinstances/octomac`.
- **Decision**: Project name is **`Tortoise`**, hosted on **GitHub** (`https://github.com/Ildourol/tortoise-mac`). Centralized in `LauncherIdentity`:
  - App / Product Name: `Tortoise`
  - Core Library Target: `TortoiseCore`
  - CLI Executable: `tortoise`
  - Bundle ID: `org.tortoise.launcher`
  - App Support dir: `~/Library/Application Support/Tortoise/`
  - Hidden Client State dir: `.tortoise/`
  - Env-var prefix: `TORTOISE_`
  - User-Agent: `Tortoise/0.3` (updated in `0.3.0` from `0.1`)
  - Self-update feed: `https://api.github.com/repos/Ildourol/tortoise-mac/releases/latest` (disabled unless user enables update checks)
- **Consequences**: Safe side-by-side existence with upstream `OctoMacLauncher`; zero OctoWoW branding leakage.

## ADR-003 — Local-Only Client Source; Eliminate OctoWoW Game Services
- **Status**: Accepted
- **Context**: Upstream fetches `client.torrent` from `dl.octowow.st`, scrapes `octowow.st` realm status and forum boards, deletes old Octo `patch-6..a`, and hardcodes `play.octowow.st` / `patch-O.mpq`.
- **Decision**: Remove/disable all OctoWoW game-service endpoints, game auto-update logic, torrent client sync, and legacy archive deletion. Use only the user's locally supplied client folder or ZIP archive as the authoritative installation source.
- **Consequences**: Complete independence from OctoWoW; requires implementing `ClientInspector`, `ClientImporter`, `ZipInstaller`, and `IntegrityManifest` in Phase 2.

## ADR-004 — Mandatory Whole-File SHA-256 Gate for Executable & DLL Binary Patches
- **Status**: Accepted
- **Context**: `OctoExe.swift:98-103` and `ExeTweaks.swift` check `"1.18.1"`/`"7272"` strings + site bytes with **no whole-file SHA-256**. `DllMods.swift` ships `wow_turbo` targeting Octo's 2026-11-12 `WoW.exe`.
- **Decision**: Require an explicit allowlisted whole-file SHA-256 build profile before offering or applying any executable patch or binary-patching DLL fix. Disable all unverified patches by default.
- **Consequences**: Zero risk of silently corrupting Turtle WoW 1.18.1 binaries; clean fallback to unmodified `WoW.exe`.

## ADR-005 — Decouple Addon Integration & Disable Hidden `WKWebView` Anti-Bot Reader
- **Status**: Accepted
- **Context**: `OctoSite.swift` uses a hidden `WKWebView` with content-blocking rules to read JS-proxy-gated `octowow.st` pages. `Addons.swift:38` uses plain JSON (`octowow.st/api/addons.json`) and HTTPS `git clone`.
- **Decision**: Extract `AddonCatalogProvider` independent of game services, support user-configured custom addon repositories + direct HTTPS git URLs, keep `AddonCheckout.swift` data-only safety, and disable `OctoSite.swift` from core launcher flows. Never implement CAPTCHA/anti-bot bypasses.
- **Consequences**: Clean, compliant addon architecture; if `octowow.st/api/addons.json` becomes unreachable without browser checks, users seamlessly fall back to custom repos and direct git URLs.

## ADR-006 — Zero Optional MPQs by Default; Generic `PatchManager`
- **Status**: Accepted
- **Context**: `Patches.swift` hardcodes Project Reforged R2 URLs and `dl.octowow.st/.../patch-O.mpq`, skips `isMPQ` on downloads, and makes SHA-256 optional for Reforged modules (`LauncherModel.swift:574-578`).
- **Decision**: Isolate/remove hardcoded Octo/Reforged catalogs. Install zero optional MPQs by default. Build a generic `PatchManager` requiring `isMPQ` validation, SHA-256 checksums, conflict reporting, backups, rollback, and future custom repo schema support.
- **Consequences**: Clean Turtle WoW 1.18.1 client out of the box with a safe, extensible MPQ architecture for later.

## ADR-007 — Runtime Pinning, HTTPS-Only & LGPL Non-Mirroring for FEX arm64
- **Status**: Accepted
- **Context**: `LauncherHome.swift:88-162` pins Wine r17, WoWSilicon 3.2.2 kit files, and FEX r18 by exact size + SHA-256. FEX r18 (`Preview3.3.0`) contains unpublished arm64 patches `0014`–`0018` (LGPL-2.1-or-later constraint noted in `upstream/octomac/THIRD-PARTY.md:42-44`).
- **Decision**: Keep exact byte size + SHA-256 pinning and HTTPS-only URLs for all runtime downloads. Do **not** mirror `Preview3.3.0` without complete corresponding source. Do not rely on `noinstances/octomac` GitLab mirrors long-term. Keep FEX labeled experimental and macOS 26.5+ gated.
- **Consequences**: Strong integrity and LGPL compliance; FEX availability depends on upstream WoWSilicon GitHub releases.

## ADR-008 — Protect Original Client & Back Up Configs Before Mutation
- **Status**: Accepted
- **Context**: User's original client and `realmlist.wtf` must never be silently overwritten or lost; upstream had no `realmlist.wtf` manager and `Trash.folder` could overwrite targets.
- **Decision**: Treat import source folders/ZIPs strictly read-only. Back up original `realmlist.wtf` and touched `WTF/Config.wtf` keys before first write. Report unexpected files rather than deleting them. Make rollback/uninstall preserve the game client unless the user explicitly opts in.
- **Consequences**: Safe, reversible client management.

## ADR-009 — Offline-First Swift Testing Harness with Env-Gated Real-Client Tests
- **Status**: Accepted
- **Context**: `upstream/octomac/Tests/OctoCoreTests/` uses Swift Testing + `StubServer`/`StubURLProtocol` for 221 offline `@Test` functions, gating real binary/API checks behind env vars (`OCTO_REAL_*`).
- **Decision**: Preserve this pattern for all Phase 2+ tests. Default `swift test` must perform zero network calls or DNS lookups.
- **Consequences**: Deterministic CI and contributor testing; explicit checklist for hardware-only Apple Silicon tests.

## ADR-010 — Split Monolithic `LauncherModel.swift` by Domain
- **Status**: Proposed (Phase 2/5)
- **Context**: `upstream/octomac/Sources/OctoMacLauncher/LauncherModel.swift` is ~1,422 lines coordinating client, runtime, mods, addons, patches, tweaks, logs, and updates.
- **Decision**: Decompose into focused `@Observable` / `@MainActor` models (`ClientStore`, `ServerStore`, `RuntimeStore`, `AddonStore`, `ModStore`, `PatchStore`, `DiagnosticsStore`, `SelfUpdateStore`) as screens are wired in Phases 2–5.
- **Consequences**: Cleaner diffs, easier review, reduced merge conflicts across parallel agents.

---

## Resolved Decisions (`DEC-01` – `DEC-05`)

| ID | Decision | Status |
|---|---|---|
| `DEC-01` | Project/app name = **`Tortoise`**, bundle ID `org.tortoise.launcher`, app support `Tortoise`, state dir `.tortoise`, env prefix `TORTOISE_` | Resolved |
| `DEC-02` | Hosting platform = **GitHub** (`https://github.com/<owner>/tortoise`; owner slug TBD for self-update feed) | Resolved (repo slug pending) |
| `DEC-03` | Private local server test target confirmed (`<loopback>`, stored only in local `servers.json`, never hardcoded as a default in source) | Resolved |
| `DEC-04` | Clean Turtle WoW `1.18.1-7272-Hotfix-2026-04-12` client inspected read-only; full fingerprint recorded in [CLIENT_COMPATIBILITY.md](CLIENT_COMPATIBILITY.md) | Resolved |
| `DEC-05` | Test hardware = **MacBook Air M4** (after build is ready) | Resolved |

## 0.2.0 FEX preview (supersedes earlier runtime defaults)

FEX only on Apple Silicon macOS 26.5+. Download the existing pinned WoWSilicon Preview3.3.0 ZIP directly on first Play. No runtime redistribution. Default Metal. Opt-in DXVK 3.1.1 (zlib, dxvk-kosmickrisp/d3d9.dll, 20064716 bytes, SHA-256 2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab) uses the included KosmicKrisp driver. Existing client DLLs are preserved.

## 0.3.0 runtime & UI clarifications (`eff9980`)

- **FEX default on `main` (`0.3.0`)**: `LauncherModel.runtime` is `WineRuntime.fex` (macOS 26.5+); `.rosetta` (`v0.1.1`) is marked legacy in `RuntimeConfig.swift` for macOS 15–26.4 users.
- **SwiftUI shell**: `TortoiseApp` (`Sources/Tortoise/`, 14 files) exposes 10 sidebar screens (`Play, Addons, Mods, Patches, Tweaks, Display, Settings, Server, Diagnostics, About` — `⌘1`–`⌘0`) with `LauncherModel` coordinating state.

## 0.3.0 community sources

Use the OctoMac 0.1.17 interface structure and MIT-licensed components while keeping custom server profiles. The Play page displays local feature cards and optionally fetches operator news on demand. No OctoWoW proxy or hardcoded realm is needed. Tweaks writes allowlisted client settings only, because upstream executable offsets have not been verified for 1.18.1.

Use publisher-hosted snapshots for five starter addons on Macs without Git. Verify their size, digest, ZIP structure and top-level TOC before installation. Git remains available for editable checkouts and update discovery. Do not silently replace addon folders. Reject symlinked staging paths. Preserve local changes when rollback or trash fails.

Only offer DLLs explicitly selected from the reviewed list. Download directly from publisher releases, check size and SHA-256 and require an x86 PE32 DLL. Install and enable are separate. No runtime injection by the launcher. No replacement of unfamiliar DLLs. License and provenance details are in THIRD_PARTY_NOTICES.md. Each new digest needs review.

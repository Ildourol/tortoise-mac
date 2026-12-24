# AGENTS.md

Instructions, guardrails, and operating contract for all human and AI agents working on this custom standalone macOS WoW launcher derived from OctoMac.

---

## 1. Project Objectives

1. Build a standalone, open-source, Apple Silicon macOS launcher based on upstream **OctoMac** (`https://gitlab.com/noinstances/octomac`, pinned reference `upstream/octomac` at `248bb41`, `OctoMacLauncher 0.1.17`), referencing **WoWSilicon** (`https://github.com/WoWSilicon/WoWSilicon`) for runtime and compatibility improvements.
2. Run a **user-supplied, clean Turtle WoW 1.18.1 client** against the user's **own server infrastructure** (local network or remote; IP/hostname supplied later by the user).
3. **Completely eliminate** OctoWoW dependencies for game client installation, client manifests, automatic game updates, patch-list sync, executable replacement, client repairs, realm status, forum announcements, and login server routing.
4. **Preserve compatible** OctoMac capabilities:
   - Swift 6 / macOS 15+ zero-external-dependency core library (`TortoiseCore`, 30 files including `Community.swift`) + SwiftUI app (`TortoiseApp` in `Sources/Tortoise/`, 14 files including `TweaksView.swift`) + CLI (`tortoise` in `Sources/TortoiseCLI/`).
   - Apple Silicon Wine runtime stack: **FEX-only default on macOS 26.5+** in `0.3.0` (`WineRuntime.fex`, Metal/`MTLd3D` default, optional pinned `DXVK 3.1.1` over `KosmicKrisp`; Rosetta 2 + `wine-runtime-r17` / `x87sidecar` / D9VK is legacy in `v0.1.1` for macOS 15–26.4), plus Retina/display/HUD/FPS/battery controls.
   - Addon management (catalog browsing, search, install/update/remove, git checkouts, favorites, custom addon repositories) **decoupled** from OctoWoW game services.
   - Local client installation/import, integrity verification, diagnostics, and optional launcher self-updates from this project's own future release repository.
5. Prepare clean, disabled-by-default architecture for **optional custom MPQ patches**, **opt-in community DLL mods** (`CommunityMod`: `ClassicAPI`, `nampower`, `lexara112` — not installed and OFF by default, SHA-256 + PE32 verified), and **non-binary `WTF/Config.wtf` tweaks** (`ClientTweak` allowlist; `WoW.exe` is never modified) without installing any extra MPQs or unverified binary patches by default.

---

## 2. Repository Layout & Protected Upstream

```text
Project Mac client/
├── upstream/
│   ├── octomac/            # READ-ONLY upstream reference (HEAD 248bb41, v0.1.17, MIT). NEVER edit.
│   └── wowsilicon/         # READ-ONLY upstream reference (HEAD 2d383ff, GPL-3.0-or-later). NEVER edit or copy Swift source!
├── AGENTS.md               # This file
├── README.md               # Project overview & quick start
├── ROADMAP.md              # Phased roadmap (maintained throughout development)
├── CHANGELOG.md            # Release & milestone changelog
├── TASKS.md                # Prioritized backlog & status tracker (maintained throughout development)
├── LICENSE                 # MIT License (preserves Copyright (c) 2026 noinstances)
├── THIRD_PARTY_NOTICES.md  # Full upstream & runtime dependency attribution
├── docs/                   # Architecture, audits, compatibility, security, operations
└── agents/                 # Role-specific agent instructions
```

### Protected Files and Functionality
- **`upstream/octomac/` & `upstream/wowsilicon/`** — Strictly **read-only** (and gitignored from `tortoise-mac`). Do not modify, commit, or delete files inside `upstream/`.
  - **CRITICAL license boundary (`WoWSilicon`)**: `upstream/wowsilicon/` is **GPL-3.0-or-later** (`Copyright (C) 2025 tairasu`). **Tortoise is MIT-licensed** — NEVER copy GPL-3.0 Swift source code from `upstream/wowsilicon/`. Use it only to understand concepts, verify Wine/DXVK patches (`0001`–`0013` are LGPL-2.1+), check lock hashes, and download pinned runtime binaries/MIT/zlib components.
  - **Zero-telemetry rule**: Never adopt WoWSilicon's `TelemetryService` (it sends `install_id` and user `realmlist` to an external worker). Tortoise stays strictly zero-telemetry.
  - Sync upstream updates intentionally via documented procedures in [docs/UPSTREAM_SYNC.md](docs/UPSTREAM_SYNC.md).
- **User's original game client** — Strictly **read-only** as an import source. Never overwrite, patch in place, or delete files in the user's original client directory without explicit written authorization.
- **Working upstream components (do not unnecessarily rewrite)**:
  - `Bencode.swift` (BEP 3 codec, depth/overflow hardened)
  - `AddonCheckout.swift` (safe `.git` data-only reader & index parser — keep the rule of never executing `git` inside addon folders)
  - `DisplayMatch.swift` (`ConfigWtf` editor & Wine RetinaMode registry helper)
  - `DllsTxt.swift` (VanillaFixes `dlls.txt` CRLF/BOM-preserving format helper)
  - `ModReleases.swift` (GitHub releases API resolver with size + SHA-256 digest checks)
  - `PEVersion.swift` (PE32 DLL version resource reader; extend separately for `.exe` inspection)
  - `PieceVerifier.swift` (cross-file piece verifier)
  - `MacCrashReport.swift` (macOS `.ips` crash report parser)
  - `MPQ.swift` (read-only MPQ v1 archive reader; harden bounds before exposing to untrusted inputs)
  - `Theme.swift` and `DisplayView.swift` (generic design system and display settings UI)
  - `Tests/OctoCoreTests/TestSupport.swift` (`StubServer` / `StubURLProtocol` offline test harness)
- **User data & credentials** — Never commit server IPs, account credentials, tokens, private keys, certificates, or proprietary game files.

---

## 3. Development Conventions

- **Evidence over assumptions**: Inspect actual source code before proposing edits. Always cite exact file paths and line numbers for findings. Label every claim as one of:
  - **Verified (source)** — directly observed in `upstream/octomac` (`248bb41`) or project source.
  - **Verified (external)** — corroborated from official docs/upstream search.
  - **Assumption / Unverified** — plausible but not yet verified against the target Turtle WoW 1.18.1 binary or live service.
  - **Requires Apple Silicon macOS testing** — cannot be executed in a Windows/non-macOS environment.
- **Do not invent**: Never fabricate repository paths, APIs, endpoints, executable offsets, SHA-256 hashes, build numbers, or server addresses. Use explicit placeholders (e.g., `TBD`, `<server-host>`).
- **Minimal diff philosophy**: Reuse working OctoMac modules behind clean configuration/protocol boundaries instead of rewriting from scratch.
- **Swift conventions** (target Phase 2+ code):
  - Swift 6.0 strict concurrency, macOS 15.0+ minimum (`Package.swift`).
  - Keep the core library free of third-party package dependencies (matching `OctoCore`). Only CLI targets may use `swift-argument-parser` unless approved in `docs/DECISIONS.md`.
  - Keep all non-UI logic in the core library and testable without live network access.
- **Documentation & decision hygiene**:
  - Record significant architectural decisions as ADRs in [docs/DECISIONS.md](docs/DECISIONS.md).
  - Keep `TASKS.md`, `ROADMAP.md`, and `CHANGELOG.md` updated whenever phase work advances.
  - Synchronize docs in `docs/` with any behavioral change.
- **Git hygiene**:
  - Never run destructive git commands (`reset --hard`, `push --force`, `checkout --`).
  - Keep launcher project changes separate from `upstream/octomac`.
  - Run `git diff --check` before handing back changes.

---

## 4. Agent Responsibilities

| Role | Instruction File | Primary Focus |
|---|---|---|
| Lead / Orchestrator | `AGENTS.md` (this file) | Coordinate agents, enforce scope & ADRs, integrate changes, prevent conflicting decisions |
| Architecture Agent | [agents/architecture.md](agents/architecture.md) | Package/module boundaries, decoupling OctoMac core, upstream sync hygiene |
| Compatibility Agent | [agents/compatibility.md](agents/compatibility.md) | Turtle WoW 1.18.1 executable identity, offsets, binary patches, DLL mod compatibility |
| Runtime Agent | [agents/runtime.md](agents/runtime.md) | Wine, Rosetta 2, FEX, x87sidecar, DXVK/D9VK, MTLd3D, MoltenVK, KosmicKrisp, macOS display/power |
| Client Management Agent | [agents/client-management.md](agents/client-management.md) | Local import (folder/ZIP), copy, disk space, checksums, repair, external SSD, clean uninstall, custom MPQs |
| Integration Agent | [agents/integration.md](agents/integration.md) | Server/realmlist config, disabling OctoWoW game services, isolating addon APIs & custom repos |
| UI Agent | [agents/ui.md](agents/ui.md) | Rebranding, sidebar/screens, Server Config, Diagnostics, About/Credits, Runtime selection |
| QA & Security Agent | [agents/qa-security.md](agents/qa-security.md) | File integrity, path/symlink/archive security, offline tests, regression matrix, macOS test checklist |
| Documentation Agent | [agents/documentation.md](agents/documentation.md) | Docs consistency, `TASKS.md`, `ROADMAP.md`, `CHANGELOG.md`, `THIRD_PARTY_NOTICES.md` |

### Multi-Agent Execution Rules
- Parallel read-only audits use disjoint file scopes and require file:line evidence.
- Concurrent writers must use disjoint file sets or isolated worktrees — never assign overlapping files to parallel writers.
- Resolve cross-cutting changes (shared types, `Package.swift`, `LauncherModel`, `ClientManifest`, `GameLauncher`) through the Lead Agent and record decisions in `docs/DECISIONS.md`.

---

## 5. Client Compatibility Restrictions

1. **Do NOT download** the OctoWoW client or automatically download Turtle WoW game files from external sources.
2. **Authoritative source**: Only the user's locally supplied, legally acquired Turtle WoW 1.18.1 client.
3. **Verify before trusting**: Never assume compatibility from the `"1.18.1"` label alone. Inspect the actual `WoW.exe` build string, PE headers, architecture, file size, and SHA-256 hash before enabling any executable patch or DLL mod.
   - Upstream `OctoExe.swift` hardcodes Octo's `1.18.1` build `7272` offsets (`0x437C04` = `"1.18.1"`, `0x437BFC` = `"7272"`) with **no whole-file SHA-256 check**. Never apply those patches to Turtle WoW unless the exact executable signature and patch sites are verified.
4. **Disable unverified binary modifications by default**: All binary tweaks (`ExeTweaks`), `OctoExe` locale patching, `wow_turbo`, `transmogfix.dll`, `OctoLogin.dll`, and unverified DLL patches stay **OFF** until validated on the actual Turtle WoW 1.18.1 client.
5. **No custom MPQs by default**: No HD textures, models, visual packs, Project Reforged modules, or Octo raid visuals (`patch-O.mpq`) are installed or enabled by default.
6. **Protect the realmlist and original files**: Back up original `realmlist.wtf` (and any touched `WTF/Config.wtf` keys) before modifying. Never redirect the client to OctoWoW.
7. **Report, do not delete, unexpected files**: Unexpected files in the client directory must be surfaced to the user, never silently removed.
8. **Respect service boundaries**: Never implement CAPTCHA solving or anti-bot challenge bypasses. Document `OctoSite.swift` as an upstream JS-proxy reader that is disabled/isolated by default.

---

## 6. Dependency Management Rules

1. Core library target must remain **zero third-party SwiftPM dependencies**.
2. Pin any CLI/tool dependency in `Package.resolved` and record it in `THIRD_PARTY_NOTICES.md` (upstream `octomac` omitted `swift-argument-parser 1.8.2` — we fix that).
3. All downloaded runtime binaries/archives (Wine, x87sidecar, winerosetta, D9VK, FEX) must remain pinned by **exact byte size and SHA-256** and use **HTTPS-only** URLs.
4. Honor LGPL/GPL obligations:
   - Do **not** copy GPL-3.0 Swift source code from `upstream/wowsilicon/` into MIT-licensed Tortoise.
   - Do **not** mirror WoWSilicon's FEX arm64 runtime (`Preview3.3.0`) unless complete corresponding source for unpublished arm64 patches (`0014`–`0018`) is available.
   - Never bundle `rosettax87` (no license file in `upstream/wowsilicon/`); keep MIT-licensed `x87sidecar` `v1.7.0`.
5. Do not add new third-party dependencies, auto-downloaded DLLs, or unpinned runtime sources without documenting license, provenance, checksum policy, and rationale in `docs/DECISIONS.md` and `THIRD_PARTY_NOTICES.md`.

---

## 7. Testing Requirements

- Default test suite **must run offline** (no live network calls, no DNS lookups, no external downloads) using an in-process `StubServer` / `StubURLProtocol` pattern matching `upstream/octomac/Tests/OctoCoreTests/TestSupport.swift`.
- Any test requiring a real client executable, real client folder, or live API must be explicitly **env-gated** and disabled by default.
- Every Phase 2+ change to client import, verification, realmlist protection, OctoWoW blocking, addon decoupling, or MPQ management must include regression tests.
- On non-macOS hosts (such as Windows), explicitly note that `swift test`, `scripts/build-app.sh`, Wine launch, Rosetta 2/FEX, Metal HUD, and code signing **cannot be run** and list the exact commands to execute on physical Apple Silicon macOS.

---

## 8. Instructions for Future Development Agents

1. Read `AGENTS.md`, `TASKS.md`, `ROADMAP.md`, and your role file in `agents/` before starting work.
2. Check `docs/DECISIONS.md` before changing module boundaries, runtime pins, security policies, or data formats.
3. Inspect the cited lines in `upstream/octomac/` before copying or adapting any file.
4. Never silently enable OctoWoW game update endpoints, hardcoded Octo URLs, or unverified binary patches.
5. Keep changes tightly scoped to the active phase and task IDs in `TASKS.md`.
6. Update `TASKS.md` and `CHANGELOG.md` as part of completing a task, and record any new open question or macOS verification item.

---

## 9. Definition of Done

A task is **done** only when:
- [ ] All task acceptance criteria are satisfied and match `docs/REQUIREMENTS.md` and `docs/DECISIONS.md`.
- [ ] No OctoWoW game-service dependency, hardcoded speculative server IP, or unverified binary patch was introduced.
- [ ] Original client files and `upstream/octomac/` remain untouched.
- [ ] Security checks (path traversal, symlink containment, HTTPS-only, SHA-256 verification, atomic writes/backups) are preserved or strengthened.
- [ ] Unit/regression tests are added or updated (and executed if a Swift/macOS toolchain is available; otherwise explicitly documented as pending Apple Silicon verification).
- [ ] Relevant `docs/`, `TASKS.md`, `ROADMAP.md`, and `CHANGELOG.md` entries are updated.
- [ ] Exact changed files, verification status, and remaining unverified assumptions are reported.

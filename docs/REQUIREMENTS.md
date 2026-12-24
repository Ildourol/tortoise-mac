# Requirements

Consolidated functional and non-functional requirements for the custom standalone macOS WoW launcher. Every requirement maps to a phase in [ROADMAP.md](../ROADMAP.md) and tasks in [TASKS.md](../TASKS.md).

---

## 1. Core Objectives & Scope

- **Target platform**: Apple Silicon macOS 15.0+ (experimental FEX requires macOS 26.5+).
- **Target game client**: User-supplied, legally acquired, clean **Turtle WoW 1.18.1** Windows client.
- **Target servers**: User's own local network or remote server infrastructure (actual IP/hostname supplied later; never hardcoded).
- **Foundation**: Upstream `OctoMac` (`248bb41`, v0.1.17), referencing `WoWSilicon`.

---

## 2. Functional Requirements

### FR-01 — Client Installation & Management (Phase 2)
- Import an existing local client folder (strictly read-only source).
- Install from a user-supplied ZIP archive (with Zip Slip, symlink, and zip-bomb protections).
- Copy client files into a user-selected installation directory (including external SSDs).
- Detect an already installed client folder.
- Check available disk space before copy/extraction (including staging headroom).
- Show installation/verification progress and support cancellation.
- Verify file integrity (SHA-256 import baseline + on-demand re-check).
- Repair launcher-managed files only (never download game files from OctoWoW).
- Clean launcher uninstallation (remove app support/runtime/caches/state without deleting the game client unless explicitly requested).
- Report unexpected files in the client folder instead of deleting them automatically.

### FR-02 — Client Compatibility & Verification (Phase 2–3)
- Inspect actual `WoW.exe` PE32 header, architecture, file size, version resource, build string, and SHA-256 hash.
- Do not assume compatibility from the `"1.18.1"` label alone.
- Gate all executable patches and DLL modifications behind verified build signatures (whole-exe SHA-256).
- Disable all unverified binary modifications (`ExeTweaks`, `OctoExe` locale patch, `wow_turbo`, `transmogfix.dll`, `OctoLogin.dll`) by default.
- Never overwrite or modify the user's original client without explicit authorization.

### FR-03 — Server Configuration & Realmlist Protection (Phase 2)
- Editable server profiles storing:
  - Server name
  - Server IP address or hostname
  - Optional authentication port
  - Client directory
  - Optional server status endpoint
- Support both local network (LAN) and remote servers.
- Do not hardcode any speculative server IP address.
- Automatically configure `realmlist.wtf` (using the format verified on the user's Turtle WoW 1.18.1 client) before launch.
- Back up original `realmlist.wtf` (and any touched `WTF/Config.wtf` keys) before modifying.
- Audit patch-list settings and alternative realm configuration mechanisms.
- Never redirect the client to OctoWoW or allow upstream config to override the selected server.

### FR-04 — Disable OctoWoW Game Updates & Services (Phase 2)
- Disable OctoWoW game client installation, client manifests (`client.torrent`), automatic game updates, game file downloads, patch-list synchronization, automatic MPQ installation, automatic executable replacement, and OctoWoW-based client repairs.
- Disable/remove OctoWoW realm status scraping and forum announcement scraping from core flows.
- Separate game client updates completely from optional launcher self-updates.
- Optional launcher self-updates target only Tortoise's GitHub release feed (`https://api.github.com/repos/Ildourol/tortoise-mac/releases/latest`), independently toggleable.

### FR-05 — Addon Management & Decoupling (Phase 4)
- Preserve compatible addon capabilities: catalog browsing, search, install/update/remove, git repository imports (HTTPS), favorites, version management, saved-settings cleanup option, plus five pinned GitHub `codeload` starter addons (`StarterAddon` in `Community.swift`) for Macs without Git.
- Support custom addon repositories (additional JSON catalogs and direct HTTPS git URLs).
- Decouple addon services strictly from game installation and update services.
- Never execute `git` inside an addon folder (preserve `AddonCheckout.swift` data-only reader).
- Validate addon compatibility with Turtle WoW 1.18.1 (configurable `.toc` `## Interface:` check).
- Do not auto-install addons exclusive to incompatible OctoWoW APIs; allow manual user management.

### FR-06 — Custom MPQ Patch Management (Phase 4)
- Install **zero** optional/custom MPQs by default (no HD textures, models, Project Reforged, or `patch-O.mpq`).
- Support architecture for: importing local MPQ files, enabling/disabling optional patches, descriptions, version tracking, mandatory SHA-256 verification, `isMPQ` header validation, conflict detection, installation/removal, backups & rollback, and future custom patch repository schema.
- Respect the client's actual MPQ naming and loading conventions (verify against Turtle WoW 1.18.1 `Data/` directory).

### FR-07 — Apple Silicon Runtime & Performance (Phase 3)
- **0.3.0 default**: Experimental **FEX + arm64 Wine 11.13 (`r18`)** on Apple Silicon macOS **26.5+**, with Metal (`MTLd3D`) default and opt-in pinned `DXVK 3.1.1 + KosmicKrisp` (`dxvk32.dll`, UserDefaults key `fexRendererV2`).
- **Legacy baseline (`v0.1.1`)**: **Rosetta 2 + x86_64 Wine 11.13 (`r17`)** + `x87sidecar` v1.7.0 + optional `winerosetta.dll` / D9VK 1.10.3 for macOS 15 through 26.4 (`.rosetta` is marked legacy in `RuntimeConfig.swift` on `main`).
- Retain display/power controls: Retina support, display scaling, cursor scaling, Metal performance HUD, FPS limits, battery-aware FPS cap (`DisplayOptions.recommended`), fullscreen/windowed/maximized modes.
- Select/gate runtimes based on macOS version and CPU architecture (Apple Silicon vs Intel).
- Never mark experimental components stable before physical Apple Silicon testing.

### FR-08 — User Interface & Branding (Phase 5)
- Rebrand with standalone **`Tortoise`** identity (`org.tortoise.launcher`, `Tortoise/0.3`).
- Provide the 10 sidebar screens (`ContentView.swift`, `⌘1`–`⌘0`): **Play**, **Addons**, **Mods**, **Patches**, **Tweaks** (`TweaksView.swift`), **Display**, **Settings**, **Server**, **Diagnostics**, **About**.
- Play screen displays selected server, optional opt-in `RealmSnapshot` status (button-click only), client installation/verification status, and active runtime configuration.

### FR-09 — Build, Distribution & Upstream Sync (Phase 5)
- Reproducible Apple Silicon app build producing standalone `.app`, downloadable `.zip` and `.dmg`, SHA-256 checksums, and release notes.
- Document Developer ID signing, hardened runtime, entitlements, and notarization.
- Never distribute proprietary game client files in public releases.
- Maintain clear separation to cherry-pick future OctoMac and WoWSilicon improvements.

---

## 3. Non-Functional Requirements

| ID | Category | Requirement |
|---|---|---|
| **NFR-01** | Dependencies | Core library has zero third-party SwiftPM dependencies; CLI dependencies pinned in `Package.resolved` and attributed in `THIRD_PARTY_NOTICES.md`. |
| **NFR-02** | Security | HTTPS-only downloads (explicit opt-in exception only for LAN HTTP server status if user configures it); SHA-256 + size pinning on all runtimes and managed downloads; path traversal, Zip Slip, and symlink containment checks; atomic writes with backups. |
| **NFR-03** | Privacy | Never commit credentials, server IPs, tokens, or proprietary files; redact usernames, account/char names, IPs, and tokens in diagnostic log bundles. |
| **NFR-04** | Compliance | Preserve MIT license (`Copyright (c) 2026 noinstances`); respect LGPL-2.1-or-later (no mirroring unpublished FEX arm64 Wine patches); never bypass CAPTCHAs or anti-bot gates. |
| **NFR-05** | Testability | Default test suite runs 100% offline using `StubServer` / `StubURLProtocol`; real-client and live-API tests are env-gated and disabled by default. |
| **NFR-06** | Portability & Honesty | Distinguish **Verified (source)**, **Verified (external)**, **Assumption / Unverified**, and **Requires Apple Silicon macOS testing**. |

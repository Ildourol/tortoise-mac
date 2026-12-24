# Third-Party Notices & Attribution

This project is derived from **OctoMac** (`OctoMacLauncher 0.1.17`, commit `248bb41`) and references **WoWSilicon** and related open-source projects. This file consolidates attribution found in `upstream/octomac/LICENSE`, `upstream/octomac/THIRD-PARTY.md`, and `upstream/octomac/Package.resolved`, including `swift-argument-parser` (which was omitted from upstream `THIRD-PARTY.md`).

---

## 1. Upstream Launcher Foundation

| Project | URL / Ref | License | Copyright / Notes |
|---|---|---|---|
| **OctoMac (OctoMacLauncher)** | `https://gitlab.com/noinstances/octomac` (snapshot `upstream/octomac`, commit `248bb41`, v0.1.17) | MIT | `Copyright (c) 2026 noinstances`. Full notice preserved in [LICENSE](LICENSE). |
| **WoWSilicon** *(reference only — no Swift code copied)* | `https://github.com/WoWSilicon/WoWSilicon` (snapshot `upstream/wowsilicon`, commit `2d383ff`, v3.2.2) | **GPL-3.0-or-later** (`Copyright (C) 2025 tairasu`) | Read-only reference for Wine patches, runtime lock hashes, and compatibility notes. **Do not copy GPL-3.0 Swift source into MIT-licensed Tortoise.** |

---

## 2. SwiftPM Build Dependencies (from `upstream/octomac/Package.resolved`)

| Dependency | URL | Pinned Version / Revision | License | Scope |
|---|---|---|---|---|
| **swift-argument-parser** | `https://github.com/apple/swift-argument-parser` | `1.8.2` (`6a52f3251125d74daf04fcbd5e6f08a75d074382`) | Apache-2.0 *(verify license text in package checkout before release)* | CLI executable (`tortoise`) only. Core library (`TortoiseCore`) and GUI app (`TortoiseApp`) have zero third-party SwiftPM dependencies. |

> **Audit finding**: `swift-argument-parser` was absent from `upstream/octomac/THIRD-PARTY.md`. Verify and include its exact license file when distributing CLI binaries.

---

## 3. Bundled / In-Repo Assets (in `upstream/octomac`)

| Asset | Path in Upstream | License | Notes |
|---|---|---|---|
| **Cinzel typeface** | `assets/fonts/Cinzel.ttf`, `assets/fonts/OFL.txt` | SIL Open Font License 1.1 | By Natanael Gama, © The Cinzel Project Authors. |
| **Upstream artwork** | `assets/art/`, `assets/art-source/`, `assets/AppIcon.*`, `design/` | MIT (upstream project license) | Upstream `THIRD-PARTY.md:8` states generated with OpenAI's image API; prompts in `assets/art-source/prompts.json`. Replace for distinct project branding in Phase 5. |

---

## 4. Runtime Components (Downloaded on Demand, Never Committed to Repo)

All runtime pins observed in `upstream/octomac/Sources/OctoCore/LauncherHome.swift` (`248bb41`). Checksums and sizes are SHA-256 verified before use.

| Component | Upstream Source | Upstream License(s) | Notes |
|---|---|---|---|
| **Wine 11.13 runtime (Rosetta 2)** (`wine-runtime-r17`) | `https://github.com/WoWSilicon/WoWSilicon/releases/tag/wine-runtime-r17` (`WoWSilicon-WineRuntime-r17.tar.xz`, 63,744,856 bytes) | Wine: LGPL-2.1-or-later; MoltenVK: Apache-2.0; MTLd3D 0.7.0: zlib; other bundled libs (GnuTLS 3.8.12, Nettle 3.10.2, GMP 6.3.0, libtasn1 4.21.0, libunistring 1.4.2, libidn2 2.3.8, gettext 1.0) | Upstream notes Wine base at WineAndAqua commit `37540b5` + WoWSilicon 3.2.2 patches. Mirror in `noinstances/octomac` is upstream-owned; do **not** rely on it long-term without permission or own LGPL-compliant mirror. |
| **WoWSilicon 3.2.2 payload DMG** (`winerosetta.dll`, `x87sidecar` 1.7.0, D9VK 1.10.3 `d3d9.dll`) | `https://github.com/WoWSilicon/WoWSilicon/releases/tag/v3.2.2` (`WoWSilicon-3.2.2.dmg`, 160,097,681 bytes) | WoWSilicon app: GPL-3.0; `winerosetta` (`Gcenx/winerosetta`): MIT; `x87sidecar` (`athei/x87sidecar`): MIT; D9VK 1.10.3: zlib | Upstream mounts read-only solely to extract those 3 files; never launches `WoWSilicon.app`. |
| **FEX runtime (arm64 Wine 11.13 + FEX + MTLd3D 0.13)** | `https://github.com/WoWSilicon/WoWSilicon/releases/tag/Preview3.3.0` (`WoWSilicon_3.3.0_Preview.zip`, 199,199,827 bytes) | Wine: LGPL-2.1-or-later; FEX: MIT; MTLd3D: zlib | **LGPL constraint**: Upstream `THIRD-PARTY.md:42-44` deliberately does **not** mirror this archive because WoWSilicon arm64 patches `0014`–`0018` in `share/wowsilicon/arm64-runtime-lock.json` are unpublished. Do not redistribute binary without complete corresponding source. |

---

## 5. Optional Third-Party DLL Mods (Referenced by Upstream — Verification Required for Turtle WoW 1.18.1)

None of these are bundled in the repository or enabled by default for Turtle WoW 1.18.1.

| Mod | Upstream Repository | License (per upstream `THIRD-PARTY.md`) | Status in This Project |
|---|---|---|---|
| **ClassicAPI** (`ClassicAPI.dll`) | `https://github.com/brues-code/ClassicAPI/releases` | GPL-3.0 | Optional / unverified for Turtle WoW 1.18.1 |
| **Lexara** (`lexara112.dll`) | `https://github.com/xnobus/lexara112/releases` | GPL-3.0 | Optional / unverified for Turtle WoW 1.18.1 |
| **wow_turbo** (`mods/wow_turbo.dll`) | `https://github.com/athei/wow-mods/releases` | MIT | Disabled by default (targets Octo 2026-11-12 `WoW.exe` patch sites) |
| **nampower** (`nampower.dll`) | `https://github.com/Emyrk/nampower/releases` | See upstream repository license (no redistribution rights assumed) | Optional / unverified for Turtle WoW 1.18.1 |
| **VanillaHelpers** (`VanillaHelpers.dll`) | `https://github.com/isfir/VanillaHelpers/releases` | LGPL-3.0 | Optional / unverified for Turtle WoW 1.18.1 |
| **VanillaFixes** (`VanillaFixes.exe`) | Not fetched by upstream OctoMac (expects client copy) | Verify upstream license before referencing/bundling | Not bundled; user/client-supplied only |
| **UnitXP SP3** (`UnitXP_SP3.dll`) | Not fetched by upstream OctoMac (no release feed) | Verify upstream license before referencing/bundling | Not bundled; unverified for Turtle WoW 1.18.1 |
| **VanillaMultiMonitorFix** | Not fetched by upstream OctoMac | Verify upstream license before referencing/bundling | Not bundled; unverified for Turtle WoW 1.18.1 |
| **libSiliconPatch** (`mods/libSiliconPatch.dll`) | WoWSilicon ecosystem | Verify exact repo & license before integrating | Not bundled; written for original 1.12.1 |
| **transmogfix.dll** | OctoWoW client | N/A (Octo-specific) | Excluded (Octo-specific) |
| **OctoLogin.dll** | `https://github.com/fmustafayaman/OctoLogin` | Third-party (Octo-specific) | Excluded (Octo-specific) |

---

## 6. Fonts & Proprietary Game Files (Never Redistributed)

- **Friz Quadrata (ITC)**: Proprietary game font. Upstream extracts `Fonts\FRIZQT__.TTF` locally from the user's own `Data/fonts.MPQ` into launcher app support cache. Never redistribute.
- **World of Warcraft / Turtle WoW game client files**: Proprietary/third-party content. Never bundled in source control or release artifacts.

---

## 7. Upstream Design References Cited by OctoMac

- **Tentacle**: `https://gitea.com/lebron/tentacle` (MIT) — OctoWoW distribution format & Octo 1.18.1 build `7272` executable patch offsets.
- **matasarei/wow-launcher**: `https://github.com/matasarei/wow-launcher` (MIT) — macOS game launch recipe.
- **OctoWoW/OctoLauncher**: `https://octowow.st/git/OctoWoW/OctoLauncher` (MIT) — Octo forum news feed and legacy archive metadata (removed/disabled for game services in this project).

## 0.2.0 FEX preview (supersedes earlier runtime defaults)

FEX only on Apple Silicon macOS 26.5+. Download the existing pinned WoWSilicon Preview3.3.0 ZIP directly on first Play. No runtime redistribution. Default Metal. Opt-in DXVK 3.1.1 (zlib, `dxvk-kosmickrisp/d3d9.dll`, 20064716 bytes, SHA-256 `2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab`) uses the included KosmicKrisp driver. Existing client DLLs are preserved.

- **KosmicKrisp** (`lib/external/libvulkan_kosmickrisp.dylib`, `lib/vulkan/icd.d/KosmicKrisp_icd.json`): Shipped inside the pinned WoWSilicon `Preview3.3.0` archive and SHA-256 verified by `RuntimeInstaller`. Refer to the upstream WoWSilicon repository and bundled driver license notices; Tortoise does not redistribute this archive.

## Community features in 0.3.0

The dashboard, addon and mod workflows reference noinstances/OctoMac 0.1.17 (248bb41, MIT), in particular PlayView.swift, AddonsView.swift, ModsView.swift, DllMods.swift and ModReleases.swift. The original MIT notice is retained. The launcher does not bundle third-party addons or mod DLLs. Each download is initiated by the user, from the author's public repository.

Starter addons come from https://github.com/shagu (pfUI, pfQuest, ShaguTweaks, ShaguDPS and ShaguPlates). Author licenses and notices stay in the downloaded trees. The archive fallback uses the exact Git revisions, byte counts and SHA-256 values in Sources/TortoiseCore/Community.swift. Git installs use the repository branch and are not pinned snapshots.

Optional Windows DLLs are obtained directly from the following release pages. The reviewed versions, lengths, SHA-256 values and recognized prior hashes are in Community.swift. No executable patches from OctoMac are applied.

- [ClassicAPI v1.26.1](https://github.com/brues-code/ClassicAPI/releases/tag/v1.26.1) by brues-code, GPL-3.0
- [lexara112 1.1.0](https://github.com/xnobus/lexara112/releases/tag/1.1.0) by Nobus and Aethus, GPL-3.0
- [nampower v4.6.3](https://github.com/Emyrk/nampower/releases/tag/v4.6.3) by Emyrk, see the upstream repository license. No redistribution rights assumed.

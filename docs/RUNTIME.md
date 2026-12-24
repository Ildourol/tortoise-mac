# Apple Silicon Runtime

Architecture and audit of the macOS Apple Silicon runtime stack derived from `upstream/octomac` (`248bb41`) and referencing **WoWSilicon** (`https://github.com/WoWSilicon/WoWSilicon`).

> **Environment note**: Everything regarding Wine execution, Rosetta 2, FEX, Metal HUD, Retina scaling, and FPS behavior **Requires Apple Silicon macOS testing**.

---

## 1. Pinned Runtime Components (Verified (source))

From `upstream/octomac/Sources/OctoCore/LauncherHome.swift:86-164`:

| Component | Source URL | Size (bytes) | SHA-256 | Notes |
|---|---|---|---|---|
| **Wine 11.13 runtime (`wine-runtime-r17`)** | `https://github.com/WoWSilicon/WoWSilicon/releases/download/wine-runtime-r17/WoWSilicon-WineRuntime-r17.tar.xz` | `63,744,856` | `dc67cf0c2dd1e4c1cfaffe924f4737aaa594645b135a7973ac3505c83c70f882` | x86_64 Wine (WineAndAqua `37540b5` + WoWSilicon 3.2.2 patches), MoltenVK, **MTLd3D 0.7.0** builtin `d3d9`. Runs under **Rosetta 2**. |
| **WoWSilicon 3.2.2 payload DMG** | `https://github.com/WoWSilicon/WoWSilicon/releases/download/v3.2.2/WoWSilicon-3.2.2.dmg` | `160,097,681` | `53771ef7595371cdd31db1a1269df481750c4e33f479ad862bb94376427d894c` | Mounted read-only to extract 3 files below; `WoWSilicon.app` is **never** launched. |
| ↳ **`winerosetta.dll`** | Inside DMG: `.../Patching/winerosetta/winerosetta.dll` | `11,264` | `6178fac1e7b00ce67b3fa9868b577789bb8d2911d97836b2bd06168cb1b6ec29` | MIT (`Gcenx/winerosetta`). Emulates ARPL / FCOMP under Rosetta 2 (Octo anti-cheat needed it; verify if clean Turtle 1.18.1 needs it). |
| ↳ **`x87sidecar` v1.7.0** | Inside DMG: `.../Patching/x87sidecar/x87sidecar` | `527,344` | `30c151a7f5b583ca2a2b51f57b1b52d5ad3a3ede7b87d782c27c950486e9a10f` | MIT (`athei/x87sidecar`). Accelerates x87 floating-point math under Rosetta 2 via `X87_SIDECAR_PATH`. |
| ↳ **D9VK 1.10.3 `d3d9.dll`** | Inside DMG: `.../Patching/d9vk/d3d9.dll` | `3,399,680` | `033cef34aafc409075c764684cd97751903f5850b4f8b9d9c09eb5b6e882045e` | zlib. DXVK D3D9→Vulkan/MoltenVK with hardware-cursor scaling patch. |
| **FEX runtime (`wine-fex-r18`, `Preview3.3.0`)** | `https://github.com/WoWSilicon/WoWSilicon/releases/download/Preview3.3.0/WoWSilicon_3.3.0_Preview.zip` | `199,199,827` | `b9d7c9606c526903da017066dc643b656517fef368a3d14f39c1d7a417392e8a` | **Experimental**. arm64 Wine 11.13 + FEX + **MTLd3D 0.13**. macOS **26.5+** gated (`LauncherHome.swift:62-64`). **No mirror** (LGPL unpublished patches `0014`–`0018`). |

> **Upstream mirror isolation**: `LauncherHome.swift:88` points fallback mirrors at `https://gitlab.com/api/v4/projects/noinstances%2Foctomac/packages/generic/wowsilicon`. Our project must **not** rely on upstream's personal GitLab mirror long-term (use GitHub primary, and never mirror `Preview3.3.0` without full corresponding LGPL source).

---

## 2. Translation Layers & Wine Status (`0.3.0` vs Legacy `v0.1.1`)

On `main` (`0.3.0`, `eff9980`), `LauncherModel.runtime` is `let runtime: WineRuntime = .fex`, and `GameLauncher` / `RuntimeInstaller` default to `.fex` (`macOS 26.5+`). In `Sources/TortoiseCore/RuntimeConfig.swift`, `.rosetta` is marked **legacy** — users on macOS 15 through 26.4 are directed to Tortoise **`v0.1.1`**.

| Layer | Status in `0.3.0` | Notes |
|---|---|---|
| **FEX + native ARM64 Wine 11.13 (`r18`)** | **Default in `0.3.0` (Experimental, macOS 26.5+ only)** | Uses separate `Prefix-FEX/` (with `.tortoise-ready` marker and `GameLauncher.prefixComplete` check), sets `FEX_HOSTFEATURES=disableafp`, supports **MTLd3D** (default) or opt-in **DXVK 3.1.1 + KosmicKrisp**, omits `winerosetta.dll`. |
| **Rosetta 2 + x86_64 Wine 11.13 (`r17`)** | **Legacy in `RuntimeConfig.swift` (`v0.1.1` baseline)** | Historical default for macOS 15–26.4 (`Prefix/`, `x87sidecar --probe`, optional `winerosetta.dll` and D9VK 1.10.3). |

- **`RuntimeInstaller` FEX lifecycle (`Sources/TortoiseCore/RuntimeInstaller.swift`)**:
  - `fexInstalled`: checks `Runtime/` directory, `.sha256` marker, and presence/executability of 11 critical files.
  - `verifiedFEX()`: validates SHA-256 of all **11 critical files** (including `bin/wine`, `bin/wineserver`, `libwow64fex_macos.so`, `libarm64ecfex_macos.so`, `xtajit.dll`, `xtajit64.dll`, `lib/external/libvulkan_kosmickrisp.dylib`, `lib/vulkan/icd.d/KosmicKrisp_icd.json`, and `dxvk32.dll`).
  - `installFEX(enforcePlatformGate:progress:)`: extracts `WoWSilicon_3.3.0_Preview.app/Contents/Resources/Wine/*` and `dxvk-kosmickrisp/d3d9.dll` (placed as `dxvk32.dll`, exact size `20,064,716` bytes, SHA-256 `2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab`), verifies all 11 critical files, and swaps into `Runtime/wine-fex-r18` atomically via `renamex_np(..., RENAME_SWAP)`.
  - `removeFEX(resetPrefix:)`: safely trashes `Prefix-FEX` or `Runtime/wine-fex-r18`.

---

## 3. Graphics Renderers & Translation

| Renderer | Runtime Support | Launch Env / Config | Status |
|---|---|---|---|
| **MTLd3D** (`0.7.0` in r17, `0.13` in r18) | FEX & Legacy Rosetta 2 | `WINEDLLOVERRIDES=d3d9=b`, `MTLD3D_CONFIG=color.space=<accurate\|passthrough>[;present.maxFps=<N>]` | Built-in **default** in `0.3.0` (`fexRendererV2`); **requires Turtle 1.18.1 testing** |
| **DXVK 3.1.1 + KosmicKrisp** (`dxvk32.dll`) | FEX (`0.3.0`) | Pinned `dxvk-kosmickrisp/d3d9.dll` (`20,064,716` B, SHA-256 `2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab`), UserDefaults key `fexRendererV2`, `KosmicKrisp_icd.json` | **Opt-in (OFF by default)** in `0.3.0`; **requires Apple Silicon macOS 26.5+ testing** |
| **D9VK / DXVK 1.10.3** (`d3d9.dll`) + **MoltenVK** | Legacy Rosetta 2 (`v0.1.1`) | `WINEDLLOVERRIDES=d3d9=n,b`, `VK_DRIVER_FILES=<wine>/lib/vulkan/icd.d/MoltenVK_icd.json`, `DXVK_ASYNC=1`, optional `DXVK_FRAME_RATE=<N>` | Opt-in deployment from `kit/` with `.tortoise/backups/d3d9.dll.original` backup (`GameLauncher.rollbackD9VK`) |

Common env vars set by `GameLauncher.swift:316-332`:
- `MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS=1`
- `WINE_LARGE_ADDRESS_AWARE=1`
- `MTL_HUD_ENABLED=1|0` and (when enabled) `MTL_HUD_ALIGNMENT=<pos>`
- `X87_SIDECAR_PATH=<kit>/x87sidecar` (when probe passed)
- `WOWSILICON_SPATIAL_AUDIO_MODE=fixed`, `WOWSILICON_NORMALIZE_AUDIO=1`, plus control file paths inside `Home/`

---

## 4. Display, Scaling, HUD, FPS & Battery Controls

Preserved via `DisplayMatch.swift` (all **Verified (source)**):
- **Window modes** (`Config.wtf` keys `gxWindow`, `gxMaximize`): `.game` (untouched), `.fullscreen` (`0`, `0`), `.windowed` (`1`, `0`), `.maximized` (`1`, `1`).
- **Resolution** (`gxResolution`): `.matchDisplay` (pixels if Retina else points) or `.game` (untouched).
- **RetinaMode**: Reads/sets `HKCU\Software\Wine\Mac Driver\RetinaMode` (`y`/`n`) via `user.reg` check + `wine reg add` (`DisplayMatch.swift:197-238`).
- **Cursor scaling**: Handled by WoWSilicon's patched D9VK 1.10.3 `d3d9.dll` (hardware-cursor scaling patch noted in `LauncherHome.swift:158`).
- **Colors** (MTLd3D only): `.accurate` (`accurate`) vs `.vivid` (`passthrough`, default).
- **Metal Performance HUD**: Toggleable + 9-position alignment (`topleft` .. `bottomright`, default `topcenter`).
- **FPS limit**: `0` (off), `30`, `40`, `60`, `90`, `120` (applied via `DXVK_FRAME_RATE` or `MTLD3D_CONFIG` `present.maxFps`). `DisplayOptions.recommended(memory:graphicsBudget:)` (`DisplayMatch.swift:223-229`) selects `retina: .off, frameRateLimit: 60` on constrained/8 GiB Macs or `frameRateLimit: 60, limitOnBatteryOnly: true` otherwise (saved user settings always win).
- **Battery-aware cap**: `limitOnBatteryOnly` uses IOKit (`IOPSCopyPowerSourcesInfo` / `kIOPMBatteryPowerKey`, `DisplayMatch.swift:5-23`) so FPS limit applies only on battery power.

---

## 5. Launch Pipeline & Diagnostics

1. Optional `VanillaFixes.exe <exe>` wrapper **only if `VanillaFixes.exe` exists** in client root (`GameLauncher.swift:336-341`); otherwise launches `<exe>` directly (`WoW.exe` when unpatched).
2. Clears `WDB/` cache before start (`GameLauncher.swift:270-278`) — make configurable if desired for custom servers.
3. Kills stale `wineserver -k`, rotates `Logs/last-launch.log` (5 kept), spawns `wine` with `cwd = client.root` and `stdin = /dev/null`.
4. Monitors exit code (VanillaFixes cancel=2, error=1), `wineIsRunning()` via `/bin/ps`, `Errors/*.txt`, and `MacCrashReport.newest` (`.ips`, `bug_type == 309`).

---

## 6. Runtime Selection & Clean-Vanilla Launch Rules (Implemented in Phase 3)

Implemented in `Sources/TortoiseCore/{RuntimeConfig,RuntimeInstaller,DisplayMatch,GameLauncher,DiagnosticsReport}.swift`:

- Detect CPU arch (`HostPlatform.isAppleSilicon`, arm64 vs x86_64) and macOS version (`RuntimeInstaller.validateHost`).
- **Default in `0.3.0` (`eff9980`)**: **`WineRuntime.fex`** on Apple Silicon **macOS 26.5+** (`LauncherModel.runtime = .fex`, `GameLauncher` / `RuntimeInstaller` default `.fex`). `.rosetta` (`wine-r17` + `x87sidecar`) is marked **legacy** in `RuntimeConfig.swift`; users on macOS 15–26.4 are directed to Tortoise `v0.1.1`.
- **LGPL compliance**: Zero mirrors for `Preview3.3.0` (unpublished arm64 patches `0014`–`0018`).
- **Clean vanilla Turtle WoW `1.18.1-7272` defaults** (`LaunchOptions`):
  - Launches **`WoW.exe`** directly — zero `OctoExe` / `WoW_Octo.exe`, zero `ExeTweaks`, zero `transmogfix.dll` / `OctoLogin.dll`, leaves `twdiscord.dll` / `twloader.dll` / `TurtleWoW.exe` / `TWPatcher.exe` untouched.
  - `d9vkPolicy = .none` (default uses builtin MTLd3D without adding `d3d9.dll` to client folder); opt-in `.useExistingIfPinned` or `.deployFromKit` (with `.tortoise/backups/d3d9.dll.original` backup and `GameLauncher.rollbackD9VK`).
  - `wineRosettaPolicy = .none` (default leaves `mods/` and `dlls.txt` untouched); opt-in `.deployToMods` under Rosetta 2 only (backs up `dlls.txt`).
  - `useVanillaFixesIfPresent = false` (default launches `WoW.exe` directly even if `VanillaFixes.exe` is later added).
  - Applies and audits `ServerProfile` via `RealmlistManager` before launch when configured; refuses launch if `octowow.st` override persists.
- First dry-run check command on MacBook Air M4:
  ```bash
  swift run tortoise runtime status
  swift run tortoise runtime plan "/path/to/1.18.1-7272-Hotfix-2026-04-12"
  ```

---

## 7. Verified WoWSilicon Upstream Findings (`upstream/wowsilicon` @ `2d383ff`)

> **License wall**: `WoWSilicon` app Swift code is **GPL-3.0-or-later** (`Copyright (C) 2025 tairasu`). Tortoise is MIT-licensed — **do not copy GPL-3.0 Swift source**. Reimplement ideas cleanly and rely on pinned runtime archives/patches.

### 7.1 Wine Patches (`Packaging/WineRuntime/patches/0001`–`0013`, LGPL-2.1+)
- **`0001`** (`winemac.drv`): `impl_from_client_surface(...)` cast fix for `dxmt_macdrv_win_data`.
- **`0002`** (`wined3d`): Relaxes MoltenVK FL10 feature checks (`geometryShader`, `pipelineStatisticsQuery`, `shaderCullDistance`).
- **`0003`** (`ntdll`): Cooperative `x87sidecar` Mach handshake (`X87_SIDECAR_BOOTSTRAP`, `X87_COOP_MSGH_ID = 0x78383721`) — works **without `get-task-allow`** for signed/notarized apps.
- **`0004`** (`winemac.drv`): Normalizes top-level client surface origin to `(0, 0)`.
- **`0005`** (`winemac.drv`): Uses macOS input-source language in `get_layout_hkl`.
- **`0006`** (`dsound`): Hot-switches audio output when macOS default playback device changes (AirPods/Bluetooth without restart).
- **`0007`** (`winecoreaudio.drv`): Apple `kAudioUnitSubType_SpatialMixer` (`off`/`fixed`) + dynamic-range normalization (`threshold 0.12`, `ratio 0.25`, `makeup 1.8`).
- **`0008`** (`wininet`): Short-circuits dead legacy `/alert` GET requests (`WOWSILICON_BLOCK_LEGACY_ALERTS`).
- **`0009`** (`winemac.drv`): Debounces unchanged `applicationDidChangeScreenParameters:` callbacks (eliminates EDR headroom stutter).
- **`0010`** (`winemac.drv`): Replaces `[NSCursor hide]` with 1×1 transparent cursor to stop 120 Hz Metal present stalls (~107 fps drops).
- **`0011`** (`winemac.drv`): Drops trackpad momentum-phase scroll events so camera zoom does not overshoot.
- **`0012`** (`winemac.drv`): Weak-links `GameController.framework` and adds `GCMouse` raw delta input (`MOUSE_MOVED_RAW`).
- **`0013`** (`ntdll`/`shell32`): Keeps Windows user profile inside Wine prefix instead of creating `$HOME/Wine`.

### 7.2 Lock Facts & Cautionary Notes
- **Wine base**: `WineAndAqua/wine` branch `wine-11.13-macos`, commit `37540b5d94ac1c86e2599ef55d7f3a15e3237ce8`.
- **MTLd3D rollback**: `3.2.0` tried `0.10.0`, but `3.2.2` **reverted MTLd3D back to `v0.7.0`** as a hotfix (`docs/releases/3.2.2.md:3`). Keep `wine-runtime-r17` (`MTLd3D v0.7.0`) as Tortoise's baseline.
- **x87sidecar `v1.7.0`**: MIT (`Copyright (c) 2025 Lifeisawful`), tarball SHA-256 `b768336e0ad556807156cecd533423285c8ec654f4fdb9c0623124d8b12c0865`, binary SHA-256 `30c151a7f5b583ca2a2b51f57b1b52d5ad3a3ede7b87d782c27c950486e9a10f`.
- **DXVK 3.1 + KosmicKrisp** (macOS 26+, experimental): `dxvk-3.1-cursor-scale.patch` adds `d3d9.enlargeHardwareCursor` (`1|2|4`); `dxvk-3.1-kosmickrisp.patch` disables unsupported features; `install-kosmickrisp.sh` installs dual Vulkan ICDs (`MoltenVK_icd.json` + `KosmicKrisp_icd.json`).
- **Audio helper**: `tools/wine-audio-helper/wowsilicon-audio.c` (compiled to `wowsilicon-audio.exe`) supports `list`, `snapshot`, `set`, `clear`, `set-input`, `clear-input`, and stereo `test` tone.

### 7.3 Clean-Room Adoption Plan for Tortoise
| Feature | Action | Notes |
|---|---|---|
| Option-as-Alt (`LeftOptionIsAlt`/`RightOptionIsAlt` in `user.reg`) | **ADOPT (clean-room)** | Pure Wine `Mac Driver` registry toggle; great macOS WoW keybind win. |
| `dxvk.conf` (`d3d9.enlargeHardwareCursor`) & `mtld3d.conf` (`cursor.scale`, HDR) | **ADOPT (clean-room)** | Fixes tiny Retina cursors without modifying `WoW.exe`. |
| Custom `KEY=VALUE` env-var editor (stripping protected keys) | **ADOPT (clean-room)** | Safe power-user override panel. |
| Wine bottle path guard (reject `/`, `~`, system dirs) | **ADOPT (clean-room)** | Defense-in-depth for custom prefix paths. |
| Folder R/W troubleshooting probes + `os.OSSignposter` | **ADOPT (clean-room)** | Local diagnostics & profiling with zero network/telemetry. |
| Spatial audio / normalize toggles + audio device picker | **EVALUATE** | Verify `wowsilicon-audio.exe` presence in `wine-runtime-r17` on MacBook Air M4. |
| KosmicKrisp + DXVK 3.1.1 (macOS 26.5+) | **Adopted (Opt-in)** | Pinned `dxvk-kosmickrisp/d3d9.dll` (`dxvk32.dll`, `20,064,716` B, SHA-256 `2a8f5f76...`) + `KosmicKrisp_icd.json` in `0.3.0` (`fexRendererV2`, OFF by default). |
| `libDllLdr.dll` (`DivxDecoder.dll` patch) | **EVALUATE** | Test only if needed on Turtle WoW `1.18.1-7272`. |
| `rosettax87` | **SKIP** | No license file in repo; keep MIT `x87sidecar` `v1.7.0`. |
| `libSiliconPatch` / `vanilla-tweaks.exe` | **SKIP (default OFF)** | Hardcoded for stock 1.12.1/3.3.5a; unverified on Turtle WoW `1.18.1-7272`. |
| `TelemetryService` | **NEVER** | Sends `install_id` + user `realmlist` externally; violates Tortoise privacy contract. |

## 0.2.0 FEX preview (supersedes earlier runtime defaults)

FEX only on Apple Silicon macOS 26.5+. Download the existing pinned WoWSilicon Preview3.3.0 ZIP directly on first Play. No runtime redistribution. Default Metal. Opt-in DXVK 3.1.1 (zlib, dxvk-kosmickrisp/d3d9.dll, 20064716 bytes, SHA-256 2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab) uses the included KosmicKrisp driver. Existing client DLLs are preserved.

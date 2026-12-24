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

## 2. Translation Layers & Wine Status

| Layer | Status | Notes |
|---|---|---|
| **Rosetta 2 + x86_64 Wine 11.13 (`r17`)** | **Default (stable in OctoMac; unverified on Turtle 1.18.1)** | Uses `Prefix/`, `x87sidecar --probe` (`GameLauncher.swift:160-173`), optional `winerosetta.dll`. |
| **FEX + native ARM64 Wine 11.13 (`r18`)** | **Experimental (macOS 26.5+ only)** | Uses separate `Prefix-FEX/` (arm64 Wine cannot share x86_64 prefix, `LauncherHome.swift:39-47`), sets `FEX_HOSTFEATURES=disableafp` (`GameLauncher.swift:330-332`), **MTLd3D only** (no MoltenVK/D9VK), omits `winerosetta.dll`. |
| **Native ARM64 Wine (future)** | **Track upstream WoWSilicon** | Monitor WoWSilicon releases for published arm64 source/locks before considering mirroring or default promotion. |

**Phase 3 fix needed**: Add an explicit Apple Silicon vs Intel CPU check (do not rely solely on `/usr/libexec/rosetta/runtime` presence).

---

## 3. Graphics Renderers & Translation

| Renderer | Runtime Support | Launch Env (`GameLauncher.swift:298-315`) | Status |
|---|---|---|---|
| **MTLd3D** (`0.7.0` in r17, `0.13` in r18) | Rosetta 2 & FEX | `WINEDLLOVERRIDES=d3d9=b`, `MTLD3D_CONFIG=color.space=<accurate\|passthrough>[;present.maxFps=<N>]` | Built-in default fallback; **requires Turtle 1.18.1 testing** |
| **D9VK / DXVK 1.10.3** (`d3d9.dll`) + **MoltenVK** | Rosetta 2 only | `WINEDLLOVERRIDES=d3d9=n,b`, `VK_DRIVER_FILES=<wine>/lib/vulkan/icd.d/MoltenVK_icd.json`, `DXVK_ASYNC=1`, optional `DXVK_FRAME_RATE=<N>` | **Gap to fix in Phase 3**: upstream only checks client `d3d9.dll` SHA-256 (`GameLauncher.swift:245`), never copies it from `kit/`. Decide explicit opt-in deployment or user toggle. |
| **KosmicKrisp** | Not in upstream `octomac` (`248bb41`) | N/A | **Assumption / Unverified** — evaluate from future WoWSilicon releases; do not mark stable or integrate without hardware testing. |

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
- **FPS limit**: `0` (off), `30`, `40`, `60`, `90`, `120` (applied via `DXVK_FRAME_RATE` or `MTLD3D_CONFIG` `present.maxFps`).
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
- Default to **Rosetta 2 + Wine r17** on Apple Silicon macOS 15+.
- Gate **FEX + Wine r18** behind **macOS 26.5+** and Apple Silicon, labeled **Experimental** (zero mirrors; LGPL compliant).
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

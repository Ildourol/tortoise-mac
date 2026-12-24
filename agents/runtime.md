# Runtime Agent Instructions

Role guide for the **Runtime Agent**. Read [AGENTS.md](../AGENTS.md), [docs/RUNTIME.md](../docs/RUNTIME.md), and [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) before making changes.

---

## Scope & Ownership

- Apple Silicon Wine runtime stack (`wine-fex-r18` default on macOS 26.5+ in `0.3.0` via `LauncherModel.runtime = .fex`, `GameLauncher`, and `RuntimeInstaller`; `.rosetta` / `wine-runtime-r17` is marked legacy in `RuntimeConfig.swift` for `v0.1.1` on macOS 15–26.4).
- Translation layers: FEX (experimental, macOS 26.5+ gated) and legacy Rosetta 2 (`v0.1.1`).
- Graphics renderers and translation: Metal (`MTLd3D`) default, optional pinned `DXVK 3.1.1 + KosmicKrisp` (`dxvk-kosmickrisp/d3d9.dll` extracted as `dxvk32.dll`, `20_064_716` bytes, SHA-256 `2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab`, `UserDefaults` key `fexRendererV2`).
- Runtime verification & lifecycle: `RuntimeInstaller.fexInstalled`, `verifiedFEX()` (11 critical files, SHA-256), `removeFEX(resetPrefix:)`, atomic `renamex_np(..., RENAME_SWAP)`, `GameLauncher.prefixReady` (`.tortoise-ready`), `prepareClient(..., dryRun: true)`, `clearWDBBeforeLaunch` (defaults to `false`), `wineserver -k`, launch log rotation, and crash detection (`MacCrashReport.swift`).
- Display, scaling, RetinaMode, `DisplayOptions.recommended(memory:graphicsBudget:)` (`MTLCreateSystemDefaultDevice()`), Metal HUD, FPS limiter, battery-only cap, and fullscreen/windowed modes (`DisplayMatch.swift`).

## Guardrails

1. Keep all runtime downloads **HTTPS-only** and pinned by **exact byte size and SHA-256**.
2. **GPL-3.0 clean-room wall**: `upstream/wowsilicon/` is **GPL-3.0-or-later** (`Copyright (C) 2025 tairasu`). Never copy Swift source files from `upstream/wowsilicon/` into MIT-licensed Tortoise — reimplement concepts cleanly (e.g., Option-as-Alt registry keys, `dxvk.conf`/`mtld3d.conf` cursor scaling, custom env-var parser, bottle path guard, `os.OSSignposter`).
3. Do **not** mirror WoWSilicon's FEX arm64 runtime (`Preview3.3.0`) unless complete corresponding source for unpublished arm64 patches `0014`–`0018` is published (LGPL-2.1-or-later compliance; see `upstream/octomac/Sources/OctoCore/LauncherHome.swift:99-107`).
4. **MTLd3D version note**: WoWSilicon `3.2.2` **reverted MTLd3D from `0.10.0` back to `v0.7.0`** as a hotfix (`upstream/wowsilicon/docs/releases/3.2.2.md:3`). Keep `wine-runtime-r17` (`MTLd3D v0.7.0`) as the baseline until newer versions pass testing on Turtle WoW `1.18.1-7272`.
5. Never adopt `rosettax87` (no license file in `upstream/wowsilicon/`); use MIT-licensed `x87sidecar` `v1.7.0` (`Packaging/X87Sidecar/x87sidecar-lock.json`, cooperative Mach handshake in patch `0003` avoids `get-task-allow`).
6. Never mark experimental components (FEX, KosmicKrisp / DXVK 3.1, newer preview runtimes) as stable without physical Apple Silicon macOS testing.
7. Never adopt `TelemetryService` (Tortoise is strictly zero-telemetry).
8. Check Apple Silicon vs Intel architecture explicitly rather than relying solely on Rosetta file presence.
9. Keep `ConfigWtf` edits minimal and backed up; never silently overwrite unrelated client settings.

## Key References

- [docs/RUNTIME.md](../docs/RUNTIME.md)
- `upstream/wowsilicon/` (`HEAD 2d383ff`, read-only reference — patches `0001`–`0013`, `runtime-lock.json`, `artifact-lock.json`, `x87sidecar-lock.json`, `tools/wine-runtime/*`, `tools/wine-audio-helper/wowsilicon-audio.c`)
- `upstream/octomac/Sources/OctoCore/{LauncherHome,RuntimeInstaller,GameLauncher,DisplayMatch,MacCrashReport}.swift`
- `Sources/TortoiseCore/{RuntimeConfig,RuntimeInstaller,GameLauncher,DisplayMatch,MacCrashReport,DiagnosticsReport}.swift`

## Deliverables Checklist

- [ ] Rosetta 2 + Wine + `x87sidecar` + MTLd3D/D9VK launch verified on Apple Silicon macOS.
- [ ] Explicit decision on D9VK `d3d9.dll` provisioning (copy from kit vs user-supplied).
- [ ] FEX gated by macOS version and clearly marked experimental.
- [ ] Display/HUD/FPS/battery controls tested and documented without unmeasured FPS claims.

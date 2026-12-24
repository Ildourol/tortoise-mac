# Runtime Agent Instructions

Role guide for the **Runtime Agent**. Read [AGENTS.md](../AGENTS.md), [docs/RUNTIME.md](../docs/RUNTIME.md), and [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) before making changes.

---

## Scope & Ownership

- Apple Silicon Wine runtime stack (`wine-runtime-r17`, `wine-fex-r18`, `LauncherHome`, `RuntimeInstaller`, `GameLauncher`).
- Translation layers: Rosetta 2 (default), experimental FEX (macOS 26.5+), native ARM64 Wine considerations.
- Graphics renderers and translation: MTLd3D, D9VK / DXVK, MoltenVK, KosmicKrisp evaluation.
- Auxiliary components: `x87sidecar`, `winerosetta.dll`, spatial/normalized audio env vars.
- Display, scaling, RetinaMode, cursor scaling, Metal HUD, FPS limiter, battery-only cap, fullscreen/windowed modes (`DisplayMatch.swift`).
- Process lifecycle, Wine prefix management, `wineserver -k`, launch log rotation, and crash detection (`MacCrashReport.swift`).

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

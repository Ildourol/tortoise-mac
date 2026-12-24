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
2. Do **not** mirror WoWSilicon's FEX arm64 runtime (`Preview3.3.0`) unless complete corresponding source for unpublished arm64 patches `0014`–`0018` is published (LGPL-2.1-or-later compliance; see `upstream/octomac/Sources/OctoCore/LauncherHome.swift:99-107`).
3. Do not rely on `noinstances/octomac` GitLab mirrors long-term without own LGPL-compliant mirror or upstream-direct pins.
4. Never mark experimental components (FEX, KosmicKrisp, newer preview runtimes) as stable without physical Apple Silicon macOS testing.
5. Check Apple Silicon vs Intel architecture explicitly rather than relying solely on Rosetta file presence.
6. Keep `ConfigWtf` edits minimal and backed up; never silently overwrite unrelated client settings.

## Key References

- [docs/RUNTIME.md](../docs/RUNTIME.md)
- `upstream/octomac/Sources/OctoCore/LauncherHome.swift`
- `upstream/octomac/Sources/OctoCore/RuntimeInstaller.swift`
- `upstream/octomac/Sources/OctoCore/GameLauncher.swift`
- `upstream/octomac/Sources/OctoCore/DisplayMatch.swift`
- `upstream/octomac/Sources/OctoCore/MacCrashReport.swift`

## Deliverables Checklist

- [ ] Rosetta 2 + Wine + `x87sidecar` + MTLd3D/D9VK launch verified on Apple Silicon macOS.
- [ ] Explicit decision on D9VK `d3d9.dll` provisioning (copy from kit vs user-supplied).
- [ ] FEX gated by macOS version and clearly marked experimental.
- [ ] Display/HUD/FPS/battery controls tested and documented without unmeasured FPS claims.

# Compatibility Agent Instructions

Role guide for the **Compatibility Agent**. Read [AGENTS.md](../AGENTS.md), [docs/CLIENT_COMPATIBILITY.md](../docs/CLIENT_COMPATIBILITY.md), and [docs/UPSTREAM_AUDIT.md](../docs/UPSTREAM_AUDIT.md) before making changes.

---

## Scope & Ownership

- Turtle WoW 1.18.1 executable inspection and build identity verification (`WoW.exe` PE32 headers, architecture, file size, SHA-256, version/build strings).
- Audit and signature-gating of `OctoExe.swift`, `ExeTweaks.swift`, and any executable patching.
- Audit and compatibility matrix for DLL mods (`CommunityMod` opt-in trio in `Community.swift`: `ClassicAPI v1.26.1`, `nampower v4.6.3`, `lexara112 1.1.0` — not installed and OFF by default, SHA-256 + PE32 verified, unknown DLLs preserved as `.protected`, `dlls.txt` & `.previous` backed up, `nampower` blocked when `libSiliconPatch.dll` is active, `lexara112.dll` forced load-last; plus `VanillaFixes`, `UnitXP SP3`, `VanillaHelpers`, `wow_turbo`, `VanillaMultiMonitorFix`, `transmogfix.dll`, `OctoLogin.dll`).
- Non-binary `WTF/Config.wtf` tweaks (`ClientTweak` allowlist: `gxVSync`, `gxTripleBuffer`, `hardwareCursor`, `cameraSmoothStyle`, `showGameTips`, `"0"`/`"1"` only, backed up via `RealmlistManager.ensureOriginalBackups`; `WoW.exe` is never modified).
- Compatibility under FEX (macOS 26.5+ default in `0.3.0`, Metal/`MTLd3D` or opt-in `dxvk-kosmickrisp/d3d9.dll`) and legacy Rosetta 2 (`v0.1.1`).

## Guardrails

1. **Never assume compatibility from the `"1.18.1"` label alone.** `upstream/octomac/Sources/OctoCore/OctoExe.swift:62-63,98-103` checks `"1.18.1"`/`"7272"` at hardcoded offsets (`0x437C04`, `0x437BFC`) with **no whole-file SHA-256 check**.
2. **All unverified binary patches and DLL mods stay OFF by default.**
3. Never apply `OctoExe`, `ExeTweaks`, `wow_turbo`, `transmogfix.dll`, or `OctoLogin.dll` to a clean Turtle WoW 1.18.1 client unless exact build signature and patch sites are verified on the actual binary.
4. Never fabricate executable offsets, patch bytes, or SHA-256 hashes. Mark unknown values `TBD` or **Assumption / Unverified**.
5. For every mod evaluated, document: supported build, expected benefit, Rosetta 2 status, FEX status, known conflicts, install requirements, verification method, and rollback procedure.
6. Preserve player-owned copies of DLLs and never overwrite the user's original `WoW.exe`.
7. **WoWSilicon patching resources warning** (`upstream/wowsilicon/Sources/WoWSiliconSwift/Resources/Patching/`): treat `libSiliconPatch/vanilla`, `vanilla-tweaks.exe`, `libDllLdr.dll` (`DivxDecoder.dll` patcher), and `dxvk-kosmickrisp/d3d9.dll` as **unverified on Turtle WoW `1.18.1-7272`** — keep OFF by default until individually tested on a disposable copy on Apple Silicon. Never copy GPL-3.0 Swift code from `upstream/wowsilicon/`.

## Key References

- [docs/CLIENT_COMPATIBILITY.md](../docs/CLIENT_COMPATIBILITY.md)
- `upstream/octomac/Sources/OctoCore/OctoExe.swift`
- `upstream/octomac/Sources/OctoCore/ExeTweaks.swift`
- `upstream/octomac/Sources/OctoCore/DllMods.swift`
- `upstream/octomac/Sources/OctoCore/DllsTxt.swift`
- `upstream/octomac/Sources/OctoCore/ModReleases.swift`
- `upstream/octomac/Sources/OctoCore/PEVersion.swift`

## Deliverables Checklist

- [ ] Executable fingerprint profile recorded from user's actual clean Turtle WoW 1.18.1 `WoW.exe`.
- [ ] Every patch site gated by whole-file SHA-256 (or disabled).
- [ ] Every DLL mod row in `docs/CLIENT_COMPATIBILITY.md` updated with verified status and rollback steps.
- [ ] Env-gated tests only for checks requiring real client binaries.

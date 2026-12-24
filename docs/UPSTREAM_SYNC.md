# Upstream Synchronization

Procedure for incorporating future improvements from **OctoMac** and **WoWSilicon** without introducing OctoWoW dependencies or losing project customizations.

---

## 1. Tracked Upstream References

| Upstream | URL | Pinned Ref / Version | License | Local Location |
|---|---|---|---|---|
| **OctoMac** | `https://gitlab.com/noinstances/octomac` | `248bb41` (`OctoMacLauncher 0.1.17`) | MIT | `upstream/octomac/` (read-only, gitignored) |
| **WoWSilicon** | `https://github.com/WoWSilicon/WoWSilicon` | `2d383ff` (`v3.2.2`, `wine-runtime-r17`, `x87sidecar v1.7.0`, `Preview3.3.0` experimental FEX) | **GPL-3.0-or-later** (app Swift source), LGPL-2.1+ (Wine & patches `0001`–`0013`), MIT (`winerosetta`, `x87sidecar`, `vanilla-tweaks`, FEX), zlib (MTLd3D, D9VK) | `upstream/wowsilicon/` (read-only, gitignored; **NEVER copy GPL-3.0 Swift code**) |

---

## 2. Separation Boundaries

To keep upstream merges clean, separate code into:
1. **Upstream-compatible core** (keep close to `upstream/octomac`): `AddonCheckout`, `DisplayMatch`, `DllsTxt`, `PEInspector` (extended from `PEVersion`), `MacCrashReport`, `MPQ`, `ToolRunner`, `RuntimeInstaller`, `Theme`, `DisplayView`, `TestSupport`.
2. **Project-specific modules** (never overwritten by upstream syncs): `ClientInspector`, `ClientImporter`, `ZipInstaller`, `ServerProfile` (`RealmSnapshot`), `RealmlistManager`, `PatchManager`, `ExeSignatureGate`, `Community` (`StarterAddon`, `CommunityMod`, `ClientTweak`), `OctoIsolation`, `SafeFS`, `TweaksView`, custom branding/assets, release config.
3. **Excluded upstream modules** (do not re-import): `OctoSite`, `AnnouncementsMonitor`, `RealmStatus` (Octo scraper), `ManifestFetcher.officialURL`, `HDModule` Octo/Reforged catalogs, `transmogfix.dll`, `OctoLogin.dll`, `oldClientArchives`.

---

## 3. Sync Procedure (OctoMac)

1. Check out / inspect updates in `upstream/octomac/` (never commit edits directly inside it):
   ```bash
   git -C upstream/octomac fetch origin
   git -C upstream/octomac log --oneline 248bb41..origin/main
   ```
2. Review diffs selectively — **never blind-merge**. Reject any commit that re-enables OctoWoW game endpoints, unverified binary patches, or hidden anti-bot scrapers.
3. Port approved fixes/improvements into our standalone package, preserving all ADRs in [DECISIONS.md](DECISIONS.md).
4. Re-run the full offline test suite (including zero-OctoWoW-network and patch-gate regression tests).
5. Update:
   - Pinned commit reference in this document and `AGENTS.md`
   - `THIRD_PARTY_NOTICES.md` (if any new dependency, runtime, or license changed)
   - `CHANGELOG.md` (documenting ported commits and skipped changes)
   - `TASKS.md` (if new macOS verification items were added)

---

## 4. Sync Procedure (WoWSilicon)

1. Refresh the read-only local reference (never commit edits inside it):
   ```bash
   git -C upstream/wowsilicon fetch origin
   git -C upstream/wowsilicon log --oneline 2d383ff..origin/main
   ```
2. Watch `https://github.com/WoWSilicon/WoWSilicon/releases` and inspect `Packaging/WineRuntime/{runtime-lock.json,artifact-lock.json,patches/}` and `Packaging/X87Sidecar/x87sidecar-lock.json`.
3. **GPL-3.0 clean-room rule**: Do **not** copy Swift source files from `upstream/wowsilicon/` into MIT-licensed Tortoise. Reimplement useful ideas cleanly (and **never** adopt `TelemetryService`).
4. Before bumping any runtime pin in `Sources/TortoiseCore/RuntimeConfig.swift`:
   - Confirm **exact byte size** and **SHA-256** checksum over **HTTPS**.
   - Confirm **MTLd3D regressions** (e.g., `3.2.2` reverted MTLd3D from `0.10.0` back to `v0.7.0`).
   - Confirm **license compliance** — never mirror binaries whose complete corresponding LGPL/GPL source is unpublished (e.g., `Preview3.3.0` arm64 Wine patches `0014`–`0018`), and never bundle `rosettax87` (no license file in repo).
   - Update `THIRD_PARTY_NOTICES.md` and `docs/RUNTIME.md`.
   - Keep experimental FEX (`Preview3.3.0`) and opt-in DXVK 3.1.1 + KosmicKrisp (`dxvk32.dll`, `20,064,716` B, SHA-256 `2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab`) flagged **Experimental** / **Opt-in** until tested on physical Apple Silicon macOS with clean Turtle WoW `1.18.1-7272`. Note that in Tortoise `0.3.0`, `.fex` (`macOS 26.5+`) is the active default runtime while `.rosetta` (`v0.1.1`) is legacy.

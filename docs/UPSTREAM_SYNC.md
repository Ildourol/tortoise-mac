# Upstream Synchronization

Procedure for incorporating future improvements from **OctoMac** and **WoWSilicon** without introducing OctoWoW dependencies or losing project customizations.

---

## 1. Tracked Upstream References

| Upstream | URL | Pinned Ref / Version | License | Local Location |
|---|---|---|---|---|
| **OctoMac** | `https://gitlab.com/noinstances/octomac` | `248bb41` (`OctoMacLauncher 0.1.17`) | MIT | `upstream/octomac/` (read-only) |
| **WoWSilicon** | `https://github.com/WoWSilicon/WoWSilicon` | `wine-runtime-r17`, `v3.2.2`, `Preview3.3.0` (experimental FEX) | GPL-3.0 (app), LGPL-2.1+ (Wine), MIT (`winerosetta`, `x87sidecar`, FEX), zlib (MTLd3D, D9VK) | Downloaded on demand by SHA-256 pin; never committed |

---

## 2. Separation Boundaries

To keep upstream merges clean, separate code into:
1. **Upstream-compatible core** (keep close to `upstream/octomac`): `Bencode`, `AddonCheckout`, `DisplayMatch`, `DllsTxt`, `ModReleases`, `PEVersion`, `PieceVerifier`, `MacCrashReport`, `MPQ`, `Tools`, `RuntimeInstaller`, `Theme`, `DisplayView`, `TestSupport`.
2. **Project-specific modules** (never overwritten by upstream syncs): `ClientInspector`, `ClientImporter`, `ZipInstaller`, `ServerProfile`, `RealmlistManager`, `PatchManager`, `ExeSignatureGate`, custom branding/assets, release config.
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

1. Watch `https://github.com/WoWSilicon/WoWSilicon/releases` for updates to Wine runtime, `x87sidecar`, `winerosetta`, DXVK/D9VK, MTLd3D, FEX, and KosmicKrisp.
2. Before bumping any pin in `LauncherHome`:
   - Confirm **exact byte size** and **SHA-256** checksum over **HTTPS**.
   - Confirm **license compliance** — never mirror binaries whose complete corresponding LGPL/GPL source is unpublished (e.g., `Preview3.3.0` arm64 Wine patches `0014`–`0018`).
   - Update `THIRD_PARTY_NOTICES.md` and `docs/RUNTIME.md`.
   - Keep new preview/experimental runtimes flagged **Experimental** until tested on physical Apple Silicon macOS with clean Turtle WoW 1.18.1.

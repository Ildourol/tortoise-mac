# Testing Strategy & Verification Plan

Offline-first testing strategy, upstream test inventory, Phase 2–5 regression matrix, and Apple Silicon macOS hardware checklist.

---

## 1. Upstream Test Suite Inventory (`upstream/octomac/Tests/OctoCoreTests/`)

**Verified (source)**: 21 files using **Swift Testing** (`@Test`), **221 `@Test` functions total**, zero live network calls by default via in-process `StubServer` / `StubURLProtocol` (`TestSupport.swift`). **Zero UI tests** exist for `OctoMacLauncher`.

- **Generic / directly reusable test patterns**: `TestSupport.swift`, `BencodeTests.swift` (4), `AddonCheckoutTests.swift` (git data-only reader), `ManifestTests.swift` (8), `PieceVerifier`/verification tests, `SelfUpdateTests.swift` (adapt feed/branding), `ParallelSyncTests.swift`, `UpdaterTests.swift`.
- **Heavily Octo-coupled tests (require fixture updates or gating)**:
  - `LauncherTests.swift` (38 tests): `syntheticOctoExe` build 7272 offsets, `WoW_Octo.exe`, Octo mirror URLs.
  - `ExeTweaksTests.swift` (11 tests): `syntheticOctoPE` Octo bytes; env-gated `OCTO_REAL_EXE`.
  - `AnnouncementsTests.swift` (7 tests): Octo forum `octonews.php` JSON & `WKWebView` fixtures.
  - `RealmStatusTests.swift`: Octo front-page DOM fixtures.
  - `PatchesTests.swift`: Octo `patch-O.mpq` / Project Reforged fixtures.
  - `AddonsTests.swift` (15), `AddonInfoTests.swift` (8), `FavoriteAddonsTests.swift` (5): `.octomaclauncher` path, Octo Gitea HTML fixture, `git.octowow.st` URL normalization.
  - `ModReleasesTests.swift` (14): env-gated `OCTO_REAL_CLASSICAPI`, `OCTO_REAL_GITHUB`, `OCTO_REAL_NAMPOWER`.
  - `ModsAndDisplayTests.swift`, `PlayersOwnTests.swift`, `LogBundleTests.swift` (5): Octo branding/paths.

---

## 2. Testing Rules

1. **Default `swift test` must run 100% offline**: no DNS lookups, no external HTTP, no real game files.
2. **Env-gated real/live tests**: any test needing a real `WoW.exe`, real client folder, or live GitHub/API stays disabled unless an explicit env var is set.
3. **Never commit proprietary files, server IPs, or credentials** in test fixtures.
4. **Honest reporting**: on Windows/Linux hosts, record `swift test` and macOS runtime checks as **pending Apple Silicon macOS verification**.

---

## 3. Required New Regression Tests (Phases 2–4)

| Area | Required Test Coverage |
|---|---|
| **`ClientInspector`** | Valid PE32 exe detection, SHA-256 computation, unknown build defaults to patches OFF, unexpected file reported (not deleted), symlink outside root rejected |
| **Local Folder Import** | Read-only source untouched, copy to destination, external-volume free-space failure, cancellation cleanup, SHA-256 `import-manifest.json` created |
| **ZIP Installer** | Valid ZIP + wrapped top-level folder, Zip Slip (`../`, absolute path, backslash), symlink entry rejected, zip-bomb ratio/size cap rejected, insufficient space rejected |
| **`ServerProfile` & `RealmlistManager`** | No hardcoded IP, backup created before first write & never overwritten, LAN/remote `host` & optional `authPort`, CRLF preserved, external `set patchlist` warned/disabled, restore returns exact original bytes, OctoWoW redirect blocked |
| **Zero OctoWoW Game Network** | Mock URLProtocol fails test if any request targets `dl.octowow.st`, `play.octowow.st`, `octowow.st/forum`, `octowow.st/` game endpoints, or `noinstances/octomac` |
| **Binary Patch Gate** | `OctoExe` / `ExeTweaks` refuse any exe whose whole-file SHA-256 is not allowlisted — even if `"1.18.1"` and `"7272"` strings match |
| **Addon Decoupling** | Custom JSON repo load, direct HTTPS git install, multi-interface/comma-separated `.toc`, bounded `.toc` read, embedded credentials rejected, `.git/*` symlink rejected |
| **Custom MPQ `PatchManager`** | Zero default MPQs, local MPQ import + `isMPQ` validation, reject non-MPQ download, mandatory SHA-256 check, base-client archive protected, conflict detection, backup & rollback, partial set install rollback |
| **Security & Diagnostics** | HTTPS-only enforcement (except opt-in LAN status endpoint), `LogBundle` IP/token redaction + `.ips` size cap, staging path collision fix (`a/b` vs `a__b`), `Trash` safe behavior |

---

## 4. Physical Apple Silicon macOS Test Checklist (Phase 3 & Phase 6)

Commands to run on Apple Silicon macOS 15+ (and macOS 26.5+ for FEX):

```bash
swift build
swift test
./scripts/build-app.sh
./scripts/package-release.sh
```

Manual hardware sign-off checklist:
- [ ] Clean Turtle WoW 1.18.1 folder import (source verified unchanged by SHA-256).
- [ ] Clean Turtle WoW 1.18.1 ZIP import.
- [ ] Install onto external SSD (including eject/re-plug recovery check).
- [ ] Local LAN server login & gameplay + realmlist backup/restore.
- [ ] Remote server login & gameplay.
- [ ] Network monitor confirms **zero** connections to OctoWoW game endpoints during install, verify, launch, and play.
- [ ] Rosetta 2 + Wine r17 + `x87sidecar` launch with MTLd3D (and D9VK if configured).
- [ ] Experimental FEX + Wine r18 switch on macOS 26.5+ (separate `Prefix-FEX`, MTLd3D-only).
- [ ] Retina scaling, cursor scaling, fullscreen/windowed/maximized, Metal HUD, FPS limit, battery-only cap.
- [ ] Addon browse, search, install, update, remove, favorites, and custom addon repo.
- [ ] Custom MPQ import, enable/disable, conflict detection, and rollback.
- [ ] Verify external services cannot overwrite `WoW.exe`, `Data/`, `realmlist.wtf`, or custom MPQs.
- [ ] Clean launcher uninstall preserves game client folder.
- [ ] Record exact hardware model (M1/M2/M3/M4+), macOS version, renderer, and observed results here.

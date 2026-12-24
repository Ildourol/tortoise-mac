# Testing Strategy & Verification Plan

Offline-first testing strategy, upstream test inventory, Phase 2–5 regression matrix, and Apple Silicon macOS hardware checklist.

---

## 1. Test Suite Inventory (`TortoiseCoreTests` @ `eff9980` & Upstream Reference)

### 1.1 Tortoise `0.3.0` Baseline (`Tests/TortoiseCoreTests/` @ `eff9980`)
**Verified (source)**: **9 files, 66 `@Test` functions** using Swift Testing and offline `StubServer` / `StubURLProtocol` (`TestSupport.swift`):

| File | `@Test` Count | Focus |
|---|---|---|
| `AddonsAndReposTests.swift` | 13 | Addon catalog, git checkout validation, `StarterAddon`, `CommunityMod`, `ClientTweak`, env-gated `liveCommunity` |
| `ClientInspectorAndGateTests.swift` | 3 | PE32 inspection, SHA-256 build gate, unexpected file reporting |
| `ImportAndZipTests.swift` | 6 | Local folder import, Zip Slip / symlink / zip-bomb preflight, `ZipInstaller` |
| `MPQTests.swift` | 12 | Read-only MPQ v1 header/hash/block parsing and bounds checks |
| `PatchManagerTests.swift` | 6 | Custom MPQ patch install, conflict detection, backup, rollback |
| `RuntimeAndLaunchTests.swift` | 15 | FEX/Rosetta gating, `DisplayOptions.recommended`, `prepareClient(..., dryRun: true)`, env-gated `liveFEXSetup` |
| `SafeFSAndIsolationTests.swift` | 7 | `SafeFS` containment, symlink rejection, `OctoIsolation` host/URL blocking |
| `ServerAndRealmlistTests.swift` | 4 | `ServerProfile`, `RealmlistManager` backups/restore, `RealmSnapshot` |
| `TestSupport.swift` | 0 | Shared offline `StubServer` / `StubURLProtocol` helpers |

*(Additional offline regression tests may be added alongside this doc sync; the baseline above is pinned to `eff9980`.)*

**Env-gated live tests** (disabled by default):
- `TORTOISE_LIVE_COMMUNITY=1 swift test --filter liveCommunity` (`AddonsAndReposTests.swift:418`)
- `TORTOISE_LIVE_FEX=1 swift test --filter liveFEXSetup` (`RuntimeAndLaunchTests.swift:298`)

### 1.2 Upstream Reference (`upstream/octomac/Tests/OctoCoreTests/`, `248bb41`)
21 files, **221 `@Test` functions** (Swift Testing, `StubServer` / `StubURLProtocol`), zero UI tests. Kept as a read-only reference for test patterns.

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
- [ ] **FEX (`0.3.0` default on macOS 26.5+)**: Wine r18 + `Prefix-FEX` (`.tortoise-ready`) launch with Metal (`MTLd3D`) default and opt-in `DXVK 3.1.1 + KosmicKrisp` (`dxvk32.dll`, `fexRendererV2`). *(Note: `v0.1.1` remains the Rosetta 2 + Wine r17 + `x87sidecar` baseline for macOS 15–26.4.)*
- [ ] **0.3.0 UI & Community flows**: `TweaksView` (`Config.wtf` allowlist), `CommunityMod` (`ManagedMods` opt-in install/enable/restore), `StarterAddon` (no-Git `codeload` install), `RealmSnapshot` (opt-in Play status button), and compact `PlayView` action bar.
- [ ] Retina scaling, cursor scaling, fullscreen/windowed/maximized, Metal HUD, FPS limit, battery-only cap.
- [ ] Addon browse, search, install, update, remove, favorites, and custom addon repo.
- [ ] Custom MPQ import, enable/disable, conflict detection, and rollback.
- [ ] Verify external services cannot overwrite `WoW.exe`, `Data/`, `realmlist.wtf`, or custom MPQs.
- [ ] Clean launcher uninstall preserves game client folder.
- [ ] Record exact hardware model (M1/M2/M3/M4+), macOS version, renderer, and observed results here.

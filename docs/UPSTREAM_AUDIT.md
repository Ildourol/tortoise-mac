# Upstream Audit (`upstream/octomac` @ `248bb41`)

Complete line-cited audit of **OctoMacLauncher `0.1.17`** (`https://gitlab.com/noinstances/octomac`, pinned read-only at `upstream/octomac`, commit `248bb41`), consolidated from 5 parallel DeepSeek read-only audit reports and direct source verification.

**Disposition legend**:
- **KEEP** — Generic, clean, reusable as-is (minor hardening or rename only where noted).
- **MODIFY** — Reusable core logic, but contains OctoWoW branding, assumptions, URLs, or security gaps to fix.
- **ISOLATE** — Tightly coupled to OctoWoW / Reforged / Octo runtime mirror; move behind config/protocol or disable for clean Turtle WoW 1.18.1.
- **DISABLE** — Purpose-built for OctoWoW anti-bot/game services; turn off/remove in the standalone launcher.
- **REPLACE** — Replace wholesale if switching hosting/identity/workflow.

---

## 1. Repository Summary (Verified (source))

- **Swift tools version**: `6.0` (`Package.swift:1`)
- **Minimum platform**: `macOS 15` (`Package.swift:5`)
- **Products** (`Package.swift:6-10`): library `OctoCore`, GUI executable `OctoMacLauncher`, CLI executable `octo`
- **External dependencies**: `swift-argument-parser` from `1.5.0` (`Package.swift:12-14`), pinned to **`1.8.2`** (`6a52f3251125d74daf04fcbd5e6f08a75d074382`) in `Package.resolved:1-15`. Linked **only** to CLI target `octo` (`Package.swift:22-28`). Core library `OctoCore` has zero third-party dependencies (`Package.swift:16-18`).
- **Audit gap**: `swift-argument-parser` is omitted from `upstream/octomac/THIRD-PARTY.md` (fixed in our [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)).
- **Version**: `0.1.17` (`VERSION`).
- **License**: MIT, `Copyright (c) 2026 noinstances` (`LICENSE:1-3`).
- **Test suite**: 21 files under `Tests/OctoCoreTests/` (Swift Testing, 221 `@Test` functions across 20 test suites + `TestSupport.swift`), 100% offline by default via `StubServer` / `StubURLProtocol`. No UI tests for `OctoMacLauncher`.

---

## 2. Hardcoded OctoWoW / Upstream Endpoints & Identifiers (Verified (source))

| Endpoint / Identifier | Location | Purpose | Disposition |
|---|---|---|---|
| `https://dl.octowow.st/download/client.torrent` | `Networking.swift:405` | `ManifestFetcher.officialURL` (game client manifest) | **DISABLE / REMOVE** |
| `dl.octowow.st` | `SettingsView.swift:62`, `Octo.swift:10-11`, `README.md` | Hardcoded "Client downloads" label & CLI help | **REMOVE** |
| `play.octowow.st` | `SettingsView.swift:63` | Hardcoded "Login server" label (not even read from `realmlist.wtf`) | **REPLACE** with `ServerProfile` |
| `https://octowow.st/` | `RealmStatus.swift:28` | Front-page realm status scraper (`.realm-status-section .realm-row`) | **ISOLATE / REPLACE** |
| `https://octowow.st/forum/octonews.php?mode=list&forum=2&limit=6` | `Announcements.swift:32` | Announcements board feed (JSON via hidden `WKWebView`) | **DISABLE / REPLACE** |
| `https://octowow.st/forum/viewforum.php?f=2` | `Announcements.swift:34` | Announcements board fallback link | **DISABLE / REPLACE** |
| `forum=4` (Patch Notes feed) | `Announcements.swift` (`PatchNotesFeed`) | Patch notes feed tied to Octo build UTC date | **DISABLE / REPLACE** |
| `https://dl.octowow.st/client/latest/Data/patch-O.mpq` | `Patches.swift:66,77-84` | Octo raid visuals MPQ (+ `.sha256` sidecar `:258-267`) | **ISOLATE / REMOVE** |
| `https://pub-0f05631d243e4046993fc02ca7be9542.r2.dev/patches` | `Patches.swift:62` | Project Reforged R2 HD patch bucket | **ISOLATE** (off by default) |
| `https://projectreforged.github.io/vanilla/downloads/` | `Patches.swift:65`, `PatchesView.swift:89` | Project Reforged downloads page | **ISOLATE** |
| `octowow.st/api/addons.json` | `Addons.swift:38` | Addon catalog JSON endpoint | **ISOLATE** behind `AddonCatalogProvider` |
| `octowow.st/git` / `git.octowow.st/git` | `FavoriteAddons.swift:88-90`, `AddonInfo.swift`, `OctoSite.swift:5-11` | Octo git server READMEs & URL normalization | **ISOLATE** (host-map config) |
| `https://gitlab.com/api/v4/projects/noinstances%2Foctomac/releases/permalink/latest` | `SelfUpdate.swift:80` | Upstream launcher self-update feed | **REPLACE** with own future repo (`TBD`) |
| `https://gitlab.com/api/v4/projects/noinstances%2Foctomac/packages/generic/wowsilicon` | `LauncherHome.swift:88` | Upstream GitLab mirror for `wine-runtime-r17` & `3.2.2` kit files | **ISOLATE** (do not depend on upstream mirror) |
| `https://gitlab.com/noinstances/octomac/-/issues/new?issuable_template=Bug` | `LauncherModel.swift:1254` | Help → Report a Problem URL | **REPLACE** |
| `noinstances/octomac` | `scripts/publish-release.swift:19`, `scripts/publish-mirror.swift:19` | Default `GITLAB_PROJECT` | **REPLACE / DISABLE** |
| `local.octomaclauncher` / `local.octomaclauncher.comeBack` | `scripts/build-app.sh:36`, `OctoMacLauncherApp.swift:55` | Bundle ID & distributed notification name | **MODIFY** (`DEC-01`) |
| `octolauncher-gitlab` | `scripts/publish-release.swift:11,44`, `scripts/publish-mirror.swift:48` | Legacy Keychain token service name | **REPLACE** |
| `OctoMacLauncher Local Signing` | `scripts/make-signing-cert.sh:2,7,10,14,26,40,46` | Local self-signed cert CN | **MODIFY** (`DEC-01`) |
| `~/Library/Application Support/OctoMacLauncher/` | `LauncherHome.swift:12-15` | App Support directory | **MODIFY** (`DEC-01`) |
| `.octomaclauncher` | `ClientFolder.swift`, `ClientManifest.swift`, `Patches.swift:17` | Hidden state dir inside client folder | **MODIFY** (`DEC-01`) |
| `OCTOMACLAUNCHER_*` | `OctoMacLauncherApp.swift:63,83-90`, `ContentView.swift:37-38`, `AddonsView.swift`, `LauncherModel.swift:151-154`, `UpdateMonitor.swift:51-53`, `Theme.swift:150` | Snapshot/debug env vars | **MODIFY** (rename prefix) |
| `WoW_Octo.exe` | `OctoExe.swift:41`, `GameLauncher.swift`, `TweaksView.swift:80`, `LauncherModel.swift:85` | Patched executable copy name | **ISOLATE / GATE** |
| `transmogfix.dll` | `DllMods.swift:217-219`, `GameLauncher.swift:178` | Forced removal from `dlls.txt` (`fixedInExe` for Octo 2026-10-29 build) | **DISABLE / REMOVE** |
| `mods/OctoLogin.dll` | `DllMods.swift:226-232` | Third-party Octo login routing DLL (fixed IPs) | **DISABLE / EXCLUDE** |
| `patch-6.mpq`..`patch-a.mpq` exact sizes | `ClientStatus.swift:86-92` | Old Octo client archive cleanup list | **REMOVE** |
| `C'Thun`, `N'Zoth`, `Y'Shaarj` | `RealmStatus.swift:31-36` | Fallback Octo realm list | **REMOVE** |

> **Important finding**: `realmlist.wtf` is **never written or configured** anywhere in `upstream/octomac`! It is only marked `isLauncherOwned` (`ClientManifest.swift:25-27,43`) so Octo's updater leaves it alone if present, and collected in `LogBundle.swift`.

---

## 3. File-by-File Classification

### 3.1 Package, CLI, Build Scripts & Repo Metadata
| File | Disposition | Key Audit Finding |
|---|---|---|
| `Package.swift` | **MODIFY** | Swift 6.0, macOS 15+, zero external deps in `OctoCore`. Rename package/products/targets after `DEC-01`. |
| `Package.resolved` | **MODIFY** | Pins `swift-argument-parser 1.8.2`; regenerate if `Package.swift` changes. |
| `VERSION` | **MODIFY** | Currently `0.1.17`; drives `CFBundleShortVersionString`, zip name, tag, release links. |
| `LICENSE` | **MODIFY** | MIT; preserve `Copyright (c) 2026 noinstances` and add project contributor copyright. |
| `THIRD-PARTY.md` | **MODIFY** | Rewritten as [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md); adds omitted `swift-argument-parser`. |
| `README.md` | **MODIFY** | Replaced by project [README.md](../README.md). |
| `.gitignore` | **KEEP** | Standard Swift/Xcode/build/dist ignores. |
| `.gitlab/issue_templates/Bug.md` | **MODIFY** | Update menu/app names and issue platform (`DEC-02`). |
| `Sources/octo/Octo.swift` | **MODIFY** | Help text hardcodes `OctoWoW`/`dl.octowow.st` (`:10-11`). Adapt CLI to local client commands. |
| `scripts/build-app.sh` | **MODIFY** | Hardcodes `OctoMacLauncher.app`, `local.octomaclauncher`, ad-hoc/local signing; **no notarization or hardened runtime**. |
| `scripts/make-icon.swift` | **MODIFY / REPLACE** | Bound to `assets/art-source/icon-1024.png` (`:28`). |
| `scripts/make-signing-cert.sh` | **MODIFY** | Hardcodes CN `"OctoMacLauncher Local Signing"`. |
| `scripts/package-release.sh` | **MODIFY** | Reusable `ditto`, UTC zip, leak check, `.sha256`; hardcodes `OctoMacLauncher`; add DMG support. |
| `scripts/publish-mirror.swift` | **DISABLE / MODIFY** | Hardcodes `noinstances/octomac` GitLab generic package mirror. |
| `scripts/publish-release.swift` | **MODIFY / REPLACE** | Hardcodes `noinstances/octomac`, `octomaclauncher` package name, GitLab API v4 release flow. |

### 3.2 `Sources/OctoCore/` (30 files)
| File | Disposition | Key Audit Finding |
|---|---|---|
| `Bencode.swift` | **KEEP** | Generic BEP 3 codec, depth/overflow hardened. |
| `PEVersion.swift` | **KEEP** | Generic PE32 DLL `VS_FIXEDFILEINFO` reader (`:7-12, 21-24, 46-63`); scans first 128 bytes of resource (`:28`). Extend separately for `.exe` inspection. |
| `PieceVerifier.swift` | **KEEP** | Generic cross-file piece verifier; uses SHA-1 (`Insecure.SHA1`, `:56,110`); `FileInfo` follows symlinks. |
| `DllsTxt.swift` | **KEEP** | Generic VanillaFixes `dlls.txt` helper preserving BOM/CRLF/comments. |
| `DisplayMatch.swift` | **KEEP** | Generic `ConfigWtf` editor (`gxResolution`, `gxWindow`, `gxMaximize`) + Wine Mac Driver `RetinaMode` registry helper. |
| `MacCrashReport.swift` | **KEEP** | Generic `.ips` (`bug_type == 309`) parser; broad `.exe` suffix match (`:127-131`). |
| `Trash.swift` | **KEEP** | macOS system Trash wrapper; fix `.folder` mode overwriting target (`:52`) and rename `"OctoMacLauncher's old trash"` (`:38-41`). |
| `MPQ.swift` | **KEEP (harden)** | Read-only MPQ v1 (stored + zlib) reader; harden `sectorShift` & allocation caps, isolate `GameFonts` web-seed download fallback. |
| `AddonCheckout.swift` | **KEEP (harden)** | Safe data-only `.git` reader — never runs `git` in addon folder; harden `.git/*` metadata reads against symlinks (`:96-99,120`). |
| `ModReleases.swift` | **KEEP** | GitHub releases API resolver with size + SHA-256 digest checks. Note: auto-offers latest release with no human review (`DllMods.swift:235`). |
| `ClientFolder.swift` | **MODIFY** | `FileInfo` explicitly follows symlinks (`stat()`, `:44-58`); `replaceItem` uses `rename(2)` and force-unwraps `from!`/`to!` (`:62-71`). Add `lstat`/realpath containment checks. |
| `ClientManifest.swift` | **MODIFY** | Good path component checks (`:115-120,155-159`), but allows plain `http://` web seeds (`:145`), uses SHA-1 `buildID` with no signature, ignores Windows reserved names/Unicode edge cases. |
| `ClientStatus.swift` | **MODIFY** | Hardcodes Octo `oldClientArchives` `patch-6..a` (`:86-92`); ignores all other untracked files instead of reporting them; non-cryptographic stamp trust (`:50-52`). |
| `ClientUpdater.swift` | **MODIFY** | Only uses web seed index 0 (`:372,444`); flattens `/` → `__` in staging (collision risk); permanently deletes `Data/` and empty files (`:465-473`); replace Octo sync with local import/verify/repair. |
| `LauncherHome.swift` | **ISOLATE** | Clean directory layout + SHA-256 pinned WoWSilicon downloads; isolate GitLab `noinstances/octomac` mirror (`:88`) and app-support path (`:12-15`). |
| `RuntimeInstaller.swift` | **KEEP (modify mirror)** | Well-pinned SHA-256 + size installer for Wine r17, WoWSilicon 3.2.2 DMG (read-only mount, never run), FEX r18 (macOS 26.5+ gated). |
| `GameLauncher.swift` | **MODIFY** | Reusable Wine/env/x87/MTLd3D/D9VK/VanillaFixes/WDB/log/crash pipeline; isolate `WoW_Octo.exe`, `fixedInExe = ["transmogfix.dll"]` (`:178`), `winerosetta` auto-copy assumption, Octo locale slot names (`:260-267`). |
| `Networking.swift` | **MODIFY** | Reusable `HTTPDownloader` with Range resume & retry; replace `officialURL` (`:405`), host labels (`:61-73`), User-Agent (`:101`); restrict redirects & enforce HTTPS-only. |
| `Tools.swift` | **KEEP (harden)** | Safe `Process` argument arrays (no shell); timeout kills only direct PID (not process group, `:44-49`). |
| `LogBundle.swift` | **MODIFY** | Good local-only zip diagnostics; does **not** redact IPs/tokens (`:17-47`); reads up to 200 `.ips` files with no per-file size cap (`:187-190`); rename Octo branding. |
| `DllMods.swift` | **MODIFY / ISOLATE** | Reusable release/backup engine; strip/disable Octo entries (`transmogfix.dll`, `OctoLogin.dll`), unverified `wow_turbo`, shipped Octo SHA-256 pins, Lexara 1.1.0 byte patch until verified on Turtle 1.18.1. |
| `OctoExe.swift` | **ISOLATE / DISABLE** | Hardcodes Octo 1.18.1 build `7272` offsets (`0x437C04`, `0x437BFC`, `0x1B2115`, `0x253C`, `0x45591C-slot*8`) with **no whole-file SHA-256 check**. |
| `ExeTweaks.swift` | **ISOLATE / DISABLE** | Hardcodes 12 Tentacle patch sites for Octo 1.18.1 build `7272` with **no whole-file SHA-256 check**. |
| `Addons.swift` | **MODIFY** | Strong git injection defenses (`--`, stripped `GIT_*`, cwd `/`, UUID staging); decouple `octowow.st/api/addons.json` (`:38`); upgrade `.toc` `Interface` check; add custom repo support. |
| `AddonInfo.swift` | **MODIFY** | Isolate Octo git-server Gitea DOM script; restrict README image URLs to HTTPS. |
| `FavoriteAddons.swift` | **KEEP (modify)** | Generic favorites; validate branch & reject credentials; make `octowow.st/git` → `git.octowow.st/git` normalization (`:88-90`) configurable. |
| `Patches.swift` | **MODIFY / ISOLATE** | Generic `DataPatch` manager; **remove/isolate** `HDModule` catalog (`reforgedHost`, `raidVisualsURL`); require SHA-256 & `isMPQ` on all installs (currently only `O`, `:277`); validate `letter`; add backups/conflict checks. |
| `RealmStatus.swift` | **ISOLATE / REPLACE** | Hardcoded `octowow.st` DOM scraper & Octo realm names. |
| `Announcements.swift` | **DISABLE / REPLACE** | Hardcoded `octowow.st/forum/octonews.php` board 2/4 feeds; `webURL` allows arbitrary `http://` hosts (`:72-78`). |
| `SelfUpdate.swift` | **ISOLATE / MODIFY** | Good `AppVersion` + SHA-256 + code-signature verification; repoint GitLab feed (`:80`), enforce HTTPS-only (`:130-132`), fix permanent backup deletion fallback (`:242-244`). |

### 3.3 `Sources/OctoMacLauncher/` (15 files)
| File | Disposition | Key Audit Finding |
|---|---|---|
| `Theme.swift` | **KEEP** | Generic design system; rename `OCTOMACLAUNCHER_ART` env var (`:150`). |
| `DisplayView.swift` | **KEEP** | Generic display/Retina/HUD/FPS/battery UI. |
| `OctoMacLauncherApp.swift` | **MODIFY** | Window title, `local.octomaclauncher.comeBack` (`:55`), `OCTOMACLAUNCHER_SNAPSHOT*` (`:63,83-90`), quit prompt (`:135`). |
| `ContentView.swift` | **MODIFY** | Rebrand sidebar; expand to 11 target screens; remove `OctoSiteHost` (`:65`). |
| `PlayView.swift` | **MODIFY** | Replace OctoWoW copy, `RealmStatusCard`, announcements carousel, Octo patch-notes link; show selected server, client status, and runtime. |
| `SettingsView.swift` | **MODIFY** | Replace static `"Octo's servers"` (`dl.octowow.st` / `play.octowow.st`, `:62-65`); decouple self-update section (`:80-116`). |
| `AddonsView.swift` | **MODIFY** | Reuse tabs/search/git sheet/README sheet; rebrand `"Octo's list/catalog"` and add custom repo UI. |
| `ModsView.swift` | **MODIFY** | Reuse row/toggle/rollback UI; remove `"Use Octo's Copy"` / `"Shipped with OctoWoW"` semantics. |
| `PatchesView.swift` | **MODIFY** | Keep generic "In the Data folder" section + `LetterSheet`; remove/isolate `"From Octo"` and Project Reforged sections (`:65-90`). |
| `TweaksView.swift` | **MODIFY / DISABLE** | All options/defaults reference `WoW_Octo.exe` and `info.octo`; disable until Turtle 1.18.1 build verified. |
| `LauncherModel.swift` | **MODIFY (split)** | ~1,422-line monolith mixing all domains; split into focused observable models; update `reportProblemURL` (`:1254`). |
| `OctoSite.swift` | **DISABLE** | Hidden `WKWebView` anti-bot JS proxy reader (`octomaclauncher-octo-site`); remove from core flows. |
| `AnnouncementsMonitor.swift` | **DISABLE** | 30-min Octo forum poller via `OctoSite`. |
| `RealmStatusMonitor.swift` | **REPLACE** | 5-min Octo front-page scraper; replace with optional user server status poller. |
| `UpdateMonitor.swift` | **MODIFY / DISABLE** | Repoint `SelfUpdate.feed` to own repo (`TBD`) or disable; decouple from addon/mod checks. |

---

## 4. Notable Upstream Audit Corrections & Gaps

1. **No `realmlist.wtf` editor existed upstream** — must be built fresh (`RealmlistManager`) in Phase 2.
2. **No local folder/ZIP client import existed upstream** — upstream only downloaded Octo's `client.torrent` via HTTP web seed 0.
3. **No whole-exe SHA-256 verification** in `OctoExe.swift` or `ExeTweaks.swift`.
4. **D9VK `d3d9.dll` is checked by hash (`GameLauncher.swift:245`), not copied from `kit/`** — upstream assumed Octo's client already ships exact D9VK `033cef...`.
5. **No notarization or hardened runtime** in `scripts/build-app.sh` / `package-release.sh`.
6. **Zero UI tests** for `OctoMacLauncher`; all 221 `@Test` functions test `OctoCore`.
7. **Symlink following** in `FileInfo` (`stat()`), `AddonCheckout` `.git/*` metadata reads, and `Patches` listing.
8. **Missing `isMPQ` and optional SHA-256** in `Patches.install` (only raid visuals `O` passes a SHA-256).
9. **`LogBundle` redaction gaps** — does not redact IPs/tokens; no per-file size cap when reading up to 200 `.ips` crash reports.
10. **Missing attribution** — `swift-argument-parser 1.8.2` omitted from upstream `THIRD-PARTY.md`.

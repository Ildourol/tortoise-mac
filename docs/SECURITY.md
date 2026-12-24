# Security Model & Hardening Plan

Threat model, upstream `octomac` (`248bb41`) security findings, and required mitigations.

---

## 1. Threat Model & Protected Assets

Protected assets:
1. User's original clean Turtle WoW 1.18.1 client (`WoW.exe`, `Data/*.mpq`, `realmlist.wtf`, `WTF/`).
2. User's Mac filesystem outside the managed client directory (defense against Zip Slip, symlink escape, `.git` hooks).
3. Server connection integrity (preventing silent redirection to OctoWoW or untrusted hosts).
4. Launcher binary & downloaded runtimes/mods (preventing supply-chain tampering or unreviewed patches).
5. User privacy (credentials, account/character names, server IPs, tokens, local paths).

---

## 2. Upstream Security Findings & Remediation Status

| ID | Severity | Finding (Verified (source)) | Location | Mitigation (Target Phase) |
|---|---|---|---|---|
| **SEC-01** | **High** | No whole-file SHA-256 check before applying `OctoExe` / `ExeTweaks` binary patches | `OctoExe.swift:98-103`, `ExeTweaks.swift` | Mandatory allowlisted whole-file SHA-256 gate; all patches OFF by default (`ADR-004`, Phase 2) |
| **SEC-02** | **High** | `Patches.install()` skips `isMPQ` check and makes SHA-256 optional (Reforged passed `nil`) | `Patches.swift:272-289`, `LauncherModel.swift:574-578` | Require `isMPQ` + SHA-256 + `letter`/filename validation on all managed installs (Phase 4) |
| **SEC-03** | **High** | `FileInfo` uses `stat()` (follows symlinks); writes/replacements can escape client root through directory symlinks | `ClientFolder.swift:44-58` | Add `lstat`/realpath containment checks before read, write, replace, and Trash (Phase 2) |
| **SEC-04** | **High** | `.git/*` metadata files (`config`, `HEAD`, `refs`, `packed-refs`, `shallow`, `index`) followed if symlinked | `AddonCheckout.swift:96-99,120` | Reject symlinks on all `.git` metadata reads while keeping data-only rule (Phase 4) |
| **SEC-05** | **Medium** | Plain `http://` allowed for web seeds, self-update release/checksum URLs, and announcement links | `ClientManifest.swift:145`, `SelfUpdate.swift:130-132`, `Announcements.swift:72-78` | Enforce HTTPS-only (explicit per-profile opt-in only for local-LAN server status) (Phase 2) |
| **SEC-06** | **Medium** | `URLSession` follows redirects without scheme/host allowlist; no HTTPS downgrade guard | `Networking.swift` | Add redirect delegate rejecting HTTPS→HTTP downgrades and unexpected schemes (Phase 2) |
| **SEC-07** | **Medium** | `LogBundle` does not redact IPs, tokens, or secrets; reads up to 200 `.ips` files with no per-file size cap | `LogBundle.swift:17-47,187-190` | Add IP/token/credential regex redaction + 8 MiB per-`.ips` cap (matching `MacCrashReport`) (Phase 2/5) |
| **SEC-08** | **Medium** | Staging filename flattens `/` → `__`, causing theoretical collision (`a/b` vs `a__b`) | `ClientUpdater.swift` | Use structured relative path or SHA-256 keyed staging filename (Phase 2) |
| **SEC-09** | **Medium** | `SelfUpdate.install` permanently deletes previous app backup if Trash fails; `Trash.folder` overwrites target before move | `SelfUpdate.swift:242-244`, `Trash.swift:52` | Never silently permanently delete backups; fail safely or use unique non-colliding folder name (Phase 2) |
| **SEC-10** | **Medium** | Optional DLL mods auto-offer authors' newest GitHub release with no human review (`"No one checks a new release before it's offered."`) | `DllMods.swift:235` | Keep mods disabled/opt-in by default, display clear warning, preserve backups & rollback (Phase 3) |
| **SEC-11** | **Medium** | `OctoSite.swift` hidden `WKWebView` loads proxy-gated external site; anti-bot boundary risk | `OctoSite.swift` | Disable from core flows; never solve/bypass CAPTCHAs or anti-bot challenges (Phase 4) |
| **SEC-12** | **Low** | `ClientUpdater` permanently deletes `Data/` and empty files; `ClientStatus` auto-trashes hardcoded `patch-6..a` | `ClientUpdater.swift:465-473`, `ClientStatus.swift:86-92` | Remove legacy Octo archive deletion; never auto-delete unexpected client files (Phase 2) |
| **SEC-13** | **Low** | `ClientFolder.replaceItem` force-unwraps `from!`/`to!`; `Tools.run` timeout kills only direct PID (not process group) | `ClientFolder.swift:62-71`, `Tools.swift:44-49` | Guard optional pointers cleanly; consider process-group kill on timeout (Phase 2) |
| **SEC-14** | **Low** | `MPQ.swift` lacks `sectorShift` bounds & allocation caps | `MPQ.swift` | Validate header/table sizes against archive size before allocating buffers (Phase 4) |
| **SEC-15** | **Low** | `FavoriteAddons` does not validate branch at creation or reject embedded URL credentials | `FavoriteAddons.swift:32-39` | Validate branch with `AddonCheckout.isUsableBranch` and strip/reject `user:pass@` URLs (Phase 4) |

---

## 3. Strengths Inherited from Upstream (Keep!)

- **Data-only `.git` reader** (`AddonCheckout.swift`): never runs `git` inside untrusted addon folders.
- **Hardened `git` CLI invocation** (`Addons.swift:215-226,279,419,431-437`): no shell, `--` separator, HTTPS-only, strips `GIT_*`, `cwd = /`, UUID staging.
- **Depth/overflow hardened BEP 3 parser** (`Bencode.swift`).
- **SHA-256 + exact byte-size pinning** for all runtime downloads (`LauncherHome.swift:92-162`).
- **Read-only DMG mount** — never executes `WoWSilicon.app` (`RuntimeInstaller.swift`).
- **Code signature + SHA-256 checks** in `SelfUpdate.swift:174-186`.
- **LGPL compliance** — refuses to mirror `Preview3.3.0` without unpublished arm64 Wine patches.

---

## 4. ZIP Installer Security Checklist (Phase 2)

- [ ] Reject absolute paths, `..` traversal, `\`, `:`, NUL, control chars, Windows reserved device names.
- [ ] Reject symlink entries and non-regular special files (FIFOs, devices).
- [ ] Enforce max entry count, max uncompressed total size, and max single-file compression ratio warning/cap (zip-bomb defense).
- [ ] Check free disk space against extracted size + staging headroom before extraction.
- [ ] Never write outside the staging directory.

---

## 5. Additional Guardrails From `upstream/wowsilicon` (`2d383ff`)

- **Zero telemetry (strict ban):** Never adopt WoWSilicon's `TelemetryService` (transmits `install_id` and user `realmlist` to `telemetry.wowsilicon.workers.dev`).
- **License isolation:** Never copy GPL-3.0-or-later Swift source from `upstream/wowsilicon/` into MIT-licensed Tortoise. Never bundle `rosettax87` (no license file present in upstream repo).
- **Wine bottle path guard:** Reject `/`, `~`, and macOS system directories whenever custom Wine prefix/bottle paths are supported.

---

## 6. `0.2.0`–`0.3.0` Hardening Implemented (`eff9980`)

- **`NetworkDownloader.swift`**: Opens download targets with `O_WRONLY | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC` and verifies `fstat` (`S_IFREG`, `st_nlink == 1`) to block symlink/hardlink races.
- **`Addons.validateCheckout(at:)`**: Synchronously rejects symlinked addon checkout folders and `.git` metadata before reading.
- **`ZipInstaller.swift`**: Enforces Zip64 underflow/overflow bounds and drains `stderrPipe` safely during `ditto` extraction.
- **`RealmSnapshot.fetch(_:)` (`ServerProfile.swift`)**: Enforces `NoStatusRedirects`, rejects URLs with `user`/`password`, requires HTTP `200`, and caps response bodies at **64 KiB**.
- **`RuntimeInstaller.swift`**: `verifiedFEX()` verifies SHA-256 of all 11 critical FEX + `dxvk32.dll` files before activation, and `replaceDirectoryAtomically` uses `renamex_np(..., RENAME_SWAP)` on macOS.
- **`CommunityMod` & `StarterAddon` (`Community.swift`)**: `CommunityMod` verifies exact size, x86 PE32 DLL (`!isPE32Plus`), and SHA-256, preserves unknown DLLs as `.protected`, and backs up `dlls.txt` and `.previous` binaries; `StarterAddon` verifies pinned `codeload` sizes, SHA-256 digests, and `ZipInstaller.preflight` wrapper folders.

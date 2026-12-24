# Build & Release

Packaging, signing, notarization, checksum, and optional launcher self-update workflow based on upstream `octomac` (`https://gitlab.com/noinstances/octomac/-/releases`, `248bb41`) and adapted for standalone distribution.

---

## 1. Upstream Build Pipeline Audit (Verified (source))

| Script in `upstream/octomac/scripts/` | Role | Key Findings / Hardcoded Values |
|---|---|---|
| `build-app.sh` | Builds release binary + `.app` bundle + `Info.plist` + signing | Reads `VERSION`; hardcodes `OctoMacLauncher.app`, bundle ID `local.octomaclauncher` (`:36`), default signing identity/env var (`:59`). **No hardened runtime, no entitlements, no notarization.** |
| `make-icon.swift` | Generates `AppIcon.*` and `emblem.png` | Reads `assets/art-source/icon-1024.png` (`:28`). Replace art in Phase 5 for distinct branding. |
| `make-signing-cert.sh` | Creates local self-signed dev cert | Hardcodes CN `"OctoMacLauncher Local Signing"` (`:2,7,10,14,26,40,46`). |
| `package-release.sh` | Packages app with `ditto`, UTC zip, leak check, `.sha256` | Hardcodes `OctoMacLauncher` (`:8,10,11,17,27`). Good reusable pattern (leak check + `.sha256`). |
| `publish-mirror.swift` | Uploads runtime mirror files to GitLab generic packages | Hardcodes `noinstances/octomac` (`:19`), keychain service `octolauncher-gitlab` (`:48`). **Disable** unless own LGPL-compliant mirror is created. |
| `publish-release.swift` | Uploads release zip + checksum + creates GitLab Release + verifies anonymous download | Hardcodes `noinstances/octomac` (`:19`), package name `octomaclauncher` (`:85`), GitLab API v4 flow. Replace/adapt for chosen host (`DEC-02`). |

---

## 2. Target Standalone Packaging (Phase 5)

1. **Single source of version**: `VERSION` drives `CFBundleShortVersionString`, artifact filenames, git tag (`v<version>`), release links, and self-update comparisons.
2. **Native Apple Silicon build**: `arm64` release build targeting macOS 15.0+ (Swift 6.0).
3. **Output artifacts**:
   - `<AppName>.app` bundle
   - `<AppName>-<version>-macOS-arm64.zip` (via `ditto -c -k --sequesterRsrc --keepParent`)
   - Optional `<AppName>-<version>-macOS-arm64.dmg` (drag-to-Applications layout)
   - `<artifact>.sha256` (standard `<hex>  <filename>` format)
   - `RELEASE-NOTES-<version>.md`
4. **Automated release safety checks**:
   - Path-leak check (ensure no developer home paths in binary/bundle).
   - Verify **zero** proprietary game files (`WoW.exe`, `*.mpq`, `Data/`), server IPs, or credentials are bundled.
   - Verify `LICENSE` and `THIRD_PARTY_NOTICES.md` (including `swift-argument-parser` Apache-2.0 text if shipping CLI) are included.
   - Verify SHA-256 of packaged archives matches `.sha256` sidecars.

---

## 3. Code Signing & Notarization Requirements

Upstream ships **ad-hoc or local self-signed** builds only (requiring Gatekeeper bypass on other Macs). For public end-user distribution:

1. **Apple Developer ID Application certificate** (stored in CI secrets or local Keychain; never committed).
2. **Hardened runtime** (`codesign --options runtime --timestamp`).
3. **Minimal entitlements plist** (only what SwiftUI launcher + spawning Wine subprocesses require — verify empirically on macOS during Phase 5).
4. **Notarization & stapling**:
   - Submit zip/dmg with `xcrun notarytool submit --wait`.
   - Staple ticket with `xcrun stapler staple`.
   - Verify with `spctl --assess --type execute --verbose <AppName>.app` and `codesign --verify --deep --strict`.
5. **Local personal builds**: Keep ad-hoc / local self-signed option documented for contributors without an Apple Developer account.

---

## 4. Optional Launcher Self-Updates (Decoupled from Game Client)

- **Strictly independent** of game client updates, addons, mods, and custom MPQs.
- Disabled safely when no release repository URL is configured (`DEC-02`).
- When configured:
  - **HTTPS-only** feed URL (fix upstream `SelfUpdate.swift:130-132` accepting `http://`).
  - Verify **SHA-256** of downloaded archive against sidecar checksum.
  - Verify **code signature** matches the currently running app before replacing (`SelfUpdate.swift:174-186`).
  - Verify bundle ID and version match the release metadata.
  - Move previous app to system Trash safely (fix silent permanent delete fallback at `SelfUpdate.swift:242-244`).
  - Never touch the user's game client, `realmlist.wtf`, or `Data/`.

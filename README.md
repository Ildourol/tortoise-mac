# Tortoise

Standalone, open-source Apple Silicon macOS launcher for running your own clean **Turtle WoW 1.18.1** client against your own server — derived from [OctoMac](https://gitlab.com/noinstances/octomac) (`v0.1.17`, commit `248bb41`) and referencing [WoWSilicon](https://github.com/WoWSilicon/WoWSilicon), with OctoWoW game-service dependencies removed.


## Community features in 0.3.0

- **Addons** includes pfUI, pfQuest, ShaguTweaks, ShaguPlates and ShaguDPS. With Git installed, the launcher uses shallow checkouts and can check for updates. Without Git, Browse can install these five pinned snapshots. Snapshots do not receive Git updates. Use Repositories for additional catalogs.
- **Mods** offers optional ClassicAPI, nampower and Lexara. Install downloads the specified publisher release. Enable edits dlls.txt, with backups in .tortoise/backups/mods. A compatible user-supplied VanillaFixes installation is required to load them. Disable before updating or removing. Go back is available for a previously backed-up recognized release. A verified hash does not establish safety, server approval or compatibility.
- **Tweaks** edits selected Config.wtf values after backup. It does not patch WoW.exe.
- **Play** includes shortcuts, Git update checks and optional [server status and news](docs/SERVER_CONFIGURATION.md#optional-play-dashboard). The default server comes from your client or selected profile.

Test with a copy of your game folder. Third-party mods and addons can execute code. Review publisher information and your server rules first.
---

## Features

**Client safety in 0.4.1** — Choose an empty folder outside the game for Copy Client. Register in Place records a local baseline, not publisher verification. Mods distinguishes files from dlls.txt entries. VanillaFixes conflicts must be resolved before launching with that loader. Settings offers optional automatic GitHub checks and a DMG download link. Installation still requires replacing the app.

Click the warning on Play for inspection details. Display offers Battery, Balanced, Performance and Ultra presets. Presets match the display, reset the battery-only cap and change Retina, pacing and FPS settings. Diagnostics shows the target frame budget. Enable the Metal HUD before launch to compare actual performance.

In Display, new installations choose Retina and an FPS cap from the Metal device name, memory budget and screen refresh rate. Existing users can apply recommendations manually. Raw mouse input defaults on for compatible clients. Select DXVK for shader and pipeline caching, frame pacing and 1×–3× hardware cursor scaling. Enable Hardware cursor in Tweaks. Metal manages its own caches. Relaunch the game after changing settings.


- **Same clean dark-glass layout as OctoMac:** 214 pt left sidebar (`Play`, `Addons`, `Mods`, `Patches`, `Tweaks`, `Display`, `Settings`, `Server`, `Diagnostics`, `About`) with `Friz Quadrata` / `Cinzel` typography, `⌘1`–`⌘0` shortcuts, `Addons (N)` update badge, and compact mode below 705 pt.
- **Your client, your server:** Import an existing local client folder (read-only registration or verified copy, external SSD supported) or install from a user-supplied ZIP archive with Zip Slip, symlink, and zip-bomb pre-flight checks.
- **Zero OctoWoW game coupling:** No OctoWoW client downloads, manifests, automatic game updates, executable replacements, `oldClientArchives` deletions (`patch-6.mpq` / `patch-7.mpq` collision eliminated), `OctoSite` hidden WebKit scraping, or Project Reforged default packs.
- **Protected realmlist & server profiles:** Store local/LAN or remote server profiles (`servers.json`). Tortoise backs up original `realmlist.wtf` and `WTF/Config.wtf` before applying changes, updates both realm keys, preserves patchlists unless explicitly cleared, and blocks `octowow.st` redirects.
- Apple Silicon FEX with Metal by default and optional DXVK 3.1.1 over KosmicKrisp.
- **Decoupled addon management:** Browse/search custom JSON catalogs (`addon-repos.json`, HTTPS or local `file://`), install/update/remove addons via shallow HTTPS git clones without ever running `git` inside addon folders, manage favorites, and parse multi-interface `.toc` headers with bounded reads.
- **Optional custom MPQ `PatchManager`:** Starts empty (zero optional MPQs installed by default). Protects base client archives, validates MPQ headers + SHA-256 checksums, detects conflicts, supports enable/disable, Trash removal with backups, rollback, and opt-in HTTPS-only custom patch repositories.
- **Diagnostics & safety:** Zero-network redacted diagnostics export (usernames, emails, IPv4 addresses, tokens, and account/password entries stripped), strict `lstat` symlink containment, SHA-256-keyed staging, and clean launcher uninstall that always preserves your game client.

---

## Download (DMG / ZIP)

GitHub Actions cross-compiles the Apple Silicon app on `macos-15-intel` and verifies both archives before publishing a version tag. Manual runs also support native `macos-15` and `macos-26` runners.

1. Download **`Tortoise-<version>-macOS-arm64.dmg`** (and optionally `.sha256`) from **[Releases](https://github.com/Ildourol/tortoise-mac/releases)**.
2. Open the DMG and drag **Tortoise.app** to **Applications**.
3. Open Tortoise. This build is ad hoc signed and unnotarized. If Gatekeeper blocks it, verify the download and use **System Settings → Privacy & Security → Open Anyway** only if you trust the source.
4. Choose your game folder and press **Play**. Leave your Mac online for the first runtime download.

> **Note:** No World of Warcraft or Turtle WoW game client files are included or distributed. Always supply your own legally acquired client.

---

## Requirements

Settings offers Repair Runtime, Reset Wine Environment and Remove FEX Runtime. Reset and removal move separate directories to Trash. Play downloads missing runtime files automatically. Switching from an earlier version starts on Automatic (Metal). Re-select DXVK explicitly if desired. WDB stays intact unless clearing is enabled.


- Apple Silicon, macOS 26.5 or later. Select a clean game folder with a configured realmlist and press Play. First play automatically downloads the pinned WoWSilicon preview (199 MB). No Rosetta required. Older systems should use v0.1.1.
- Display → DXVK adds a verified d3d9.dll to the selected folder. Use a copy. Existing DLLs are never replaced. Metal bypasses the file. Enable the Metal HUD for frame statistics.
- **Optional (for git-based addons):** Xcode Command Line Tools (`xcode-select --install`).
- **Build from source:** Xcode 16+ / Swift 6.0.

---

## Build From Source & Create DMG

```bash
git clone https://github.com/Ildourol/tortoise-mac.git
cd tortoise-mac

swift test                      # Run offline test suite
scripts/make-signing-cert.sh    # Optional: keep macOS folder permissions across rebuilds
scripts/build-app.sh            # Builds build/Tortoise.app
open build/Tortoise.app

# Package release DMG + ZIP + SHA-256 checksums:
scripts/package-release.sh --dmg
```

The SwiftPM GUI product is `TortoiseApp` so its build output stays distinct from `tortoise` on case-insensitive volumes. Packaging installs it as `Tortoise.app/Contents/MacOS/Tortoise`.

If GitHub reports that no runner acquired a job, use **Actions → Build & Release → Run workflow** on a branch. Choose `macos-15-intel` to run tests on Intel and cross-compile the app for arm64, or select `macos-26` for native Apple Silicon. Download the workflow artifact after the checks pass. Branch runs do not publish releases.

A headless CLI (`tortoise`) is also included:

```bash
swift run tortoise inspect "/path/to/1.18.1-7272"
swift run tortoise runtime status
swift run tortoise runtime plan "/path/to/1.18.1-7272"
swift run tortoise launch "/path/to/copy-of-1.18.1-7272" --host <server-ip>
```

---

## Project Structure

```text
├── Package.swift                 # Swift 6.0 package (TortoiseCore, TortoiseApp, tortoise CLI, TortoiseCoreTests)
├── Sources/
│   ├── TortoiseCore/             # Zero-dependency core library (30 files incl. Community.swift)
│   ├── Tortoise/                 # SwiftUI macOS app (TortoiseApp, 14 files incl. TweaksView.swift)
│   └── TortoiseCLI/              # Power-user CLI (tortoise, swift-argument-parser)
├── Tests/TortoiseCoreTests/      # Offline Swift Testing suites
├── assets/                       # MIT-licensed icons, emblem, vista art, and Cinzel font (OFL 1.1)
├── scripts/                      # build-app.sh, make-signing-cert.sh, package-release.sh
├── .github/workflows/release.yml # Automatic macOS test, DMG/ZIP build, and tag release workflow
├── docs/                         # Architecture, compatibility matrix, security, runtime, roadmap docs
└── agents/                       # Agent operating guides
```

---

## Status

- **Phases 1–5 (`0.4.1` on `main`):** Source complete (`TortoiseCore`, `tortoise` CLI, `TortoiseApp` SwiftUI app, packaging scripts, and GitHub Actions macOS DMG release workflow). Releases: `v0.4.1` (stable, FEX), `v0.1.1` (Rosetta 2 baseline), `v0.2.0` (Pre-release, FEX preview), `v0.2.1` (Pre-release, FEX recovery preview).
- **Phase 6 (Pending):** First `swift test`, UI verification, and clean Turtle WoW `1.18.1-7272` launch testing on Apple Silicon (MacBook Air M4).

See [ROADMAP.md](ROADMAP.md), [TASKS.md](TASKS.md), [CHANGELOG.md](CHANGELOG.md), and [docs/CLIENT_COMPATIBILITY.md](docs/CLIENT_COMPATIBILITY.md) for details.

---

## License & Credits

MIT License — see [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
Preserves upstream attribution: `Copyright (c) 2026 noinstances` (OctoMac) and `Copyright (c) 2026 Project Contributors`.

- **OctoMac:** `https://gitlab.com/noinstances/octomac` (MIT)
- **WoWSilicon:** `https://github.com/WoWSilicon/WoWSilicon` (GPL-3.0)

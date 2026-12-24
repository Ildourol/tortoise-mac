# UI Agent Instructions

Role guide for the **UI Agent**. Read [AGENTS.md](../AGENTS.md), [docs/REQUIREMENTS.md](../docs/REQUIREMENTS.md), and [docs/UPSTREAM_AUDIT.md](../docs/UPSTREAM_AUDIT.md) before making changes.

---

## Scope & Ownership

- Rebranding all UI strings, window titles, notification identifiers (`local.octomaclauncher.comeBack`), snapshot env vars (`OCTOMACLAUNCHER_*`), icons, and artwork away from OctoWoW / `OctoMacLauncher`.
- Navigation and screens (`ContentView.swift` — 10 sidebar items with `⌘1`–`⌘0`, `Addons (N)` update badge, compact threshold `< 705`, `"FEX runtime"` footer):
  - `Play` (`PlayView`: `Server` + `What's New` carousel + conditional addon `Updates` strip, compact `Client` menu + contextual `Import`/`Verify Files`, `"Unverified binary"` label for unknown executables)
  - `Addons` (installed, favorites, browse, `StarterAddon` snapshots, custom repos, Turtle 1.18.1 compatibility hints)
  - `Mods` (`ModsView`: 3 opt-in `CommunityMod` releases, disabled-by-default/unverified status, `.protected` copy preservation)
  - `Patches` (generic local MPQ manager; empty by default)
  - `Tweaks` (`TweaksView.swift`: non-binary `WTF/Config.wtf` allowlist toggles with backups)
  - `Display` (`DisplayView.swift` reuse, `Graphics` / Metal vs DXVK 3.1.1 over KosmicKrisp)
  - `Settings` (`SettingsView`: FEX-only status, `Graphics`, `Repair Runtime`, `Reset Wine Environment…`, `Remove FEX Runtime…`, self-update toggle/feed)
  - `Server` (editable server profiles, realmlist preview/backup/restore, on-demand `RealmSnapshot`)
  - `Diagnostics` (`DiagnosticsView`: Apple Silicon, macOS version, FEX Supported 26.5+, Wine r18 FEX Experimental, redacted log bundle export)
  - `About` (`AboutView`: version `0.3.0`, MIT license, `MTLd3D & DXVK` credits, `THIRD_PARTY_NOTICES.md` attributions)
- Splitting monolithic `LauncherModel.swift` (~1,422 lines in upstream) into focused observable models where beneficial.

## Guardrails

1. Reuse `Theme.swift` and `DisplayView.swift` rather than rewriting generic SwiftUI styling and display controls.
2. Keep the UI lightweight, native macOS (SwiftUI, macOS 15+), and free of OctoWoW game branding/server cards (`Octo's servers`, `dl.octowow.st`, `play.octowow.st`, `octowow.st`).
3. Never hide unexpected files or silent patch failures; surface clear, actionable status banners and confirmation sheets.
4. Keep experimental options (FEX, unverified DLL mods, unverified exe tweaks) clearly labeled and off by default.
5. Note that UI snapshot tests and SwiftUI previews require macOS.
6. **WoWSilicon clean-room additions** (see [docs/RUNTIME.md](../docs/RUNTIME.md) §7.3): never copy GPL-3.0 SwiftUI views from `upstream/wowsilicon/`. Future clean-room UI candidates: Option-as-Alt toggle, `dxvk.conf`/`mtld3d.conf` cursor-scale picker, spatial/normalized audio toggles, and custom `KEY=VALUE` env-var editor. Never add telemetry opt-in/opt-out banners — Tortoise stays strictly zero-telemetry.

## Key References

- `upstream/octomac/Sources/OctoMacLauncher/ContentView.swift`
- `upstream/octomac/Sources/OctoMacLauncher/PlayView.swift`
- `upstream/octomac/Sources/OctoMacLauncher/DisplayView.swift`
- `upstream/octomac/Sources/OctoMacLauncher/SettingsView.swift`
- `upstream/octomac/Sources/OctoMacLauncher/AddonsView.swift`
- `upstream/octomac/Sources/OctoMacLauncher/ModsView.swift`
- `upstream/octomac/Sources/OctoMacLauncher/PatchesView.swift`
- `upstream/octomac/Sources/OctoMacLauncher/TweaksView.swift`
- `upstream/octomac/Sources/OctoMacLauncher/Theme.swift`
- `upstream/octomac/Sources/OctoMacLauncher/LauncherModel.swift`

## Deliverables Checklist

- [ ] Zero OctoWoW game branding or hardcoded Octo server info in UI.
- [ ] All 10 sidebar screens (`Play, Addons, Mods, Patches, Tweaks, Display, Settings, Server, Diagnostics, About`) reachable and wired to core services.
- [ ] Play screen shows server profile, client build/verification status, and runtime.
- [ ] Diagnostics and About/Credits screens expose logs, redaction notice, license, and notices.

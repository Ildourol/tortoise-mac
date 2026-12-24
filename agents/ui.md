# UI Agent Instructions

Role guide for the **UI Agent**. Read [AGENTS.md](../AGENTS.md), [docs/REQUIREMENTS.md](../docs/REQUIREMENTS.md), and [docs/UPSTREAM_AUDIT.md](../docs/UPSTREAM_AUDIT.md) before making changes.

---

## Scope & Ownership

- Rebranding all UI strings, window titles, notification identifiers (`local.octomaclauncher.comeBack`), snapshot env vars (`OCTOMACLAUNCHER_*`), icons, and artwork away from OctoWoW / `OctoMacLauncher`.
- Navigation and screens:
  - Play (selected server, client verification status, active runtime)
  - Client Installation (folder/ZIP import, external SSD, verify/repair, unexpected files report, uninstall)
  - Server Configuration (editable server profiles, realmlist preview/backup/restore, optional status endpoint)
  - Addons (installed, favorites, browse, custom repos, Turtle 1.18.1 compatibility hints)
  - Mods (clearly showing disabled-by-default/unverified status, player-owned copy preservation)
  - Custom Patches (generic local MPQ manager; empty by default)
  - Graphics & Performance (`DisplayView.swift` reuse)
  - Runtime Selection (Rosetta 2 vs experimental FEX, renderer, hardware/macOS capability gating)
  - Settings (launcher prefs, self-update toggle/feed, data cleanup)
  - Diagnostics (log viewer, redacted log bundle export, crash report summary, environment readout)
  - About & Credits (version, MIT license, `THIRD_PARTY_NOTICES.md` attributions)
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
- [ ] All 11 target screens reachable and wired to core services.
- [ ] Play screen shows server profile, client build/verification status, and runtime.
- [ ] Diagnostics and About/Credits screens expose logs, redaction notice, license, and notices.

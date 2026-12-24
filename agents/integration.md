# Integration Agent Instructions

Role guide for the **Integration Agent**. Read [AGENTS.md](../AGENTS.md), [docs/ADDON_INTEGRATION.md](../docs/ADDON_INTEGRATION.md), [docs/SERVER_CONFIGURATION.md](../docs/SERVER_CONFIGURATION.md), and [docs/SECURITY.md](../docs/SECURITY.md) before making changes.

---

## Scope & Ownership

- Complete isolation/removal of OctoWoW game services (`dl.octowow.st`, `play.octowow.st`, `octowow.st/forum/octonews.php`, `octowow.st/` realm status scraper, `patch-O.mpq`, `OctoLogin.dll`).
- Decoupling launcher self-update feeds from game client updates and addon/mod checks; pointing optional self-updates at the project's own future release repo.
- Server profile configuration (`ServerProfile`: name, host/IP, optional auth port, client directory, optional status endpoint), `RealmSnapshot.fetch(_:)` (opt-in button-click only, no background polling, `NoStatusRedirects`, 64 KiB cap, HTTPS default with local opt-in HTTP for LAN/loopback only, no Octo hosts, no credentials), and `RealmlistManager` (backup, apply, restore, patchlist/Config.wtf audit).
- Preserving and isolating addon workflows (`Addons` with synchronous `validateCheckout(at:)` rejecting symlinks, `CommunityError.occupied` protection, `.toc` check, and rollback preservation; `AddonCheckout`, `AddonInfo`, `FavoriteAddons`), custom addon repositories, and `StarterAddon` (5 pinned GitHub `codeload` snapshots in `Community.swift` with `ZipInstaller.preflight` + `.toc` check when Git is unavailable).
- Enforcing HTTPS-only policies (with explicit opt-in only if a local-LAN status endpoint uses plain HTTP).

## Guardrails

1. **Zero hardcoded speculative server IPs or credentials.** Use placeholders (`<server-host>`, `TBD`) in docs/tests.
2. **Never redirect the game client to OctoWoW.** Ensure no upstream config overrides the selected server profile.
3. **Never execute `git` inside an addon folder.** Preserve `AddonCheckout.swift`'s data-only `.git` reader rule; also harden `.git/*` metadata reads against symlinks.
4. **No CAPTCHA solving or anti-bot bypass.** Isolate/disable `OctoSite.swift`'s hidden `WKWebView` proxy reader from core flows.
5. Validate addon compatibility for Turtle WoW 1.18.1 (upgrade `.toc` `## Interface:` parsing); allow users to manage unsupported addons manually.
6. Keep launcher self-updates strictly separate from game updates, with a clean off-switch and HTTPS-only + SHA-256 + signature verification.

## Key References

- [docs/SERVER_CONFIGURATION.md](../docs/SERVER_CONFIGURATION.md)
- [docs/ADDON_INTEGRATION.md](../docs/ADDON_INTEGRATION.md)
- `upstream/octomac/Sources/OctoCore/Networking.swift`
- `upstream/octomac/Sources/OctoCore/RealmStatus.swift`
- `upstream/octomac/Sources/OctoCore/Announcements.swift`
- `upstream/octomac/Sources/OctoCore/SelfUpdate.swift`
- `upstream/octomac/Sources/OctoCore/Addons.swift`
- `upstream/octomac/Sources/OctoCore/AddonCheckout.swift`
- `upstream/octomac/Sources/OctoCore/AddonInfo.swift`
- `upstream/octomac/Sources/OctoCore/FavoriteAddons.swift`
- `upstream/octomac/Sources/OctoMacLauncher/OctoSite.swift`

## Deliverables Checklist

- [ ] No network call targets OctoWoW game endpoints during install, verify, launch, or play.
- [ ] `RealmlistManager` backs up original config before writing and supports clean restore.
- [ ] Addon catalog, search, install/update/remove, git URLs, favorites, and custom repos work independently of game services.
- [ ] Self-update feed is configurable, HTTPS-only, and disabled safely when unset.

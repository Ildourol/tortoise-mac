# Addon Integration & Decoupling

How the launcher preserves compatible addon management while strictly separating addon services from OctoWoW game services.

---

## 1. Separation Principle

Game installation/updates/server routing and addon browsing/installation are **completely independent domains**:
- Addon services **never** touch `WoW.exe`, `Data/*.mpq`, `realmlist.wtf`, or client update manifests.
- Game launch **never** blocks on addon catalog reachability.
- Users can manage addons entirely via **custom addon repositories** or **direct HTTPS git URLs** even if `octowow.st` is unreachable or disabled.

---

## 2. Preserved Capabilities (Verified (source))

From `upstream/octomac/Sources/OctoCore/{Addons,AddonCheckout,AddonInfo,FavoriteAddons}.swift`:
- **Catalog browsing & search** (local JSON cache + in-memory search).
- **Install from HTTPS git repository** (shallow clone into UUID staging inside `incoming/`, atomic move to `Interface/AddOns/<name>`).
- **Update installed addons** (compares remote commit via `git ls-remote`, fetches fresh copy, carries over user-added files, moves user-edited files to Trash as `"<addon> (your edits)"`).
- **Remove addons** (moves to Trash; optional saved-settings cleanup).
- **Favorites** (`FavoriteAddons.swift`, add by URL or catalog entry).
- **Saved-settings & addon list inspection** (non-Blizzard addons in `Interface/AddOns`).

### Security Controls to Preserve (`AddonCheckout.swift` & `Addons.swift`)
- **NEVER execute `git` inside an addon folder.** `AddonCheckout.swift` reads `.git` strictly as data (HEAD, refs, config, index parser) to prevent malicious `.git/config` / hooks execution.
- Process invocation uses argument arrays only (no shell, `Tools.swift:31-38`).
- URL validation blocks option injection, control chars, non-HTTPS schemes, `ext::`, `file://`, `ssh`, scp-style (`Addons.swift:215-226`).
- `--` separator before repo URL; stripped `GIT_*` env vars; `cwd = /`.

---

## 3. Decoupling from OctoWoW & Anti-Bot Proxies

| Upstream Component | Issue | Target Phase 4 Design |
|---|---|---|
| `octowow.st/api/addons.json` (`Addons.swift:38`) | Hardcoded single upstream catalog | Wrap behind `AddonCatalogProvider` protocol with user-configurable list of catalogs (enable/disable Octo public JSON catalog independently; add custom HTTPS/local JSON catalogs). |
| `OctoSite.swift` (hidden `WKWebView` proxy reader) | Used to fetch Octo git-server README pages behind JS anti-bot check | **Disable from core flows** (`ADR-005`). Fetch READMEs via plain HTTPS (GitHub/GitLab/Codeberg raw/API) when supported; gracefully show `.toc` metadata/description when a host requires a browser check. Never bypass anti-bot/CAPTCHA challenges. |
| `FavoriteAddons.swift:88-90` | Hardcodes `octowow.st/git` → `git.octowow.st/git` normalization | Make host-alias normalization configurable rather than hardcoded. |
| `AddonInfo.swift` README image URLs | Review scheme enforcement | Enforce HTTPS-only for remote README images. |

---

## 4. Custom Addon Repositories

Target Phase 4 adds user-managed repository entries (`addon-repos.json` in App Support):
- **JSON catalog URLs** (HTTPS, or explicit local `file://` JSON chosen by user): matches standard `{ name, owner, git, branch, toc, description, lastUpdated, stars }` schema with safe defaults for optional fields.
- **Direct HTTPS git URLs**: install/track/favorite any public addon git repo directly without requiring it in any catalog.
- **Per-repo enable/disable toggle**, refresh timestamp, and error isolation (one failing catalog does not break others).

---

## 5. Turtle WoW 1.18.1 Compatibility Validation

Upstream `.toc` parsing checks exact `11200` (and treats `nil` as compatible). Target Phase 4 upgrades:
1. **Bounded `.toc` read size** (prevent huge/malformed files).
2. **Comma-separated & repeated `## Interface:` headers** (modern multi-interface `.toc` format).
3. **Configurable target interface list** (default `11200`; adjust if Turtle WoW 1.18.1 reports an additional interface token — **Assumption / Unverified**, verify in `DEC-04`).
4. **Multi-TOC / wrapped repo handling** (warn clearly when repo layout nests `<addon>/<addon>.toc`).
5. **OctoWoW-exclusive addon warning**: Do **not** auto-install addons declaring exclusive/incompatible OctoWoW APIs; show clear compatibility badge and still allow manual install/management by the user.
6. **Hardening gaps to fix**:
   - Check `.git/config`, `HEAD`, `refs`, `packed-refs`, `shallow`, and `index` with `lstat`/non-symlink reads (`AddonCheckout.swift:96-99,120`).
   - Validate `AddonCheckout.isUsableBranch` at favorite creation time (`FavoriteAddons.swift:32-39`).
   - Reject/strip embedded credentials (`user:pass@`) in git URLs.
   - Rollback cleanly if update swap fails partway.

## 0.3.0 audit and verification

The original Browse page depended entirely on user-supplied catalogs. It now includes five starter entries. An existing addon folder is preserved on install, a missing TOC stops updates, and update checks report failed lookups. Interrupted swaps keep the original copy if rollback fails. The CLI and UI share the checks.

Run the offline suite with `swift test`. Run `TORTOISE_LIVE_COMMUNITY=1 swift test --filter liveCommunity` only when testing publisher downloads. This test installs addons and inspects DLLs in a disposable directory and edits a temporary load list. It never executes a DLL. Server policies, in-game behavior, and VanillaFixes compatibility require separate testing.

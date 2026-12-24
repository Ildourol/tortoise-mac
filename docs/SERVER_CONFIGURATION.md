# Server Configuration & Realmlist Management

Design for configurable local/remote server profiles, `realmlist.wtf` protection, and patch-list auditing.

> [!IMPORTANT]
> **No speculative server addresses**: Do **not** hardcode any IP, hostname, port, or OctoWoW server address in source code, defaults, or tests. Use explicit placeholders (`<server-host>`, `TBD`) until the user supplies their server details (`DEC-03`).

---

## 1. Upstream Audit Findings (Verified (source))

1. **No `realmlist.wtf` editor exists in `upstream/octomac`.**
   - `realmlist.wtf` is only listed in `isLauncherOwned` (`ClientManifest.swift:25-27,43`) so the Octo updater skips overwriting it, and collected in `LogBundle.swift`.
   - `SettingsView.swift:63` hardcodes the display label `play.octowow.st` as `"Login server"` without reading `realmlist.wtf`.
   - `SettingsView.swift:62` hardcodes `dl.octowow.st` as `"Client downloads"`.
2. **No patch-list synchronization exists in `GameLauncher.swift`** — upstream's "sync" came from fetching `client.torrent` (`ManifestFetcher.officialURL`, `Networking.swift:405`).
3. **Hidden login-routing risk**: `mods/OctoLogin.dll` (referenced in `DllMods.swift:226-232`) redirects login/world traffic to fixed Octo server IPs. Our launcher **excludes** it and warns the user if detected inside a client folder.
4. **Realm status**: `RealmStatus.swift:28-36` hardcodes `https://octowow.st/` and realms `C'Thun`, `N'Zoth`, `Y'Shaarj` via hidden `WKWebView`. Must be **disabled/replaced**.

---

## 2. `ServerProfile` Data Model (Phase 2)

Stored locally in `<LauncherAppSupport>/servers.json` (**never committed to git, never synced to external services**):

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | `UUID` | Yes | Stable profile identifier |
| `name` | `String` | Yes | Display name (e.g., `"My Local Server"`) |
| `host` | `String` | Yes | IPv4, IPv6, or hostname (validated: no whitespace, control chars, schemes, or OctoWoW redirects unless user deliberately types an explicit custom override warning) |
| `authPort` | `Int?` | No | Optional port (`1..65535`; omitted if client default `3724` is desired) |
| `clientDirectory` | `URL` | Yes | Path to managed Turtle WoW 1.18.1 client copy |
| `statusEndpoint` | `URL?` | No | Optional HTTP(S) JSON health/status endpoint (HTTPS default; explicit per-profile opt-in for plain `http://` on LAN/localhost only) |
| `realmlistFormat` | enum | Yes | Default matches verified client format (`set realmlist <host>[:<port>]`; confirm exact format on Turtle WoW 1.18.1 in `DEC-04`) |
| `setPatchlist` | `Bool` | Yes | Default **`false`** (never point `set patchlist` at OctoWoW or an unconfigured host; audit existing line) |

Supports multiple profiles (e.g., LAN server + remote server) and one active selection shown on the **Play** screen.

---

## 3. `RealmlistManager` Rules & Protection

1. **Locate all candidate realm config files** (verify exact layout on actual Turtle WoW 1.18.1 in `DEC-04`):
   - `<Client>/realmlist.wtf`
   - `<Client>/Data/<locale>/realmlist.wtf` (if locale subfolder exists)
   - `WTF/Config.wtf` keys: audit `realmList`, `patchlist`, `realmName`, `portal` (report if present; back up before modifying any key).
2. **Back up before first modification**:
   - Copy original file verbatim (preserving bytes, BOM, and line endings) to `<Client>/<state-dir>/backups/realmlist.wtf.original` (never overwrite an existing `.original` backup).
   - Keep a timestamped `.prev` snapshot before each subsequent change.
3. **Apply before launch**:
   - Validate no `octowow.st` / `play.octowow.st` / `dl.octowow.st` override exists in `realmlist.wtf` or `WTF/Config.wtf`.
   - Write target `set realmlist` line atomically (preserving CRLF if present).
   - Preserve patchlists during ordinary profile changes. Server → Apply to Client offers an explicit backed-up cleanup. Block active OctoWoW overrides before launch. The legacy setPatchlist field does not authorize removal.
4. **Restore button**: One-click restore of `<Client>/<state-dir>/backups/realmlist.wtf.original` (and optional `Config.wtf` backup).
5. **External mutation guard**: Before every launch, re-check `realmlist.wtf` against the selected `ServerProfile`. If modified externally, warn and offer to re-apply or keep.

---

## 4. Optional Server Status Endpoint

Replaces `RealmStatusMonitor.swift` / `RealmStatus.swift`:
- Disabled when `statusEndpoint == nil` (Play screen simply shows configured server name, host, and `"Status endpoint not configured"`).
- When configured: plain `URLSession` GET with short timeout (no hidden `WKWebView`), HTTPS-only by default (explicit user toggle required for local-LAN `http://`).
- Never falls back to `octowow.st`.

---

## 5. Verification Checklist for `DEC-04` (Actual Turtle WoW `1.18.1-7272-Hotfix-2026-04-12` Client)

- [x] Exact path(s) of `realmlist.wtf`: **root `realmlist.wtf` only** (25 B, no `Data/<locale>/`).
- [x] Original `realmlist.wtf` directive: `set realmlist <host>` (no `set patchlist` present).
- [x] `WTF/Config.wtf` keys verified: contains **`SET realmList "<host>"`** AND **`SET realmName "Tortoise WoW"`** (plus lowercase `SET farclip "500.000000"`). `RealmlistManager` must therefore audit/update **both** `realmlist.wtf` **and** `WTF/Config.wtf` `realmList`!
- [x] Clean client has **no** `mods/OctoLogin.dll`, `VanillaFixes.exe`, or custom realm redirect DLLs (`twloader.dll` and `twdiscord.dll` are present; `dlls.txt` contains `twdiscord.dll`).
- [ ] Confirm on MacBook Air M4 whether client accepts `host:port` syntax when a non-default `authPort` is specified.

## Optional Play dashboard (`RealmSnapshot` in `Sources/TortoiseCore/ServerProfile.swift`)

Set the profile's `statusEndpoint` and select **Check status** on Play. `RealmSnapshot.fetch(_:)` is **opt-in button-click only** with zero background polling. It validates the profile (no Octo hosts), rejects URLs containing credentials (`url.user` / `url.password`), uses an ephemeral `URLSession` with `NoStatusRedirects` (refusing HTTP redirects), requires HTTPS (or explicit `allowInsecureLocalStatus` for local/LAN hosts), requires HTTP `200`, and caps responses at **64 KiB** (`65,536` bytes).

```json
{"online":true,"players":42,"announcement":"Welcome to the realm."}
```

Only `online` is required. `players` must be a nonnegative integer and `announcement` is limited to 500 characters. A fetch error means status is unknown. The realmlist indicator checks configuration separately from availability.

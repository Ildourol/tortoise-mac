# Client Management

Design for local client detection, folder/ZIP installation, external SSD support, verification, repair, unexpected file reporting, and clean uninstallation.

---

## 1. Authoritative Source Rule

- The user's locally supplied, legally acquired **clean Turtle WoW 1.18.1 client** (directory or `.zip` archive) is the **only** installation source.
- **No downloads** from OctoWoW (`dl.octowow.st/download/client.torrent` disabled/removed) or external Turtle WoW download URLs.
- The original source folder/archive is strictly **read-only**: never patch, overwrite, move, or delete files inside it.

---

## 2. What Upstream OctoMac Had vs What We Add

| Capability | Upstream `octomac` (`248bb41`) | Target Phase 2 Design |
|---|---|---|
| Local folder import | Not implemented (only opens existing Octo-synced folder) | Read-only source import + optional copy to target directory |
| User-supplied ZIP install | Not implemented | Safe streaming extraction with Zip Slip, symlink, and zip-bomb checks |
| External SSD installation | Partial (`ClientFolder.usableSpace`) | Full destination free-space check covering copy/extract + staging + headroom |
| Client detection | Checks `client.torrent` manifest files (`ClientStatus.swift`) | `ClientInspector` checks `WoW.exe`, `Data/`, PE32 header, version/build, SHA-256 |
| Verification | BEP 3 SHA-1 torrent pieces (`PieceVerifier.swift`) | SHA-256 `import-manifest.json` created at import + on-demand re-verification |
| Repair | Downloads missing/bad files from `dl.octowow.st` | Repairs launcher-managed files only (or prompts user to re-import from local source) |
| Unexpected files | Ignored (except hardcoded `patch-6..a` sizes deleted, `ClientStatus.swift:86-92`) | **Reported** to user in UI/CLI; **never** auto-deleted |
| Clean uninstall | Manual CLI commands in `README.md:272-288` | Guided UI/CLI uninstall removing launcher state/runtime/caches while preserving game client unless explicitly requested |

---

## 3. `ClientInspector` Pipeline

1. **Locate root**: Verify selected folder contains `WoW.exe` and `Data/` (reject symlinks pointing outside the selected root via `lstat`/realpath).
2. **Inspect `WoW.exe`** (extending beyond `PEVersion.swift`, which only checks PE32 DLLs at `PEVersion.swift:7-12`):
   - Confirm PE32 header, machine type (`i386` / `x64`), subsystem, exact byte size.
   - Read `VS_FIXEDFILEINFO` version resource if present.
   - Extract version/build string (without trusting Octo's `0x437C04` / `0x437BFC` offsets unless matched).
   - Stream whole-file **SHA-256** (`Tools.sha256` 4 MiB chunks).
3. **Inventory client files**:
   - Enumerate `Data/` archives (all patterns, including `patch-*.mpq`, `patch-1.mpq`, locale folders if present).
   - Detect optional root files (`VanillaFixes.exe`, `dlls.txt`, `d3d9.dll`, `realmlist.wtf`, `WTF/Config.wtf`).
   - Flag unexpected executables/DLLs (especially `mods/OctoLogin.dll`, `transmogfix.dll`, or unknown `.exe`/`.dll` files) **without deleting or modifying them**.
4. **Match compatibility profile**: Compare whole-file `WoW.exe` SHA-256 against verified profiles (initially empty until `DEC-04` arrives). Unknown builds launch cleanly with **all patches and optional DLL mods disabled**.

---

## 4. Installation Workflows

### 4.1 Import Existing Folder (In-Place Reference)
- Validates folder with `ClientInspector`.
- Records `import-manifest.json` (relative path, size, mtime, SHA-256) inside `<Client>/<state-dir>/`.
- Backs up original `realmlist.wtf` (and touched `WTF/Config.wtf` keys on first write) into `<Client>/<state-dir>/backups/`.
- Does **not** modify `WoW.exe`, `Data/`, or unexpected files.

### 4.2 Copy Folder to Target Directory (Including External SSD)
- Checks destination filesystem writability, case-sensitivity, and free disk space: `required = totalSourceBytes + 1 GiB headroom` (or `max(1 GiB, 10%)`).
- Copies into `<Destination>/<state-dir>/incoming/import-<uuid>/` with progress callback (bytes copied, current file, cancellable).
- Verifies copied files' SHA-256 against source during/after copy.
- Promotes files atomically on the same volume (`rename(2)` with safe unwrapped path handling, fixing `ClientFolder.swift:62-71`).
- Handles external SSD unplug/unmount gracefully without corrupting partial staging.

### 4.3 Install from User-Supplied ZIP Archive
- Inspects archive central directory before extracting:
  - Reject absolute paths, `..` traversal (Zip Slip), Windows reserved device names, NUL bytes, drive colons, control chars.
  - Reject symlink entries (or entries whose parent path is a symlink).
  - Detect zip bombs: enforce max entry count, max uncompressed total size, and compression ratio alert.
  - Check destination free space against total uncompressed size + staging headroom.
- Handles single top-level wrapper folder inside the ZIP (common when zipping a `TurtleWoW/` folder).
- Extracts into staging directory, runs `ClientInspector`, computes SHA-256 `import-manifest.json`, and atomically moves into destination.
- Never modifies or deletes the user's source `.zip`.

---

## 5. Verification, Repair, Cache & Unexpected Files

- **Quick status**: Size + mtime comparison against `import-manifest.json` (fast startup check).
- **Full verify**: Streaming SHA-256 of every file in `import-manifest.json` with progress and cancellation.
- **WDB cache preservation (`0.3.0`)**: `LaunchOptions.clearWDBBeforeLaunch` now defaults to `false` (`GameLauncher.swift:44-60`, `LauncherModel.swift:179`), preserving the `WDB/` cache unless the user explicitly opts in via Tweaks or Settings.
- **Read-only dry-run**: `GameLauncher.prepareClient(..., dryRun: true)` (`GameLauncher.swift:271-325`) inspects and reports launch state without mutating `realmlist.wtf`, `WDB/`, or renderer DLLs.
- **Windows `\r\n` / CR newline handling**: Fixed in `ConfigWtf`, `DllsTxt`, `RealmlistManager`, and `DisplayMatch` so CRLF and bare CR line endings in Windows client files are preserved/handled cleanly.
- **Unexpected files**: Any file present in the client root or `Data/` that is not in `import-manifest.json` (and not a launcher-managed cache/backup/custom-MPQ/addon/log) is listed in a non-destructive report. The launcher **never** deletes unexpected files automatically.
- **Repair scope**:
  - **Launcher-managed files** (state dir, backups, `dlls.txt` when managed, optional copied `winerosetta.dll` / `d3d9.dll` if enabled, extracted fonts): repaired from verified local kit/backup.
  - **Game files** (`WoW.exe`, `Data/*.mpq`): **never** fetched from external servers; launcher prompts the user to re-verify or re-import from their own local folder/ZIP.
- **Staging path safety**: Fix upstream `ClientUpdater.swift` `/` → `__` flattening collision by staging with hashed/structured relative paths.

---

## 6. Clean Uninstallation

Launcher uninstall action (UI + CLI):
1. Stops any running Wine process started by this launcher (`wineserver -k`).
2. Removes launcher-owned directories (pending final names from `DEC-01`):
   - `~/Library/Application Support/<LauncherAppSupport>/` (Runtime, Prefix, Prefix-FEX, Home, Downloads, Logs, Updates, Fonts, `servers.json` — optional keep toggle for `servers.json`)
   - `~/Library/Caches/<bundle-id>`
   - `~/Library/WebKit/<bundle-id>` (if created)
   - `~/Library/HTTPStorages/<bundle-id>.binarycookies` (if created)
   - `defaults delete <bundle-id>`
3. Optionally removes `<Client>/<state-dir>/` (after restoring original `realmlist.wtf` backup if the user wants).
4. **Preserves the user's game client folder** (`WoW.exe`, `Data/`, `Interface/`, `WTF/`) by default unless the user explicitly checks an unrecoverable delete option.

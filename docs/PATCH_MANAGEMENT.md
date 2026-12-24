# Custom MPQ Patch Management

Architecture for optional, user-controlled custom MPQ patches.

> [!IMPORTANT]
> **Clean client default**: Zero optional MPQs (no HD textures, models, visual packs, Project Reforged modules, or Octo raid visuals `patch-O.mpq`) are installed, advertised as required, or enabled by default.

---

## 1. Upstream Audit Findings (`Patches.swift` & `MPQ.swift`)

**Verified (source)** in `upstream/octomac/Sources/OctoCore/Patches.swift` and `MPQ.swift`:
- **Hardcoded third-party catalogs**:
  - `HDModule.reforged` (`Patches.swift:87-107`): 14 modules (`A, C, G, I, B, D, E, L, M, N, P, S, T, U`) pointing at Cloudflare R2 bucket `https://pub-0f05631d243e4046993fc02ca7be9542.r2.dev/patches` (`:62`).
  - `HDModule.raidVisuals` (`Patches.swift:66,77-84`): `https://dl.octowow.st/client/latest/Data/patch-O.mpq` (conflicts with `C`).
  - *Good news*: Upstream did **not** auto-install any of these by default — they were UI-triggered only.
- **Reusable generic core**: `DataPatch` listing, enable/disable rename (`.mpq` ↔ `.mpq.disabled`), Trash removal, user file `add()` with `isMPQ` header check (`MPQ\x1A` / `MPQ\x1B`, `:227-232`), JSON record persistence, declarative conflict/requires `blockers()` algorithm.
- **Security & correctness gaps to fix in Phase 4**:
  1. `Patches.install()` does **not** check `isMPQ` on downloaded files.
  2. `sha256` is **optional** — only `patch-O.mpq` verified a checksum; Project Reforged passed `sha256: nil` (`LauncherModel.swift:574-578`).
  3. `letter` and `source` are not validated inside `Patches.install()`.
  4. `letter(of:)` only recognizes single ASCII letters `patch-<A-Z>.mpq` (`:143-151`); numeric (`patch-1.mpq`), locale, or multi-letter names are ignored.
  5. No symlink containment check on `Data/` files.
  6. Multi-patch set install is sequential with no rollback on partial failure (`LauncherModel.swift:552-558`).
  7. No MPQ content-level conflict detection (only static `conflicts` metadata for `O` vs `C`).
  8. `MPQ.swift` lacks `sectorShift` bounds checks, `fileSize`/allocation caps, and optional sector CRC checks; `GameFonts.downloadFrizQuadrata` falls back to Octo's manifest web seed.

---

## 2. Target `PatchManager` Design (Phase 4)

### 2.1 Default State
- Clean Turtle WoW 1.18.1 client starts with **no launcher-managed custom MPQs**.
- Hardcoded Octo `patch-O.mpq` and Project Reforged R2 catalog are **removed/isolated** from default code paths.
- Base client `Data/*.mpq` archives (recorded in `import-manifest.json`) are **protected** and cannot be overwritten, disabled, or deleted by `PatchManager`.

### 2.2 Supported Operations
- **Import local MPQ file**:
  - Verify regular non-symlink file, `isMPQ` magic bytes (`MPQ\x1A` or `MPQ\x1B`), and optionally parse archive header bounds via hardened `MPQ.swift`.
  - Compute SHA-256 and record in `patches.json`.
  - Prompt for target patch name/letter (respecting free slots and client naming conventions verified in `DEC-04`).
  - Check available disk space; stage atomically and promote with `rename(2)`.
- **Enable / Disable**: Toggle between `<name>.mpq` and `<name>.mpq.disabled` (rejecting collisions and verifying regular non-symlink files).
- **Metadata & version tracking** (`<Client>/<state-dir>/patches.json`):
  - `id`, `displayName`, `filename`, `description`, `version`, `source` (`local:<filename>` or `repo:<repo-id>:<patch-id>`), `sha256`, `size`, `enabled`, `installedAt`, `requires`, `conflicts`, `isBaseClientProtected`.
- **Checksum verification**: Mandatory SHA-256 verification for all managed remote downloads and on-demand verification for local imports.
- **Conflict detection**:
  1. Filename/slot collision against base client `Data/` archives or another custom patch.
  2. Declared `requires` / `conflicts` graph validation.
  3. Best-effort MPQ header/table collision warning (future enhancement after hardening `MPQ.swift`).
- **Backups & rollback**:
  - Before replacing or disabling/removing a patch, preserve previous file copy or backup metadata in `<Client>/<state-dir>/backups/patches/`.
  - Atomic multi-patch set installs: stage and verify all files first; roll back all changes if any step fails.
- **Future custom patch repository schema (opt-in JSON, HTTPS-only)**:
  - Empty by default. User can explicitly add a custom HTTPS repository URL whose manifest specifies `id`, `name`, `description`, `version`, `filename`, `url` (HTTPS-only), `size`, `sha256` (**required**), `requires`, `conflicts`.
  - Never allow a remote patch repository to target `WoW.exe`, `realmlist.wtf`, or base client protected archives.

---

## 3. MPQ Naming & Loading Conventions

- Classic 1.12/1.18 clients load `Data/patch.MPQ`, numeric patches (`patch-2.MPQ`, etc.), and single-letter patches (`patch-A.MPQ`..`patch-Z.MPQ`) in ASCII sort order — **exact Turtle WoW 1.18.1 conventions must be verified against the user's real `Data/` listing in `DEC-04`**.
- `PatchManager` treats every file already present at import time (in `import-manifest.json`) as protected base client data.
- Disable upstream `ClientStatus.oldClientArchives` (`patch-6..a` exact-size cleanup) permanently so no client patch is ever silently trashed.

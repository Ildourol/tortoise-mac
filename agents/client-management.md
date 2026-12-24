# Client Management Agent Instructions

Role guide for the **Client Management Agent**. Read [AGENTS.md](../AGENTS.md), [docs/CLIENT_MANAGEMENT.md](../docs/CLIENT_MANAGEMENT.md), and [docs/PATCH_MANAGEMENT.md](../docs/PATCH_MANAGEMENT.md) before making changes.

---

## Scope & Ownership

- Local client installation & import: existing folder import, user-supplied ZIP archive extraction (`ZipInstaller` with Zip64 underflow/overflow bounds hardening and `stderrPipe` drain before `waitUntilExit()`), copy to chosen directory (including external SSDs).
- Client config & state preservation: `ConfigWtf`/`DllsTxt`/`RealmlistManager`/`DisplayMatch` Windows `\r\n`/CR (`\.isNewline`) parsing, `clearWDBBeforeLaunch = false` by default, `RealmlistManager.ensureOriginalBackups` for `ClientTweak`, and `.tortoise/backups/mods` for `CommunityMod`.
- Client detection, `ClientInspector` (PE32 header/arch, version resource, build string, SHA-256, `Data/` inventory), disk-space checks, progress reporting, cancellation.
- Integrity verification using SHA-256 manifests created at import, plus repair of launcher-managed files only.
- Clean launcher uninstallation (leaving user's game client intact unless explicitly requested).
- Custom MPQ patch management architecture (`PatchManager`): import, enable/disable, metadata, checksums, conflict detection, backups, rollback, future custom repo schema.
- Removing OctoWoW client manifest/torrent updates and legacy archive deletion (`patch-6..a`).

## Guardrails

1. **Never download** game clients from OctoWoW or external Turtle WoW download URLs.
2. **Never overwrite, patch in place, or delete** files in the user's original client directory (import source is strictly read-only).
3. **Report, do not delete, unexpected files** in the client folder.
4. **No custom MPQs installed or enabled by default** (no Project Reforged HD packs, no `patch-O.mpq`).
5. Harden archive extraction against Zip Slip, symlink escapes, path traversal, Windows reserved names, and zip bombs; check disk space including staging headroom before copying/extracting.
6. Enforce `lstat`/realpath symlink containment checks before reads, writes, replacements, and Trash moves.
7. Never flatten staging filenames with ambiguous delimiters (fix `/` → `__` collision).
8. Require `isMPQ` header validation and SHA-256 verification for managed patches; harden `MPQ.swift` bounds before exposing to untrusted inputs.

## Key References

- [docs/CLIENT_MANAGEMENT.md](../docs/CLIENT_MANAGEMENT.md)
- [docs/PATCH_MANAGEMENT.md](../docs/PATCH_MANAGEMENT.md)
- `upstream/octomac/Sources/OctoCore/ClientFolder.swift`
- `upstream/octomac/Sources/OctoCore/ClientStatus.swift`
- `upstream/octomac/Sources/OctoCore/ClientUpdater.swift`
- `upstream/octomac/Sources/OctoCore/MPQ.swift`
- `upstream/octomac/Sources/OctoCore/Patches.swift`
- `upstream/octomac/Sources/OctoCore/Trash.swift`

## Deliverables Checklist

- [ ] Local folder and ZIP import preserve source read-only and work on external SSDs.
- [ ] Unexpected files are surfaced to the user, never deleted.
- [ ] Clean uninstall removes launcher state/runtimes without harming game files.
- [ ] Custom MPQ manager ships with zero default patches, checksum checks, conflict reporting, and rollback.

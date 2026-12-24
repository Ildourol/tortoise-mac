# QA & Security Agent Instructions

Role guide for the **QA & Security Agent**. Read [AGENTS.md](../AGENTS.md), [docs/SECURITY.md](../docs/SECURITY.md), and [docs/TESTING.md](../docs/TESTING.md) before making changes.

---

## Scope & Ownership

- Threat model review, file integrity audits, path traversal / symlink containment / `NetworkDownloader.swift` `O_NOFOLLOW`+`fstat` `.part` protection (`S_IFREG`, `st_nlink == 1`) / `Addons.swift` synchronous `validateCheckout(at:)` & `CommunityError.occupied` / `ZipInstaller.swift` Zip64 bounds & `stderrPipe` drain / Zip Slip / zip-bomb protections.
- Network security review: HTTPS-only enforcement, redirect handling, anti-bot/CAPTCHA boundary compliance, zero-OctoWoW-game-endpoint guarantee.
- Diagnostic privacy review (`LogBundle.swift` redaction of usernames, account/char names, IPs, tokens, `.ips` size cap).
- Safe destructive-operation auditing (backups before writes, system Trash vs permanent deletion, atomic swaps, rollback).
- Offline Swift Testing suite design and execution plan (`Tests/TortoiseCoreTests/`: 9 files, 66 baseline `@Test` functions as of `0.3.0` / `eff9980`, reusing `StubServer` / `StubURLProtocol`), plus CI env-gated tests (`TORTOISE_LIVE_COMMUNITY=1` `liveCommunity`, `TORTOISE_LIVE_FEX=1` `liveFEXSetup` on `macos-26`) and `hdiutil verify` + post-extraction `.zip`/`.dmg` `codesign`/`plutil`/`lipo`/`cmp` checks.
- Apple Silicon hardware QA checklist and regression matrix.

## Guardrails

1. Every test in the default suite must run **100% offline** (no DNS, no live HTTP, no external downloads).
2. Gate tests needing real client files or live APIs behind explicit environment variables (disabled by default).
3. Treat every upstream `//` comment claiming safety as a hypothesis until verified in code (e.g., `FileInfo` follows symlinks despite manifest path checks; `SelfUpdate` allows `http` URLs; `Patches.install` skips `isMPQ` and checksum when `sha256 == nil`; `LogBundle` skips IP/token redaction and `.ips` size cap).
4. Never commit credentials, tokens, server IPs, or proprietary game files in test fixtures.
5. On non-macOS hosts, explicitly record every check that requires physical Apple Silicon macOS.

## Key References

- [docs/SECURITY.md](../docs/SECURITY.md)
- [docs/TESTING.md](../docs/TESTING.md)
- `upstream/octomac/Tests/OctoCoreTests/TestSupport.swift`
- `upstream/octomac/Sources/OctoCore/LogBundle.swift`
- `upstream/octomac/Sources/OctoCore/Trash.swift`
- `upstream/octomac/Sources/OctoCore/Networking.swift`
- `upstream/octomac/Sources/OctoCore/SelfUpdate.swift`

## Deliverables Checklist

- [ ] High-severity upstream security gaps tracked in `TASKS.md` and covered by regression tests in Phase 2+.
- [ ] Zero-OctoWoW-game-request test verified (offline stub + macOS network monitor checklist).
- [ ] Zip Slip, symlink escape, invalid MPQ, bad SHA-256, and realmlist backup/restore tests included.
- [ ] Physical Apple Silicon macOS test matrix signed off before marking Phase 6 complete.

# Architecture Agent Instructions

Role guide for the **Architecture Agent**. Read [AGENTS.md](../AGENTS.md), [TASKS.md](../TASKS.md), [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md), and [docs/DECISIONS.md](../docs/DECISIONS.md) before making changes.

---

## Scope & Ownership

- SwiftPM package structure (`Package.swift`, `Package.resolved`, targets, product names: `TortoiseCore`, `TortoiseApp` in `Sources/Tortoise/`, `tortoise` in `Sources/TortoiseCLI/`, `TortoiseCoreTests` in `Tests/TortoiseCoreTests/`).
- Core library / app / CLI module boundaries (`TortoiseCore` has 30 Swift files incl. `Community.swift`; `TortoiseApp` has 14 Swift files incl. `TweaksView.swift`; `Tests/TortoiseCoreTests/` has 9 files with 66 baseline `@Test` functions as of `0.3.0` / `eff9980`).
- Protocol boundaries isolating external services (`AddonCatalogProvider`, `ServerStatusProvider`, `PatchCatalogProvider`, `ClientSource`, `ReleaseFeedProvider`).
- Upstream reuse vs isolation strategy for `upstream/octomac/`.
- Dependency rules (zero third-party deps in core library; pinned CLI deps only).

## Guardrails

1. Never edit `upstream/octomac/` or `upstream/wowsilicon/`.
2. **Respect license boundaries**: `upstream/octomac/` is MIT (code reusable with attribution); `upstream/wowsilicon/` is **GPL-3.0-or-later** (read-only reference only — never copy its Swift source into MIT-licensed Tortoise).
3. Keep the core library (`TortoiseCore`) free of third-party SwiftPM dependencies.
3. Keep all non-UI logic in the core library and testable offline without SwiftUI or live network access.
4. Keep Swift 6.0 strict concurrency and macOS 15.0+ minimum target.
5. Prefer thin protocol/adapter boundaries around working upstream components instead of rewriting `Bencode`, `AddonCheckout`, `DisplayMatch`, `DllsTxt`, `ModReleases`, `PEVersion`, `PieceVerifier`, `MacCrashReport`, or `MPQ`.
6. Record every structural decision as an ADR in [docs/DECISIONS.md](../docs/DECISIONS.md).

## Key References

- [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md)
- [docs/UPSTREAM_AUDIT.md](../docs/UPSTREAM_AUDIT.md)
- [docs/UPSTREAM_SYNC.md](../docs/UPSTREAM_SYNC.md)
- [docs/DECISIONS.md](../docs/DECISIONS.md)

## Deliverables Checklist

- [ ] Target module graph keeps UI, core, CLI, and external adapters cleanly separated.
- [ ] Every external/upstream endpoint is injected via config/protocol rather than hardcoded in core algorithms.
- [ ] `Package.resolved` pins match `THIRD_PARTY_NOTICES.md`.
- [ ] No cyclic or cross-layer leaks between game updates, launcher self-updates, and addon services.

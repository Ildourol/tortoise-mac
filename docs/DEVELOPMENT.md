# Development Guide

Local environment setup, repository conventions, and workflow across Windows (audit/planning/docs) and Apple Silicon macOS (build/test/runtime).

---

## 1. Repository Layout

```text
Project Mac client/
├── upstream/octomac/       # READ-ONLY upstream reference (248bb41, v0.1.17)
├── AGENTS.md               # Governance, guardrails, agent contract
├── README.md               # Overview & quick start
├── ROADMAP.md              # Phased roadmap
├── TASKS.md                # Prioritized task backlog
├── CHANGELOG.md            # Release & milestone changelog
├── LICENSE                 # MIT license (preserves upstream attribution)
├── THIRD_PARTY_NOTICES.md  # Consolidated third-party attribution
├── docs/                   # 15 architecture, audit, policy, and ops docs
└── agents/                 # 8 role-specific agent instruction guides
```

The standalone SwiftPM package (`Package.swift`, `Package.resolved`, `Sources/Tortoise/`, `Sources/TortoiseCore/`, `Sources/TortoiseCLI/`, `Tests/TortoiseCoreTests/`, `scripts/`, `VERSION` `0.3.0`) lives at the project root **outside** `upstream/octomac/` and `upstream/wowsilicon/`.

---

## 2. Apple Silicon macOS Prerequisites (Building & Running)

- **Hardware**: Apple Silicon Mac (`arm64`)
- **OS**: macOS 15.0+ (macOS 26.5+ only if testing experimental FEX runtime)
- **Toolchain**: Xcode 16+ / Swift 6.0 (SwiftPM package, no `.xcodeproj`)
- **Optional for git addons**: Xcode Command Line Tools (`/usr/bin/git`)
- **Game client**: User-supplied clean Turtle WoW 1.18.1 client copy (keep original read-only!)

---

## 3. Windows / Non-macOS Host Limitations

This workspace was initialized on **Windows**. On a Windows or Linux host:
- **Can do**: Source audits, documentation, ADRs, static inspection, code edits, git hygiene (`git diff --check`).
- **Cannot run**: `swift build`, `swift test`, SwiftUI compilation, `scripts/build-app.sh`, `scripts/package-release.sh`, `codesign` / `notarytool`, Rosetta 2, Wine, FEX, MTLd3D, D9VK, Metal HUD, or live macOS launch verification.

Whenever completing code changes on a non-macOS host, explicitly list the exact macOS commands needed for verification (see [TESTING.md](TESTING.md)).

---

## 4. Upstream Reference Commands (macOS — `upstream/octomac`)

Verified from `upstream/octomac/Package.swift` and `README.md`:

```bash
# Offline test suite (no network calls by default)
swift test

# Build release app bundle
./scripts/build-app.sh

# Package ZIP + SHA-256 checksum
./scripts/package-release.sh
```

> Never run destructive modifications inside `upstream/octomac/`. Treat it purely as a pinned read-only reference.

---

## 5. Development Conventions

1. **Evidence-first**: Cite exact file paths and line numbers; label assumptions explicitly.
2. **Minimal diffs**: Reuse audited OctoMac modules behind clean boundaries rather than rewriting working code.
3. **Zero external core deps**: Keep the core library free of third-party SwiftPM dependencies (`ADR-001`).
4. **No secrets or game files**: Never commit IPs, credentials, tokens, certificates, private keys, or WoW/Turtle WoW files.
5. **Sync docs**: Update `TASKS.md`, `ROADMAP.md`, `CHANGELOG.md`, and relevant `docs/*.md` alongside code changes.
6. **Git hygiene**: Avoid destructive git commands; run `git diff --check` before handing back changes.

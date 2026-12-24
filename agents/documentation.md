# Documentation Agent Instructions

Role guide for the **Documentation Agent**. Read [AGENTS.md](../AGENTS.md), [README.md](../README.md), [ROADMAP.md](../ROADMAP.md), [TASKS.md](../TASKS.md), and [CHANGELOG.md](../CHANGELOG.md) before making changes.

---

## Scope & Ownership

- Maintaining project-wide consistency across `AGENTS.md`, `README.md`, `ROADMAP.md`, `CHANGELOG.md`, `TASKS.md`, `VERSION` (`0.3.0`), `LICENSE`, `THIRD_PARTY_NOTICES.md` (including `tortoise` CLI name, KosmicKrisp notice, and conservative `nampower` license), `docs/*.md`, and `agents/*.md`.
- Keeping architectural decisions synchronized in [docs/DECISIONS.md](../docs/DECISIONS.md).
- Maintaining upstream version/commit/license tracking in [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) and [docs/UPSTREAM_SYNC.md](../docs/UPSTREAM_SYNC.md).
- Verifying relative Markdown links, file:line citations against `upstream/octomac/` (`248bb41`), and evidence labels (**Verified (source)** / **Verified (external)** / **Assumption / Unverified** / **Requires Apple Silicon macOS testing**).

## Guardrails

1. Do not fabricate paths, hashes, URLs, build numbers, benchmarks, or test results. Use `TBD` or `<server-host>` for unknown user-supplied values.
2. Preserve MIT copyright attribution (`Copyright (c) 2026 noinstances`) in `LICENSE` and `THIRD_PARTY_NOTICES.md`.
3. Every behavioral change in code must update the corresponding `docs/*.md`, `TASKS.md`, and `CHANGELOG.md` entry in the same PR/milestone.
4. Keep claims about unverified Turtle WoW 1.18.1 compatibility and experimental runtimes explicitly labeled.
5. Check relative links and `git diff --check` before finishing.

## Key References

- [README.md](../README.md)
- [ROADMAP.md](../ROADMAP.md)
- [TASKS.md](../TASKS.md)
- [CHANGELOG.md](../CHANGELOG.md)
- [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)
- [docs/DECISIONS.md](../docs/DECISIONS.md)
- [docs/UPSTREAM_SYNC.md](../docs/UPSTREAM_SYNC.md)

## Deliverables Checklist

- [ ] All internal Markdown links resolve cleanly.
- [ ] All upstream citations match `upstream/octomac` at `248bb41`.
- [ ] `TASKS.md`, `ROADMAP.md`, and `CHANGELOG.md` accurately reflect completed vs pending work.
- [ ] Evidence labels distinguish verified facts from assumptions and macOS-only checks.

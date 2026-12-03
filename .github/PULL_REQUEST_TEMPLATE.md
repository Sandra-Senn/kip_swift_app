## What and why
<!-- Plan step (docs/plan.md), what changes, and why. -->

**ADR:** <!-- e.g. [ADR-0003](../docs/adr/0003-scan-chat-messages-for-harassment.md), or "none" -->

## AI involvement (ADR-0001)
- [ ] No AI involvement
- [ ] AI-assisted: commits carry `AI-Assisted: yes`
- [ ] AI draft of a security-critical module, tagged `ai-draft/<module>` before any human edit
  - Tag: <!-- ai-draft/... -->
  - Explain-back entry in the journal: <!-- docs/journal/YYYY-MM-DD.md -->

## Screenshots (only for iOS UI changes)
Smallest and largest iPhone, as in the `ios.yml` matrix (`scripts/pick-simulator.sh`).

| Smallest | Largest |
|---|---|
| <!-- screenshot --> | <!-- screenshot --> |

## Checklist
- [ ] Tests pass: `swift test --parallel` (and `ios.yml` for app changes)
- [ ] Format is clean: `swift format lint --strict --recursive Package.swift Sources Tests ios`
- [ ] No test-only code in the release build: test-only code is inside `#if TESTING`, and
      `scripts/check-release-no-test-plane.sh` passes (CI job `release-has-no-test-plane`)
- [ ] The rules in `AGENTS.md` still hold; no check was weakened or skipped

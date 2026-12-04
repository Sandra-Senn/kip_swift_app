# State: where the work stands

Read this file and `docs/plan.md` before you start a plan step. Together they tell a new session
what is done, what is in flight on which branch, and what comes next, without having to rediscover
it from git history.

**Last updated:** 2026-12-04

Whoever finishes, stops or hands off a step updates this file in the same PR: the step's row in
"Steps", the "Branches and PRs" table, and "Next". Keep entries short and factual; history belongs in
git and the journal, not here.

## Branches and PRs

PRs are often stacked: check the base branch, not only whether a PR is merged.

| Branch | PR | Base | Contents | Status |
|---|---|---|---|---|
| `phase2/core-dtos` | #1 | `main` | Steps 11–12, chat flags, ADR-0003, `docs/plan.md` | Merged |
| `phase2/db-models` | #2 | `phase2/core-dtos` | Step 12 | Merged (via #1) |
| `chore/repo-guardrails` | #3 | `main` | `AGENTS.md`, PR template, format check, Dependabot, this file, source-of-truth map, agent docs path check | Merged |
| `chore/state-after-3` | #4 | `main` | Journal 2026-11-30 (cherry-picked `97fb339`), this update | Open |
| `phase3/regionkit-projection` | #5 | `main` | Step 17 | Pushed with tag `ai-draft/regionkit-projection`; draft PR, waits for the explain-back entry |
| `phase2/auth` | #6 | `chore/state-after-3` | Step 13 | Draft PR, tag `ai-draft/auth`; waits for the explain-back entry. Retarget to `main` after #4 is merged |

## Steps

Status: done (on `main`), branch (done on a branch, not on `main`), wip, open.

| Steps | What | Status | Where |
|---|---|---|---|
| 1–7 | Phase 0: toolchain, Swift package, docs skeleton | done | `main` |
| 8–10 | Phase 1: CI workflows, iOS shell, release check | done | `main` |
| 11–12 | DTOs, field allow-lists, Fluent models and migrations | done | `main` |
| 13 | Auth: Sign in with Apple, sessions, 18+ gate, test-only sign-in | branch | `phase2/auth` (explain-back entry missing) |
| 14–16 | Authorization, profile CRUD, XCTVapor tests | open | |
| 17 | Projection WGS84 → LV95 / UTM | branch | `phase3/regionkit-projection` (explain-back entry missing) |
| 18–26 | Rest of RegionKit | open | |
| 27–50 | Phases 4–9 | open | |

## Checkpoints

Where an unfinished step left off, so the next session can continue it. Delete a checkpoint when
the step is done.

- **Step 17:** code and round-trip tests done, branch and tag pushed, draft PR open. The tag
  `ai-draft/regionkit-projection` stays on the unchanged pre-rebase draft (`78477cd`) and must not
  be moved. Still needed: the author's explain-back entry in `docs/journal/` (ADR-0001), then mark
  the PR ready and merge.
- **Step 13:** draft done and tagged `ai-draft/auth`; 93 tests, format and release check pass
  locally. Still needed: the author's explain-back entry (row in `docs/journal/2026-11-30.md`),
  the two open decisions below, then mark #6 ready.

## Open decisions for the author

Things an agent must not decide alone. Ask, then record the answer in an ADR or here.

- **Session token format (step 13):** the draft uses opaque random tokens with only their SHA-256
  stored (revocable, no signing key). If that stays, `SESSION_SIGNING_KEY` in `.env.example` is
  unused and should be removed; the alternative is a signed JWT with that key. Record the choice
  in an ADR.
- **18+ gate input (step 13):** the draft asks a new account for its birth date, checks it and
  discards it. Alternative: a plain "I am 18 or older" confirmation. Both are self-declared.

## Next

1. Merge #4 (journal 2026-11-30 and this update), then retarget #6 to `main`.
2. Author: explain-back entries for steps 11, 12, 13 (journal 2026-11-30) and 17; decide the two
   open decisions above.
3. Step 14 (authorization middleware, `ai-draft/authz`) builds on #6; step 18 (km grid) builds on #5.

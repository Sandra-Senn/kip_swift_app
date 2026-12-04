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
| `chore/state-after-3` | #4 | `main` | Journal 2026-11-30 (cherry-picked `97fb339`), this update | Merged |
| `phase3/regionkit-projection` | #5 | `main` | Step 17 | Merged; explain-back entry still missing |
| `phase2/auth` | #6 | `chore/state-after-3` | Step 13 | Merged into `chore/state-after-3` after #4 had gone to `main`, so it is not on `main` |
| `chore/rescue-auth` | (new) | `main` | Merges `chore/state-after-3` (step 13 from #6) into `main`; this update | Draft PR, waits for the explain-back entry for step 13 |

## Steps

Status: done (on `main`), branch (done on a branch, not on `main`), wip, open.

| Steps | What | Status | Where |
|---|---|---|---|
| 1–7 | Phase 0: toolchain, Swift package, docs skeleton | done | `main` |
| 8–10 | Phase 1: CI workflows, iOS shell, release check | done | `main` |
| 11–12 | DTOs, field allow-lists, Fluent models and migrations | done | `main` |
| 13 | Auth: Sign in with Apple, sessions, 18+ gate, test-only sign-in | branch | `chore/rescue-auth` (explain-back entry missing) |
| 14–16 | Authorization, profile CRUD, XCTVapor tests | open | |
| 17 | Projection WGS84 → LV95 / UTM | done | `main` (explain-back entry missing) |
| 18–26 | Rest of RegionKit | open | |
| 27–50 | Phases 4–9 | open | |

## Checkpoints

Where an unfinished step left off, so the next session can continue it. Delete a checkpoint when
the step is done.

- **Step 17:** merged with #5. The explain-back entry is still missing: the author fills the
  `ai-draft/regionkit-projection` row in `docs/journal/2026-11-30.md`. Do not move the tag (`78477cd`).
- **Step 13:** draft done and tagged `ai-draft/auth`; 93 tests, format and release check pass
  locally. Still needed: the author's explain-back entry (row in `docs/journal/2026-11-30.md`),
  the two open decisions below, then mark the `chore/rescue-auth` PR ready and merge it.
  The tag `ai-draft/auth` (`1d838ab`) is an ancestor of that branch; it was merged, not rebased.

## Open decisions for the author

Things an agent must not decide alone. Ask, then record the answer in an ADR or here.

- **Session token format (step 13):** the draft uses opaque random tokens with only their SHA-256
  stored (revocable, no signing key). If that stays, `SESSION_SIGNING_KEY` in `.env.example` is
  unused and should be removed; the alternative is a signed JWT with that key. Record the choice
  in an ADR.
- **18+ gate input (step 13):** the draft asks a new account for its birth date, checks it and
  discards it. Alternative: a plain "I am 18 or older" confirmation. Both are self-declared.

## Next

1. Author: explain-back entries for steps 11, 12, 13 and 17 (`docs/journal/2026-11-30.md`); decide
   the two open decisions above; then merge the `chore/rescue-auth` PR (step 13 to `main`).
2. When merging a stacked PR, first check that its base is still open. If the base is already
   merged, retarget the PR to `main` before merging (#6 got stranded this way).
3. Step 18 (km grid, `ai-draft/regionkit-grid`) can start from `main` now. Step 14 (authorization,
   `ai-draft/authz`) builds on step 13: branch from `chore/rescue-auth` or wait until it is merged.

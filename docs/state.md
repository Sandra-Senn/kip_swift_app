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
| `phase3/regionkit-projection` | #5 | `main` | Step 17 | Merged |
| `phase2/auth` | #6 | `chore/state-after-3` | Step 13 | Merged into `chore/state-after-3` after #4 had gone to `main`, so it is not on `main` |
| `chore/rescue-auth` | #7 | `main` | Merges `chore/state-after-3` (step 13 from #6) into `main`; this update | Merged |
| `phase3/regionkit-grid` | #8 | `main` | Step 18 | Merged (explain-back entry still empty) |
| `phase3/regionkit-geohash` | #9 | `main` | Step 19 | Draft PR, tag `ai-draft/regionkit-geohash`; waits for the explain-back entry |
| `phase3/regionkit-laplace` | (new) | `main` | Step 20 | Draft PR, tag `ai-draft/regionkit-laplace`; waits for the explain-back entry. Not stacked on #9; `docs/state.md` may need a merge after #9 |

## Steps

Status: done (on `main`), branch (done on a branch, not on `main`), wip, open.

| Steps | What | Status | Where |
|---|---|---|---|
| 1–7 | Phase 0: toolchain, Swift package, docs skeleton | done | `main` |
| 8–10 | Phase 1: CI workflows, iOS shell, release check | done | `main` |
| 11–12 | DTOs, field allow-lists, Fluent models and migrations | done | `main` |
| 13 | Auth: Sign in with Apple, sessions, 18+ gate, test-only sign-in | done | `main` |
| 14–16 | Authorization, profile CRUD, XCTVapor tests | open | |
| 17 | Projection WGS84 → LV95 / UTM | done | `main` |
| 18 | Km grid with per-user HMAC origin offset | done | `main` (explain-back entry missing) |
| 19 | Geohash index for released cells | branch | `phase3/regionkit-geohash` (explain-back entry missing) |
| 20 | Planar Laplace sampler, Lambert W₋₁ | branch | `phase3/regionkit-laplace` (explain-back entry missing) |
| 21–26 | Rest of RegionKit | open | |
| 27–50 | Phases 4–9 | open | |

## Checkpoints

Where an unfinished step left off, so the next session can continue it. Delete a checkpoint when
the step is done.

- **Step 19:** draft done and tagged `ai-draft/regionkit-geohash`; 146 tests and format pass
  locally. Still needed: the author's explain-back row in `docs/journal/2026-11-30.md`, then mark
  the PR ready and merge it.

- **Step 20:** draft done and tagged `ai-draft/regionkit-laplace`; 144 tests and format pass
  locally. Still needed: the author's explain-back row in `docs/journal/2026-11-30.md`, then mark
  the PR ready and merge it.

## Open decisions for the author

Things an agent must not decide alone. Ask, then record the answer in an ADR or here.

- **Liability of the 18+ gate:** decided as a self-declared birth date (ADR-0005). Whether that
  is enough legally (terms of use, App Store age rating) is for the author to confirm with the
  supervisor or FHNW legal.

## Next

1. Author: explain-back rows for steps 18, 19 and 20 (`docs/journal/2026-11-30.md`); then merge #9
   and the step 20 PR.
2. Step 21 (sticky release cache) combines steps 18 and 20: noise, then snap, keep only the cell.
   It also defines the 7-day epoch and the `TestControlPlane` seed and clock (`#if TESTING` only).
   Step 14 (authorization, `ai-draft/authz`) builds on step 13, on `main`.
3. Step 22 (cell-set query) must compare cells by position, not by index: cells of different
   grids (other user's offset, other UTM zone, LV95 vs UTM at the Swiss border) are never
   neighbours in `Cell.isNeighbour`. Use `Geohash.covering(around:radiusMetres:precision:)` for
   candidates, then filter by distance between cell centres (exposé test P2).
4. When merging a stacked PR, first check that its base is still open. If the base is already
   merged, retarget the PR to `main` before merging (#6 got stranded this way).
5. Author: the explain-back rows for steps 13 (sessions) and 18 are empty or thin although both
   are merged; worth filling before the week's journal is closed.

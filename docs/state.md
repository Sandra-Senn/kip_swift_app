# State: where the work stands

Read this file and `docs/plan.md` before you start a plan step. Together they tell a new session
what is done, what is in flight on which branch, and what comes next, without having to rediscover
it from git history.

**Last updated:** 2026-12-05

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
| `phase3/regionkit-geohash` | #9 | `main` | Step 19 | Merged (explain-back entry still empty) |
| `phase3/regionkit-laplace` | #10 | `main` | Step 20 | Merged (explain-back entry still empty) |
| `phase3/regionkit-cache` | #11 | `phase3/regionkit-laplace` | Step 21, plus `Package.swift`: RegionKit gets the `TESTING` flag | **Merged into `phase3/regionkit-laplace` one minute after #10 went to `main`, so it is not on `main`.** Rescue: #13 (`chore/rescue-step-21`) |
| `phase2/authz` | #12 | `main` | Step 14 | Merged (explain-back entry still empty) |
| `chore/rescue-step-21` | #13 | `main` | Merges step 21 into `main` | Merged |
| `phase3/regionkit-budget` | #17 | `main` | Step 23 | Draft PR, tag `ai-draft/regionkit-budget`; waits for the explain-back entry |

## Steps

Status: done (on `main`), branch (done on a branch, not on `main`), wip, open.

| Steps | What | Status | Where |
|---|---|---|---|
| 1–7 | Phase 0: toolchain, Swift package, docs skeleton | done | `main` |
| 8–10 | Phase 1: CI workflows, iOS shell, release check | done | `main` |
| 11–12 | DTOs, field allow-lists, Fluent models and migrations | done | `main` |
| 13 | Auth: Sign in with Apple, sessions, 18+ gate, test-only sign-in | done | `main` |
| 14 | Authorization middleware: membership, organiser, message review | done | `main` (explain-back entry missing) |
| 15–16 | Profile CRUD, XCTVapor tests | open | |
| 17 | Projection WGS84 → LV95 / UTM | done | `main` |
| 18 | Km grid with per-user HMAC origin offset | done | `main` (explain-back entry missing) |
| 19 | Geohash index for released cells | done | `main` (explain-back entry missing) |
| 20 | Planar Laplace sampler, Lambert W₋₁ | done | `main` (explain-back entry missing) |
| 21 | Sticky release: noise, snap, keep only the cell; 7-day epoch; `TestControlPlane` | done | `main` via #13 (explain-back entry missing) |
| 22 | Cell-set query | branch | `phase3/regionkit-query`, PR #16 (other session) |
| 23 | Query budget (30/h, 429 + Retry-After) and implausible position jumps | branch | `phase3/regionkit-budget`, PR #17 (explain-back entry missing) |
| 24–26 | Rest of RegionKit | open | |
| 27–50 | Phases 4–9 | open | |

## Checkpoints

Where an unfinished step left off, so the next session can continue it. Delete a checkpoint when
the step is done.

None.

## Open decisions for the author

Things an agent must not decide alone. Ask, then record the answer in an ADR or here.

- **Query budget (step 23), to confirm in ADR-0002:** (a) 30 queries per account per sliding hour,
  refused queries do not count, failed ones do; (b) the budget is in memory per process, so it
  resets on restart and is per instance if the backend is ever scaled out; (c) a position jump is
  implausible above 1000 km/h, measured from the previous cell centre minus the movement threshold
  (2 c); what follows a flag (keep the previous release, rate-limit, log for moderation) is not
  decided and not wired yet.
- **Liability of the 18+ gate:** decided as a self-declared birth date (ADR-0005). Whether that
  is enough legally (terms of use, App Store age rating) is for the author to confirm with the
  supervisor or FHNW legal.
- **Movement threshold (step 21):** the plan says a new draw after moving ≈ c. Only the cell is
  stored, so movement is measured from the cell centre, and noise alone puts a stationary user up
  to about 1.2 c from it. With a threshold of c, 43 of 2000 stationary test users redrew, and every
  redraw is another release an attacker can average (exposé A3). The draft uses 2 c (< 0.1 %
  redraws); a moving user then gets a new cell after about 2–3 c. Confirm or change in ADR-0002.

## Next

0. Step 23: `QueryBudgetMiddleware` is not on any route yet; step 28 puts it on discover behind
   the session guard. `PositionPlausibility` needs the previous `PositionReport` (cell and time)
   per user, which needs the same epoch/time column as `Release` (see 2.).
1. Author: explain-back rows for steps 14, 21, 22 and 23 (`docs/journal/2026-11-30.md`).
2. Step 22 (cell-set query) builds on step 21; start it once step 21 is on `main`. Storing a `Release` needs the epoch next to the cell (`users.home_cell` has
   only the cell): a migration in step 22 or 28.
3. Step 15 (profile CRUD and account deletion) builds on step 14. Profile routes act on
   `request.user` and take no user ID in the path, so there is no ID to guess. Phase 4 routes
   under `activities/:activityID/…` go behind `ActivityAccessMiddleware`.
4. Step 22 (cell-set query) must compare cells by position, not by index: cells of different
   grids (other user's offset, other UTM zone, LV95 vs UTM at the Swiss border) are never
   neighbours in `Cell.isNeighbour`. Use `Geohash.covering(around:radiusMetres:precision:)` for
   candidates, then filter by distance between cell centres (exposé test P2).
5. When merging a stacked PR, first check that its base is still open. If the base is already
   merged, retarget the PR to `main` before merging (#6 got stranded this way).
6. Author: the explain-back rows for steps 13 (sessions), 18, 19 and 20 are empty or thin
   although all are merged; worth filling before the week's journal is closed.

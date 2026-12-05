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
| `phase3/regionkit-query` | #16 | `main` | Step 22 | Draft PR, tag `ai-draft/regionkit-query`; waits for the explain-back entry |

## Steps

Status: done (on `main`), branch (done on a branch, not on `main`), wip, open.

| Steps | What | Status | Where |
|---|---|---|---|
| 1–7 | Phase 0: toolchain, Swift package, docs skeleton | done | `main` |
| 8–10 | Phase 1: CI workflows, iOS shell, release check | done | `main` |
| 11–12 | DTOs, field allow-lists, Fluent models and migrations | done | `main` |
| 13 | Auth: Sign in with Apple, sessions, 18+ gate, test-only sign-in | done | `main` |
| 14 | Authorization middleware: membership, organiser, message review | branch | `phase2/authz` (explain-back entry missing) |
| 15–16 | Profile CRUD, XCTVapor tests | open | |
| 17 | Projection WGS84 → LV95 / UTM | done | `main` |
| 18 | Km grid with per-user HMAC origin offset | done | `main` (explain-back entry missing) |
| 19 | Geohash index for released cells | done | `main` (explain-back entry missing) |
| 20 | Planar Laplace sampler, Lambert W₋₁ | done | `main` (explain-back entry missing) |
| 21 | Sticky release: noise, snap, keep only the cell; 7-day epoch; `TestControlPlane` | branch | `phase3/regionkit-laplace` via #11, not on `main` (explain-back entry missing) |
| 22 | Cell-set query: reach jitter, gap between cells, geohash candidates, stable order | branch | `phase3/regionkit-query`, PR #16 (explain-back entry missing) |
| 23–26 | Rest of RegionKit | open | |
| 27–50 | Phases 4–9 | open | |

## Checkpoints

Where an unfinished step left off, so the next session can continue it. Delete a checkpoint when
the step is done.

- **Step 21:** stranded: #11 was merged into `phase3/regionkit-laplace` after #10 had gone to
  `main`. Bring it to `main` by merging that branch (not rebasing, so `ai-draft/regionkit-cache`
  stays an ancestor), as #7 did for #6. Still needed: the author's explain-back row and the
  movement threshold decision below.
- **Step 14:** draft done and tagged `ai-draft/authz`; 157 tests and format pass locally.
  Still needed: the author's explain-back row, then mark the PR ready and merge it.

## Open decisions for the author

- **Cell-set query (step 22), to confirm in ADR-0002:** (a) a target is in the set when the *gap*
  between the two cells (closest points) is within R_eff, not the distance between centres, so
  touching cells of different grids are always found (P2); (b) η is per organiser, not per activity,
  so an organiser's several activities give no extra thresholds to compare; (c) a reach below the
  viewer's own cell edge is refused, not raised silently; (d) the index stores the geohash of the
  cell centre at precision 4.

Things an agent must not decide alone. Ask, then record the answer in an ADR or here.

- **Liability of the 18+ gate:** decided as a self-declared birth date (ADR-0005). Whether that
  is enough legally (terms of use, App Store age rating) is for the author to confirm with the
  supervisor or FHNW legal.
- **Movement threshold (step 21):** the plan says a new draw after moving ≈ c. Only the cell is
  stored, so movement is measured from the cell centre, and noise alone puts a stationary user up
  to about 1.2 c from it. With a threshold of c, 43 of 2000 stationary test users redrew, and every
  redraw is another release an attacker can average (exposé A3). The draft uses 2 c (< 0.1 %
  redraws); a moving user then gets a new cell after about 2–3 c. Confirm or change in ADR-0002.

## Next

0. Step 22 (#16): the tag `ai-draft/regionkit-query` was first pushed by mistake onto `6e176b0` (a
   `main` merge, no step 22 code) when the draft commit failed a hook; it was deleted within
   minutes and set on the real draft `6af0172`. Step 28 wires the query into discover: store the
   geohash of each activity's cell (`CellSetQuery.indexPrecision`) and the epoch next to the cell,
   look up by prefix, filter with `includes`, sort with `ordered`.
1. Author: explain-back rows for steps 14 and 21 (`docs/journal/2026-11-30.md`); merge #12 and
   #13.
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

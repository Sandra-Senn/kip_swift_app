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
| `phase3/regionkit-cache` | #11 | `phase3/regionkit-laplace` | Step 21, plus `Package.swift`: RegionKit gets the `TESTING` flag | Merged into `phase3/regionkit-laplace` one minute after #10 went to `main`; brought to `main` by #13 |
| `phase2/authz` | #12 | `main` | Step 14 | Merged (explain-back entry still empty) |
| `chore/rescue-step-21` | #13 | `main` | Merges `phase3/regionkit-laplace` (step 21 from #11) into `main` | Merged (explain-back entry still empty) |
| `phase2/profile` | #14 | `main` | Step 15; `ValidationErrorResponse` in UnhingedCore | Merged |
| `phase2/xctvapor-tests` | #15 | `main` | Step 16 | Merged |
| `phase3/regionkit-query` | #16 | `main` | Step 22 | Merged (explain-back entry still empty) |
| `phase3/regionkit-budget` | #17 | `main` | Step 23 | Merged (explain-back entry still empty) |
| `phase3/log-scrubbing` | #18 | `main` | Step 24; `Sources/Run/main.swift` bootstraps the scrubbing logger (own commit) | Draft PR, tag `ai-draft/log-scrubbing`; waits for the explain-back entry |
| `phase3/metamorphic` | #19 | `main` | Step 25; `docs/state.md` taken from #18 | Draft PR, tag `ai-draft/regionkit-metamorphic`; waits for the explain-back entry |
| `phase4/content-filter` | #20 | `main` | Step 27; `docs/state.md` taken from #19 | Draft PR, tag `ai-draft/content-filter`; waits for the explain-back entry |

## Steps

Status: done (on `main`), branch (done on a branch, not on `main`), wip, open.

| Steps | What | Status | Where |
|---|---|---|---|
| 1–7 | Phase 0: toolchain, Swift package, docs skeleton | done | `main` |
| 8–10 | Phase 1: CI workflows, iOS shell, release check | done | `main` |
| 11–12 | DTOs, field allow-lists, Fluent models and migrations | done | `main` |
| 13 | Auth: Sign in with Apple, sessions, 18+ gate, test-only sign-in | done | `main` |
| 14 | Authorization middleware: membership, organiser, message review | done | `main` (explain-back entry missing) |
| 15 | Profile save (`PUT /me/profile`), account deletion (`DELETE /me`), 422 with every field error | done | `main` |
| 16 | XCTVapor tests: 401, 403, deletion cascades | done | `main` |
| 17 | Projection WGS84 → LV95 / UTM | done | `main` |
| 18 | Km grid with per-user HMAC origin offset | done | `main` (explain-back entry missing) |
| 19 | Geohash index for released cells | done | `main` (explain-back entry missing) |
| 20 | Planar Laplace sampler, Lambert W₋₁ | done | `main` (explain-back entry missing) |
| 21 | Sticky release: noise, snap, keep only the cell; 7-day epoch; `TestControlPlane` | done | `main` via #13 (explain-back entry missing; threshold decision open) |
| 22 | Cell-set query: reach jitter, gap between cells, geohash candidates, stable order | done | `main` (explain-back entry missing) |
| 23 | Query budget (30/h, 429 + Retry-After) and implausible position jumps | done | `main` (explain-back entry missing) |
| 24 | Log scrubbing: `ScrubbingLogHandler`, test L1 (logs and database) | branch | `phase3/log-scrubbing`, PR #18 (explain-back entry missing) |
| 25 | Metamorphic tests: true distances, input order, result order, same seed, moving within the cell | branch | `phase3/metamorphic`, PR #19 (explain-back entry missing) |
| 26 | ADR-0002: c, ε, δ, epoch and budget | open | waits for the Phase 7 sweep (step 43) |
| 27 | ContentFilter: normalisation, CH/EN illegal-activity list from `config/restricted-terms/ch-en.json`, adversarial and benign sets | branch | `phase4/content-filter`, PR #20 (explain-back entry missing; not wired into the app yet) |
| 28–50 | Phases 4–9 | open | |

## Checkpoints

Where an unfinished step left off, so the next session can continue it. Delete a checkpoint when
the step is done.

None.

## Open decisions for the author

- **Cell-set query (step 22), to confirm in ADR-0002:** (a) a target is in the set when the *gap*
  between the two cells (closest points) is within R_eff, not the distance between centres, so
  touching cells of different grids are always found (P2); (b) η is per organiser, not per activity,
  so an organiser's several activities give no extra thresholds to compare; (c) a reach below the
  viewer's own cell edge is refused, not raised silently; (d) the index stores the geohash of the
  cell centre at precision 4.

Things an agent must not decide alone. Ask, then record the answer in an ADR or here.

- **ContentFilter (step 27):** (a) the shipped list is English only (CH); a German, French or
  Italian list for Swiss users is a scope decision (`Kokain` is a known miss). (b) Which lists
  apply where: the draft leaves it to the caller. Proposal: public text is checked against every
  list, chat only against the harassment list of ADR-0003 (not written yet, step 29). (c) The
  terms are the draft's choice (narcotics under BetmG, weapons under WG); check them, especially
  `cannabis*` and the weapon phrases. (d) Trade-offs to confirm: whole words only (no
  `buycocaine` unless written as a term), at most one word between the words of a term, and the
  two known false positives in `Tests/ContentFilterTests/EvaluationTests.swift`.

- **Log scrubbing (step 24):** the scrubber redacts any number with three or more decimals (about
  100 m), pairs with two or more, named values (`lat=`), degrees/minutes/seconds, LV95/UTM metres,
  WKT and EWKB. It lets through on purpose: a lone number with fewer than three decimals (about
  1 km), comma decimals (`46,948`) and geohashes. Confirm that this trade-off (fewer false
  positives in logs) is acceptable, or ask for stricter rules.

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
  Step 21 is on `main` with 2 c.
- **Revoking Sign in with Apple on account deletion (step 15):** Apple's App Review Guidelines
  (5.1.1(v)) expect an app with Sign in with Apple to revoke the user's Apple tokens when the account
  is deleted. The server keeps no Apple refresh token, so `DELETE /me` cannot revoke anything. Either
  the app sends an authorization code at deletion and the server calls Apple's revoke endpoint
  (needs a client secret signed with the team's key), or this is accepted as out of scope while
  release stays out of scope (exposé appendix D). Decide before Phase 8.
- **Evidence after a reported user deletes the account (step 15):** deletion removes the user's
  chat messages, so a harasser can erase what was reported, and a new sign-in with the same Apple ID
  starts a clean account. nDSG asks for deletion; safety (risk R2, ADR-0003 reporting) would
  keep reported messages and a hash of the Apple `sub` for a limited time. Decide with step 30
  (block and report), record in an ADR.

## Next

1. Author: explain-back rows for steps 14, 21–25 and 27 (`docs/journal/2026-11-30.md`). Steps 14,
   21, 22 and 23 were merged without them, which rule 3 does not allow; the rows for 13, 18, 19
   and 20 are empty or thin too. Then merge #18, #19 and #20. All three add lines to the same
   journal week and to this file, so expect small conflicts there.
2. Step 26 (ADR-0002) is meant to be filled in after the Phase 7 sweep; the open decisions below
   (threshold 2 c, cell-set query details) can go into it as "Proposed" earlier if you want.
   The next code step is 28 (Activities API).
3. Step 23 is on `main`, but `QueryBudgetMiddleware` is not on any route yet; step 28 puts it on discover behind
   the session guard. `PositionPlausibility` needs the previous `PositionReport` (cell and time)
   per user, which needs the same epoch/time column as `Release` (see 4.).
   Step 24: new code that handles positions must not log them anyway; the scrubber is the safety
   net. The harness (step 33) can reuse `CoordinateScrubber.containsCoordinate` for its own scans.
   Step 25: the harness (step 35) adds the A/B swap symmetry; these tests cover RegionKit alone.
4. The filter is not wired into the app yet: `ProfileController.saveProfile` still has the TODO
   for `ProfileUpdate.userTexts`, so profile names are not filtered (rule 2). Wiring it needs a
   `FieldError.Reason` for a match (UnhingedCore, without the term, so the filter cannot be probed),
   the list path as a setting in `.env.example`, and a 422 test in `ProfileTests`. Do it with
   step 28, which uses the same check for activities. The list is read from a path relative to the
   working directory; the Dockerfile (step 47) must copy `config/`.
5. Step 22 is on `main`; step 28 wires it into discover. Storing a `Release` needs the epoch next to the
   cell (`users.home_cell` has only the cell): a migration in step 28. Compare cells by
   position, not by index: cells of different grids are never neighbours in `Cell.isNeighbour`. Use
   `Geohash.covering(around:radiusMetres:precision:)` for candidates, then filter by distance
   between cell centres (exposé test P2).
6. When RegionKit's release cache is wired into the app (step 28), `DELETE /me` must also
   drop the user's in-memory state; today the app holds none.
6. Phase 4 routes under `activities/:activityID/…` go behind `ActivityAccessMiddleware`. Other
   users' `PublicProfile` (e.g. activity members) comes with them; it needs a rule for who may see
   whom, at least "blocked users are invisible" (step 30).
7. When merging a stacked PR, first check that its base is still open. If the base is already
   merged, retarget the PR to `main` before merging (#6 and #11 got stranded this way).

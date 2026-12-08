# State: where the work stands

Read this file and `docs/plan.md` before you start a plan step. Together they tell a new session
what is done, what is in flight on which branch, and what comes next, without having to rediscover
it from git history.

**Last updated:** 2026-12-06

Whoever finishes, stops or hands off a step updates this file in the same PR: the step's row in
"Steps", the "Branches and PRs" table, and "Next". Keep entries short and factual; history belongs in
git and the journal, not here.

## Branches and PRs

PRs are often stacked: check the base branch, not only whether a PR is merged. Steps 28–36 and
ADR-0002 reached `main` on 2026-12-06 in a single integration fast-forward (direct push `561159d`),
not through the per-step GitHub PRs; PRs #22–#27 are merged and #28 is closed.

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
| `phase3/log-scrubbing` | #18 | `main` | Step 24; `Sources/Run/main.swift` bootstraps the scrubbing logger (own commit) | Merged (explain-back entry still empty) |
| `phase3/metamorphic` | #19 | `main` | Step 25; `docs/state.md` taken from #18 | Merged (explain-back entry still empty) |
| `phase4/content-filter` | #20 | `main` | Step 27 | Merged (explain-back entry still empty; #21 corrects this file) |
| `chore/state-after-20` | #21 | `main` | `docs/state.md`: #20 and step 27 merged | Merged |
| `phase4/activities` | #22 | `main` | Step 28; `PositionUpdate`, `RegionRelease`, `ActivityList`, `restrictedContent` in UnhingedCore | On `main` |
| `phase4/group-chat` | #23 | `phase4/activities` | Step 29; `ChatPage` in UnhingedCore | On `main` (explain-back missing — rule 3 debt) |
| `phase4/block-report` | #24 | `phase4/group-chat` | Step 30; block/moderation DTOs in UnhingedCore | On `main` (explain-back missing — rule 3 debt) |
| `phase4/acceptance` | #25 | `phase4/block-report` | Step 31; tests only | On `main` |
| `phase5/test-control-plane` | #26 | `phase4/acceptance` | Step 32; `/_test/reset\|clock\|seed\|truth`, `TestClock`, clock+seed into the region mechanism (all `#if TESTING`) | On `main` |
| `phase5/agent-harness` | #27 | `phase5/test-control-plane` | Steps 33–35; `AgentHarness` API client, synthetic population, agents A/B + adversary seam, `docs/datasheet.md` (`Package.swift` adds async-http-client + swift-nio); reference oracle and table-driven scenario runner (P1–P4, N1–N5, V1) | On `main` (tag `ai-draft/harness-oracle`; explain-back missing — rule 3 debt) |
| `phase5/adversary` | #28 | `phase5/agent-harness` | Step 36; adversary agents A1–A4 (`Adversary.swift`: trilateration, boundary-probe, averaging, flood), `docs/evaluation/preregistration.md`, pure-solver tests | On `main`; PR #28 closed (commits landed via the integration merge); tag `ai-draft/harness-adversary`; explain-back missing — rule 3 debt |
| docs/adr-0002-proposed (local) | — | `phase5/adversary` | Step 26: ADR-0002 (`docs/adr/0002-region-mechanism-parameters.md`, Proposed) and prompt-log rows for 34–36 | On `main` |
| integration/phase5-to-main (local) | — | `main` | Merges `main` into the stack + ADR-0002, resolves `docs/state.md`, adds `docs/report/entwicklungsbericht.md` | `main` fast-forwarded to it and pushed 2026-12-06 (`561159d`), a direct push, not a GitHub PR |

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
| 24 | Log scrubbing: `ScrubbingLogHandler`, test L1 (logs and database) | done | `main` (explain-back entry missing) |
| 25 | Metamorphic tests: true distances, input order, result order, same seed, moving within the cell | done | `main` (explain-back entry missing) |
| 26 | ADR-0002: c, ε, δ, epoch and budget | done | `main` as **Proposed**; Accepted after the Phase 7 sweep (step 43) |
| 27 | ContentFilter: normalisation, CH/EN illegal-activity list from `config/restricted-terms/ch-en.json`, adversarial and benign sets | done | `main` (explain-back entry missing) |
| 28 | Activities API: `PUT /me/position` (sticky release), `POST /activities` (filter, organiser cell), discover (cell-set query), join, leave; profile text filtered | done | `main` (explain-back entry missing) |
| 29 | Group chat: poll `GET /activities/:id/messages?after=`, post (scanned, flagged not blocked), recipient review (keep/report) | done | `main` (explain-back missing — rule 3 debt) |
| 30 | Block and report: symmetric block (invisible, join/chat 403, N1), moderator `/admin` reports and removal | done | `main` (explain-back missing — rule 3 debt) |
| 31 | XCTVapor tests: N1 block, N4 filter, N5 IDOR, monotonicity | done | `main` |
| 32 | Test control plane: `/_test/reset\|clock\|seed\|truth`, `TestClock`, clock+seed into the region mechanism, ground-truth read; all `#if TESTING` | done | `main` |
| 33 | Agent harness: `AgentHarness` executable, API client, seeded synthetic population (`docs/datasheet.md`), agents A/B, adversary seam | done | `main` |
| 34 | Reference oracle: independent discovery rule, 3-valued verdict (own haversine, cell-geometry slack) | done | `main` (tag `ai-draft/harness-oracle`; explain-back missing — rule 3 debt) |
| 35 | Table-driven scenario runner: P1–P4, N1–N5, V1 against the live test backend, checked against the oracle | done | `main` (explain-back missing — rule 3 debt) |
| 36 | Adversary agents A1–A4: trilateration, boundary probing, averaging, query flood; pre-registered pass criteria (localisation error ≥ c/2); pure solvers unit-tested, live suite CI-only | done | `main` (tag `ai-draft/harness-adversary`; explain-back missing — rule 3 debt) |
| 37 | CI job: run the whole harness (scenarios + adversary suite) against a live backend + PostGIS; metamorphic symmetry (swap A/B) in the scenario runner | open | closes Phase 5 |
| 38–50 | Phases 6–9: iOS app, deployment, evaluation sweep (step 43), write-up | open | |

## Checkpoints

Where an unfinished step left off, so the next session can continue it. Delete a checkpoint when
the step is done.

None.

## Open decisions for the author

- **Cell-set query (step 22) — Proposed in ADR-0002:** (a) a target is in the set when the *gap*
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

- **Block and report (step 30):** (a) a block is symmetric in effect but one-sided in storage;
  the blocked user is never told. (b) Enforcement is organiser-centric: a blocked pair cannot
  see, join or chat in each other's activities. Two members who blocked each other but share a
  third party's activity are not yet separated in that chat (chat shows only an author id, not a
  profile); confirm this is acceptable for the MVP. (c) Moderators are set by a database flag
  (`users.is_moderator`), not through any API; there is no admin UI to grant it. (d) `report`
  (step 29) is the only moderation entry; reporting a user or an activity directly is not built.
  (e) Removal is hard delete (message or whole activity); no soft-delete or audit trail, which
  ties into the evidence-after-deletion decision below.

- **Group chat (step 29):** (a) the poll cursor `after` is the id of the client's last message,
  not a timestamp, because `.iso8601` drops sub-second precision and would drop or repeat
  messages within a second. (b) Chat is scanned by the one default list (illegal activity), not
  a separate harassment list; ADR-0003 names a harassment list, which is a config/scope
  decision together with step 27(b). (c) A flagged message is still delivered and shown to
  recipients; "report" only records a decision until the removal endpoint (step 30). (d) A
  recipient may change keep↔report; the latest decision stands.

- **Activities API (step 28):** (a) join succeeds only for an activity discoverable at R_max
  (100 km); unknown, past and out-of-reach all give the same 403, so join is not an oracle.
  Confirm this is the intended rule. (b) `POST /activities` stores the organiser's *current*
  released cell as the activity's region; a cell from an old epoch gives 409 (send a position
  first). (c) Cell edge c is fixed at c_min = 5 km (recorded in ADR-0002, Proposed); letting a user pick a
  larger cell is a later extension. (d) Which term lists apply where (see step 27) is still open; the app checks public
  text against the one default list for now.

- **Test control plane (step 32):** (a) it is test infrastructure, not a security-critical module
  in the sense of rule 3 (it ships in no release build), so it carries no `ai-draft/*` tag and
  needs no explain-back entry; the production seam it drives (the `TestControlPlane` protocol in
  `StickyRelease`) already came with step 21. Confirm this classification. (b) `/_test/reset`
  deletes every account and cascades; it does not drop the schema, so a test schema is still cleaned
  up by `withTestApp`. (c) `/_test/truth/users/:id` returns the stored cell and epoch only; it never
  reveals a coordinate, so it does not widen rule 4. (d) `TestClock` uses a non-cryptographic seeded
  PRNG (SplitMix64) for reproducible noise; it is test-only and must never reach production.
- **Agent harness (step 33):** (a) rule 3 lists "harness scenarios" as security-critical. Proposal,
  consistent with step 32: the client, population generator and agent plumbing in step 33 are test
  infrastructure (no `ai-draft/*` tag, no explain-back), while the reference oracle (34), the
  scenario table (35) and the adversary attacks (36) — the logic that decides whether a privacy or
  safety property holds — are the security-critical parts that get the tag and explain-back. Confirm
  this split; step 33 is untagged pending it. (b) `Package.swift` now names async-http-client and
  swift-nio directly for the harness's HTTP client (both were already in the graph via Vapor); no
  other target changed. (c) The synthetic population draws positions uniformly over a Swiss bounding
  box (not the border) and birth dates in an absolute 1950–2004 window, so it is fully reproducible
  from a seed and does not drift with the calendar; density-sensitive scenarios (e.g. k-anonymity)
  must place agents deliberately rather than rely on the uniform draw (`docs/datasheet.md`).
- **Query budget and position plausibility (step 23) — Proposed in ADR-0002:** 30 queries per account
  per sliding hour, refused queries do not count, failed ones do; the budget is in memory per process,
  so it resets on restart and is per instance if the backend is ever scaled out (a shared/persistent
  store is recorded as a pre-requisite for any multi-instance deploy, not built now). A position jump
  above 1000 km/h — measured from the previous cell centre minus the movement threshold (2 c) — is
  implausible; the proposed response (keep the previous release, rate-limit, log a privacy-safe
  moderation event, never auto-lock on one update) is in ADR-0002 but **not yet wired** into
  `PUT /me/position` (no column stores the previous report yet).
- **Liability of the 18+ gate:** decided as a self-declared birth date (ADR-0005). Whether that
  is enough legally (terms of use, App Store age rating) is for the author to confirm with the
  supervisor or FHNW legal.
- **Movement threshold (step 21) — Proposed in ADR-0002 (2 c):** the plan says a new draw after moving ≈ c. Only the cell is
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
  
## Explain-back and ownership status

The Explain-back documentation is intended to demonstrate my own
understanding of the security-relevant modules. An entry is considered
complete only after I have reviewed it, can explain the implementation
without relying on AI, and have checked its description against the code
and tests.

| Module | Journal entry | Personal review | Status |
|---|---|---|---|
| RegionKit Grid | added | complete | complete |
| Geohash | added | complete | complete |
| Planar Laplace | added | complete | complete |
| Sticky Release | added | complete | complete |
| Authorization | added | complete | complete |
| Cell-set Query | pending | pending | open |
| Query Budget | pending | pending | open |
| Log Scrubbing | pending | pending | open |
| Metamorphic Tests | pending | pending | open |
| ContentFilter | pending | pending | open |
| Activities | pending | pending | open |
| Group Chat | pending | pending | open |
| Block/Report | pending | pending | open |
| Reference Oracle | pending | pending | open |
| Scenario Runner | pending | pending | open |
| Adversary Agents | pending | pending | open |

Entries written retrospectively are identified as retrospective.
Remaining gaps are documented explicitly. They are not treated as completed merely because an implementation or test exists.


## Next

1. **Rule 3 debt, now on `main`.** Steps 29, 30, 34, 35 and 36 were pushed to `main` on 2026-12-06
   **without the author's explain-back entries**, which rule 3 does not allow; the earlier rows for
   14, 18–25 and 27 are also empty or thin. Write them retroactively in `docs/journal/`. They are
   also the evidence for the report's §4 (Verständnis und Ownership, 25 %), so this is the
   highest-value remaining task.
2. **Step 37 closes Phase 5:** a CI job that runs the whole harness (scenario runner + `AdversarySuite`)
   against a live backend + PostGIS, plus metamorphic symmetry (swap A/B) in the scenario runner. The
   pure solvers (`Trilateration.estimate`, `BoundaryProbe.threshold`) are unit-tested in
   `Tests/AgentHarnessTests/AdversaryTests.swift`; the live suite needs the test control plane and
   PostGIS. Pass criteria are in `docs/evaluation/preregistration.md` (localisation error ≥ c/2 = 2 500 m).
3. **ADR-0002** is on `main` as **Proposed**. The Phase 7 sweep (step 43) finalises ε and δ and flips
   it to Accepted; the author still confirms the Proposed values. ContentFilter (step 27), log
   scrubbing (step 24), Apple-token revocation and evidence-after-deletion stay out of ADR-0002 (the
   last two blocked on FHNW legal / pre-release).
4. `PositionPlausibility` (step 23) is still not wired into `PUT /me/position`; no column stores the
   previous report yet.
5. Member-to-member blocking inside a third party's activity is not enforced (step 30 decision b);
   decide if Phase 5 scenarios need it.
6. **Phases 6–9 (steps 38–50) still open:** the iOS app is an empty shell, deployment (Phase 8) is not
   started, and the exposé MVP "runs on a physical iPhone" is not reached. The development report
   (`docs/report/entwicklungsbericht.md`) is a stripped skeleton awaiting prose.
7. When merging a stacked PR, first check that its base is still open. If the base is already
   merged, retarget the PR to `main` before merging (#6 and #11 got stranded this way).

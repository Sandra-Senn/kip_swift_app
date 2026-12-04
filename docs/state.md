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
| `phase2/db-models` | #2 | `phase2/core-dtos` | Step 12 | Merged (via #1); local commit `97fb339` (journal 2026-11-30, explain-back table) never pushed |
| `chore/repo-guardrails` | #3 | `main` | `AGENTS.md`, PR template, format check, Dependabot | Open; based on the old `main` (`25a9747`) |
| `chore/agent-handoff` | – | `chore/repo-guardrails` | This file, source-of-truth map, agent docs path check | Committed, not pushed |
| `phase3/regionkit-projection` | – | `main` | Step 17 | Rebased onto current `main` (`c02cf9e`), not pushed; tag `ai-draft/regionkit-projection` is local only |

## Steps

Status: done (on `main`), branch (done on a branch, not on `main`), wip, open.

| Steps | What | Status | Where |
|---|---|---|---|
| 1–7 | Phase 0: toolchain, Swift package, docs skeleton | done | `main` |
| 8–10 | Phase 1: CI workflows, iOS shell, release check | done | `main` |
| 11–12 | DTOs, field allow-lists, Fluent models and migrations | done | `main` |
| 13–16 | Auth, authorization, profile CRUD, XCTVapor tests | open | |
| 17 | Projection WGS84 → LV95 / UTM | branch | `phase3/regionkit-projection` (explain-back entry missing) |
| 18–26 | Rest of RegionKit | open | |
| 27–50 | Phases 4–9 | open | |

## Checkpoints

Where an unfinished step left off, so the next session can continue it. Delete a checkpoint when
the step is done.

- **Step 17:** code and round-trip tests done; the branch is rebased onto the current `main`
  (`c02cf9e`). The tag `ai-draft/regionkit-projection` stays on the unchanged pre-rebase draft
  (`78477cd`) and must not be moved. The branch is still checked out in a stale worktree from
  another session: run `git worktree prune` before checking it out. Still needed: explain-back
  entry in `docs/journal/` (ADR-0001), push branch and tag, open the PR.
- **Journal 2026-11-30:** local commit `97fb339` on `phase2/db-models` adds 17 lines (test
  failures, explain-back table) to the week's journal. It is on no remote branch and not on
  `main`; cherry-pick it onto a branch off `main` and open a PR.

## Open decisions for the author

Things an agent must not decide alone. Ask, then record the answer in an ADR or here.

- None right now.

## Next

1. Push this branch and open its PR, stacked on #3.
2. Rescue the journal commit `97fb339` (checkpoint above).
3. Finish step 17 (checkpoint above): explain-back entry, push branch and tag, open the PR.
4. Step 13 (auth) and step 18 (km grid) can then run in parallel.

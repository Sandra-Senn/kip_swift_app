# AGENTS.md

Guide for AI coding agents (Claude Code, Codex, …) working on Unhinged, a privacy-first iOS app
with a Vapor + PostgreSQL/PostGIS backend. The exposé is in `docs/02_Unhinged_Expose.pdf`, and the
step-by-step plan in `docs/plan.md`.

## Start and end of a session

1. Read `docs/state.md`: which steps are done, which branch holds what, open checkpoints and
   decisions that belong to the author.
2. Run `git fetch` and `gh pr list --state all`: other sessions may already have done the step, and
   PRs are often stacked on each other instead of targeting `main`.
3. A step touches only the files that belong to it: its module in `Sources/` and `Tests/`, plus the
   docs it names. If you need to change something outside that, such as another module, a CI
   workflow or a rule in this file, say so and do it in a separate commit, never silently.
4. Before you stop, update `docs/state.md` in the same PR: the step's status, the branch table, a
   checkpoint if the step is unfinished, and "Next". Questions only the author can answer go under
   "Open decisions" instead of being guessed.

Every path written in backticks in this file and in `docs/state.md` must exist.
`scripts/check-agent-docs.sh` checks this (CI job `agent-docs` in `.github/workflows/linux.yml`), so when
you move or rename a file, update the references.

## Rules that must never be broken

Each rule names the check that enforces it. Do not weaken, skip or work around a check to make a
build pass. If a check is wrong, fix the check in its own commit and say why.

### 1. No test-only code in release builds
Test-only code (test control plane `/_test/...`, `TestControlPlane`, `TestAuthProvider`, injectable
seed and clock) lives only inside `#if TESTING`. `Package.swift` defines `TESTING` for debug builds
only.
- **Check:** `scripts/check-release-no-test-plane.sh` searches the release binary for test-only
  markers. CI job `release-has-no-test-plane` in `.github/workflows/linux.yml`.
- Do not use the markers (`_test/`, `"_test"`, `TestControlPlane`, `TestAuthProvider`) in
  production strings, such as error messages. They cause false positives (journal, week of
  2026-11-30).

### 2. Chat messages are scanned, never blocked; recipients decide on flags (ADR-0003)
Profile and activity text is refused when the restricted-term filter matches. Chat messages are
scanned too, but a match only flags the message:
- The author never sees the flag.
- Each recipient decides "report" or "keep" for themselves.
- Nobody sees another member's decision or who reported.
- **Checks:** `UnhingedCoreTests`: `ValidationTests.testPublicTextIsRejectedButChatIsOnlyFlagged`,
  `ValidationTests.testEveryStringInARequestIsListedForTheFilter`, `ChatFlagTests`. `AppTests`:
  `ModelTests.testFlagIsShownToRecipientsButNotToTheAuthor`.
- Every new user-written string in a request must be listed in `userTexts` (`ContainsUserText`),
  or the test above fails.

### 3. AI scope and ownership (ADR-0001)
AI may draft every module, including the security-critical ones: region mechanism, auth and
authorization, restricted-term filter, harness scenarios. For each of these modules:
- Tag the unchanged first draft `git tag ai-draft/<module>` **before** anyone edits it. The tag is
  needed for the H1/H4 comparison, so never move or delete it.
- An AI-drafted security-critical module is merged only after the author has written an
  explain-back entry in the journal (`docs/journal/`).
- **Check:** none is automatic. The PR template asks for the `ai-draft/*` tag and the explain-back
  entry, and the reviewer checks both before merging. List the tags with
  `git tag -l 'ai-draft/*'`.

### 4. No user positions in responses or the database
Users are only ever shown as a released region cell (Appendix G). The only coordinates the app
stores or returns are the public meeting-point pins of activities.
- **Checks:** `FieldAllowListTests` (every response type declares its JSON fields, and coordinates
  are allowed only in `meetingPoint.latitude/longitude`). `SchemaTests.testOnlyMeetingPointsStoreCoordinates`
  fails on any other coordinate-like or spatial column.

## Where the truth lives

Change the source, not a copy of it. If two places disagree, the source wins and the copy is a bug.

| What | Source | Checked by |
|---|---|---|
| Requirements, privacy properties, appendices | `docs/02_Unhinged_Expose.pdf` | Review |
| Plan steps and their order | `docs/plan.md` | Review |
| Progress, branches, handoffs | `docs/state.md` | `scripts/check-agent-docs.sh` (paths) |
| Decisions and their reasons | `docs/adr/` | Review |
| Risks R1–R17 | `docs/risk-register.md` | Review |
| Shared types between app, backend and harness | `Sources/UnhingedCore/` | `swift build`, `ios.yml` |
| Database schema | Fluent migrations in `Sources/App/` | `SchemaTests` (rule 4) |
| Test-only code | `#if TESTING` blocks; flag set in `Package.swift` | Rule 1 |
| Evaluation data for H1–H4 | `docs/evaluation/` | Review |

## Conventions

- **Commits:** an AI-assisted commit ends with the trailer `AI-Assisted: yes`, then the
  `Co-Authored-By` line.
- **Tags:** AI first drafts of security-critical modules are tagged `ai-draft/<module>` (e.g.
  `ai-draft/auth`, `ai-draft/regionkit-grid`), see rule 3.
- **Docs:** decisions go in `docs/adr/` (`NNNN-short-title.md`), weekly notes in `docs/journal/`,
  and important AI dialogues in `docs/prompts/README.md`.
- **PRs:** fill in `.github/PULL_REQUEST_TEMPLATE.md`.
- **Secrets:** never commit `.env`. New settings go into `.env.example` with an empty value.

## Verify before you commit

```bash
docker compose up -d          # PostGIS for the backend tests (needs .env, see .env.example)
swift build --build-tests
swift test --parallel
swift format lint --strict --recursive Package.swift Sources Tests ios
scripts/check-agent-docs.sh

# Release check (slow, ~7.5 min; CI runs it on every PR):
swift build -c release --product Run
scripts/check-release-no-test-plane.sh "$(swift build -c release --show-bin-path)/Run"
```

The iOS app builds and is tested only on CI (`ios.yml`, macOS runner, smallest and largest iPhone
simulator). There is no Mac for most of the project.

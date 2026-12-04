# Plan: Vibecoding "Unhinged" (KIP Mini-Challenge)

## Context
`docs/02_Unhinged_Expose.pdf` describes Unhinged: a privacy-first iOS app (SwiftUI, MapKit, Sign in with Apple) with a Vapor + PostgreSQL/PostGIS backend. Its main technical work is the "cloaked reach" region mechanism (Appendix G), and it is tested by scripted agent users (Appendix H). The repo is currently an empty Python/uv scaffold. Most work happens on this Ubuntu VM, which has no Swift, Xcode or Docker. A Mac may only be available at the end.

Decisions you made:
- **Swift everywhere, as in the exposé.** The Python scaffold is replaced.
- **AI drafts everything it can.** That includes security-critical modules. You review each one and explain it back before merging.
- **Linux first.** Everything except the iOS app is built and tested on Linux. The iOS app is written now, compiled and tested on GitHub Actions macOS runners, and checked on a Mac or iPhone at the end.

**What this means for the hypotheses:** H1 and H4 compare AI first drafts with your own versions. So every AI first draft of a critical module (region, auth/authorization, term filter, harness scenarios) gets a git tag (`ai-draft/<module>`) before anyone edits it. You then write or revise your own version and compare the two. This changes the exposé's ownership rule, so it goes into Appendix E as a deviation and into ADR-0001.

## Target repo layout
```
Package.swift                 # SwiftPM root (Linux + macOS)
Sources/
  UnhingedCore/               # shared DTOs, IDs, validation, used by app, backend and harness
  RegionKit/                  # km grid, projection, geohash, planar Laplace, HMAC shift, sticky cache, cell-set query
  ContentFilter/              # text normalisation and restricted-term matcher
  App/                        # Vapor backend (routes, Fluent models, migrations, middleware)
  Run/                        # backend executable
  AgentHarness/               # executable: agents A, B, adversary A1–A4, scenario runner, oracle
Tests/  RegionKitTests  ContentFilterTests  AppTests  AgentHarnessTests
ios/   project.yml (XcodeGen)  Unhinged/ (SwiftUI)  UnhingedUITests/
deploy/  docker-compose.yml  Dockerfile  Caddyfile  hardening.md
docs/  adr/  journal/  evaluation/  prompts/  risk-register.md  literature.md  datasheet.md
.github/workflows/  linux.yml  ios.yml  gitleaks.yml
```

---

## Phase 0: Toolchain and repo reset (SW4)
1. **Install Swift on Ubuntu** with `swiftly` (Swift 6.x). Check with `swift --version`. If swiftly does not support this Ubuntu release yet, use the official Swift Docker image instead.
2. **Install Docker and Compose**, then run `postgis/postgis` as the local database. CI uses the same image as a service.
3. **Remove the Python scaffold:** `pyproject.toml`, `uv.lock`, `.python-version`, `src/`, `tests/`, and the ruff hooks in `.pre-commit-config.yaml`. Update `.vscode/settings.json` for the Swift extension.
4. **Create `Package.swift`** with the targets above. Dependencies: `vapor`, `fluent`, `fluent-postgres-driver`, `jwt` (for Apple token verification), `swift-crypto` (HMAC). Add an empty test for each target. Check that `swift build && swift test` passes.
5. **Set up repo hygiene:** a `.gitignore` for Swift and Xcode, pre-commit hooks for `swift-format` and `gitleaks`, and `.env.example`. Agree a commit convention: AI-assisted commits get the trailer `AI-Assisted: yes`.
6. **Process docs skeleton:** `docs/journal/SW04.md`, `docs/adr/0001-ai-scope-and-ownership.md`, `docs/risk-register.md` (R1–R17 copied from Appendix F), `docs/literature.md`, `docs/prompts/README.md` (prompt log format: date, model and version, task, flagged yes/no), `docs/evaluation/` with CSV templates for H1–H4.
7. **Make the first commit** on `main` and push to GitHub.

## Phase 1: CI baseline (SW4)
8. **`linux.yml`:** runs `swift build` and `swift test` on Ubuntu, with a PostGIS service container.
9. **`ios.yml`:** on a macOS runner, runs XcodeGen and `xcodebuild test` against the smallest and largest simulators. It starts as an empty app shell, so you know early that iOS compiles without a Mac.
10. **`gitleaks.yml`**, plus a "release build has no test control plane" check (step 21).

## Phase 2: Thin vertical slice, auth → profile → API (SW4–5)
11. **UnhingedCore:** DTOs for User, Profile (activities, experience level, home region, self-declared countries), Activity, ChatMessage. Field allow-lists come first, which covers V1.
12. **Fluent models and migrations** (PostGIS extension on). Stored data excludes raw coordinates; only cell IDs are stored.
13. **Auth (AI draft, tagged `ai-draft/auth`):** the Sign in with Apple identity token is verified with `jwt`'s Apple JWKS. The server issues its own session token. 18+ gate at sign-up. For local, CI and agent runs there is a test-only auth provider behind a `TESTING` compile flag.
14. **Authorization middleware (AI draft, tagged `ai-draft/authz`):** ownership and membership checks, so only members can read a chat (IDOR, N5).
15. **Profile CRUD and account deletion,** which cascades to activities, memberships and messages (nDSG).
16. **XCTVapor tests:** 401 without a token, 403 on someone else's resource, and deletion cascades. TDD: write the tests first, then the implementation.

## Phase 3: Region mechanism, RegionKit (SW5–8, about one third of the time)
All steps use TDD with seeded RNG. Tag the AI first draft of every sub-module before you revise it (H4).
17. **Projection:** WGS84 → LV95 (Swiss) and UTM (elsewhere), with round-trip tests.
18. **Km grid:** cells with edge c ≥ c_min = 5 km. The per-user origin offset comes from HMAC(K, userId‖epoch). Add property tests for neighbour symmetry, border cases and pole/antimeridian cases.
19. **Geohash index:** used only for lookup and neighbours, never for release.
20. **Planar Laplace sampler:** uniform θ, and r = −(1/ε)(W₋₁((p−1)/e)+1). Lambert W₋₁ uses Halley iteration. Test the sampled radii against the analytical CDF (KS test), and pick ε from r₉₀ ≈ c/2.
21. **Sticky release cache:** a new draw happens only after the movement threshold (≈ c) or after the 7-day epoch. Raw positions stay in memory only. The seed and clock are injectable via a `TestControlPlane` protocol that exists only in `#if TESTING`.
22. **Cell-set query:** R ∈ [c_min, 100 km], R_eff = R·(1+η), with η ∈ [−δ, δ] from HMAC(K, viewer‖target‖epoch). Order is stable and pseudo-random, and responses contain no distances.
23. **Query budget:** about 30 region queries per account per hour, returning 429. Also flag implausible position jumps.
24. **Log scrubbing:** a custom Vapor logger that drops lat/lon. Test L1 scans logs and the DB for coordinates.
25. **Metamorphic tests:** the result does not depend on the true distance ordering; the same seed gives the same region; moving within a cell does not change the result.
26. **ADR-0002:** the c, ε, δ, epoch and budget parameters. Fill it in after the evaluation in Phase 7.

## Phase 4: Activities, chat, safety (SW6–7)
27. **ContentFilter (AI draft, tagged):** NFKC normalisation, case folding, confusables and leetspeak mapping, and an EN restricted-term list loaded from config (jurisdiction-specific). It has an adversarial set and a benign set and reports both error types.
28. **Activities API:** create (the organiser pins the meeting point; the filter returns 422 on a violation), discover (cell-set query), join, leave. Leaving revokes chat access immediately.
29. **Group chat:** polling endpoint (`GET /activities/:id/messages?after=`), members only. WebSocket stays a stretch goal.
30. **Block and report:** blocked users are invisible to each other and cannot join. A report creates a moderation entry, with an admin remove endpoint.
31. **XCTVapor tests** for N1, N4 and N5, P3, and monotonicity (adding a block never adds visibility).

## Phase 5: Agent-based test harness (SW6–8)
32. **Test control plane routes** (`/_test/reset`, `/seed`, `/clock`, `/truth`), only in `#if TESTING`.
33. **AgentHarness executable:** an API client and agents A, B and the adversary, with a synthetic population generator that uses a fixed seed and a datasheet in `docs/datasheet.md`.
34. **Reference oracle:** an independent, simple implementation of the discovery rule.
35. **Table-driven scenarios** P1–P4, N1–N5, V1, plus metamorphic symmetry (swap A and B).
36. **Adversary agents:** A1 trilateration (pass if median error ≥ c/2), A2 boundary probing, A3 averaging (1,000 requests give 1 cell), A4 flood (429). Pass criteria are written into `docs/evaluation/preregistration.md` before the first run.
37. **CI job:** start the backend and PostGIS, run the harness, and fail on any red scenario. Follow the failure protocol from Appendix H, logging to the journal.

## Phase 6: iOS app (SW7–10; compiled on CI, checked on a Mac at the end)
38. **XcodeGen `project.yml`.** The app depends on the local `UnhingedCore` package.
39. **Screens:** Sign in with Apple, profile editor, map (MapKit) showing cell polygons and activity pins, reach slider (5–100 km), create activity (pin a place, with public-place guidance), activity detail with join/leave, group chat (polling), block/report, settings with privacy notice and delete account.
40. **Location:** event-driven only (app open or significant change). It is sent to the server and never stored on the device beyond the request.
41. **Adaptive layouts:** Dynamic Type and Dark Mode. Add XCUITest smoke tests for the key paths A and B use. Use a mock backend mode so CI does not need the server.
42. **On the Mac or iPhone at the end:** Sign in with Apple needs a paid Apple Developer account and a real device check. Mark this as user-only.

## Phase 7: Evaluation and hardening (SW8–10)
43. **Privacy–utility sweep:** run the harness over a grid of c, ε and δ. Output CSV to `docs/evaluation/`, covering localisation error and the share of nearby activities still found. Finalise ADR-0002.
44. **Mutation testing:** Muter runs on the macOS CI job. If it does not support SPM there, use a small hand-written mutation script for RegionKit and ContentFilter.
45. **Security review:** an OWASP MASVS-L1 and API Top 10 checklist in `docs/security-checklist.md`. Use `/security-review` on each branch.
46. **H1–H4 data:** compare `ai-draft/*` tags with the final code (checklist findings, warnings, test pass rate, defects). Fill the predict-then-run log for H2.

## Phase 8: Deployment (SW9–10, needs your provider account)
47. **Dockerfile** (multi-stage Swift build) and `docker-compose.yml` (app, PostGIS, Caddy for TLS).
48. **`deploy/hardening.md`:** SSH keys only, ufw, unattended upgrades, fail2ban, no logging of request bodies, secrets from env. Use a Swiss VM (e.g. Infomaniak or Exoscale). You run the provisioning yourself.

## Phase 9: Wrap-up (SW11)
49. **README:** setup from scratch on Linux, how to run the harness, how CI works.
50. **Definition-of-done check** against Appendix C. Export prompts and finish the report.

---

## How each step is done
For each numbered step: AI generates the code and tests. You run `swift build && swift test` (or CI). For critical modules, you do the explain-back and tag the draft. The step ends with an AI-labelled commit and a short journal line. Stretch goals come only after the MVP definition of done.

## Verification
- `swift test` is green on Linux, and the `linux.yml`, `ios.yml` and `gitleaks.yml` workflows are green.
- The harness run reports all of P1–P4, N1–N5, V1 and A1–A4 as passing against the pre-registered criteria.
- The L1 log/DB scan finds no coordinates. The release build contains no `/_test` routes.
- At the end, on the Mac: the app runs on a simulator and on an iPhone, including Sign in with Apple.

## Risks and open points
- Without a Mac, iOS is debugged only through CI logs. Keep UI logic thin and testable in `UnhingedCore`.
- macOS CI minutes are limited on private repos. Run `ios.yml` only on PRs or on manual trigger.
- Sign in with Apple and TestFlight need a paid Apple Developer account.

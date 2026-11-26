# Risk register

From exposé Appendix F. L = likelihood, I = impact (L/M/H). Reviewed weekly.

| ID | Risk | L | I | Mitigation / trigger | Last review | Status |
|---|---|---|---|---|---|---|
| R1 | Swift learning curve causes delay | H | M | Time-boxed spikes; reduced MVP; cut stretch goals from the bottom | 2026-11-26 | open |
| R2 | Location leak or stalking enabled | M | H | Randomised server-side region on km grid (floor 5 km), slider on regions only, positions never persisted or logged, no live location, rate limits, block/report, API tests assert no exact coordinates | 2026-11-26 | open |
| R3 | Broken authorization (IDOR) exposes data or group chats | M | H | Server-side checks, TDD, membership tests, MASVS/OWASP API review, abuse-case tests | 2026-11-26 | open |
| R4 | AI hallucinated or deprecated APIs, insecure code | H | M | Compile and test every block; static analysis; explain-back rule | 2026-11-26 | open |
| R5 | Over-reliance on AI, loss of ownership | M | H | Explain-back; weekly ownership self-assessment. **Raised by ADR-0001** (AI drafts critical modules) | 2026-11-26 | open |
| R6 | Non-compliance with nDSG / app store rules | M | H | Legal checklist, minimisation, no real data, privacy notice, deletion feature | 2026-11-26 | open |
| R7 | Harm from risky activities, liability | L | H | Broker-only role, safety guidelines, disclaimers | 2026-11-26 | open |
| R8 | Scope creep | M | M | Fixed MVP of seven items; stretch only after MVP DoD | 2026-11-26 | open |
| R9 | Infrastructure issues (VM, secrets, Apple account/TestFlight) | M | M | Hardening checklist, IaC, gitleaks, fallback to local backend | 2026-11-26 | open |
| R10 | Device/OS fragmentation, accessibility gaps | M | M | Adaptive layouts, multi-simulator tests, documented target | 2026-11-26 | open |
| R11 | Bias or exclusion in matching (stretch 1 only) | L | M | Transparent scoring, basic audit, no sensitive attributes | 2026-11-26 | open |
| R12 | Platform misused for illegal activities | M | H | Server-side filter with normalisation, report/removal, ToS, adversarial test set | 2026-11-26 | open |
| R13 | Meeting point abused (private address, lure) | M | H | In-app public-place guidance, report/block, organiser can't see positions | 2026-11-26 | open |
| R14 | Region mechanism flawed or raw position leaks | M | H | Property-based and seeded tests, sticky releases, log-scrubbing test, security review before merge | 2026-11-26 | open |
| R15 | Region work package overruns | M | M | Time-boxed sub-steps; fallback: uniform offset + per-user shifted grid if Laplace sampler not done by SW8 | 2026-11-26 | open |
| R16 | Test mechanism gives false confidence | M | M | Metamorphic relations, fixed seeds, mutation testing, pre-registered criteria | 2026-11-26 | open |
| R17 | Slider or filter abused as location oracle | M | H | Cell-set queries with R ≥ c, per-user shifted grid, randomised radius, query budgets, adversary agent in CI | 2026-11-26 | open |
| R18 | No Mac until late: iOS bugs found late | H | M | iOS CI on macOS runners from Phase 1; keep logic in UnhingedCore (testable on Linux); mock backend mode | 2026-11-26 | **new** |

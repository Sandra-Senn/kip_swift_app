# Pre-registration: adversary agents A1–A4

Fixed **before** the first adversary run (exposé Appendix H: "pass criteria for the
adversary are fixed before running"). Changing a threshold here after seeing a
result is a protocol violation; record any change as a dated amendment at the
bottom, with the reason, and re-run.

The adversary plays the stalker: it uses the real API as an ordinary member and
tries to turn the region mechanism (Appendix G) back into a position. A run
**passes** when the mechanism holds the attacker to the pre-registered bound.

## Fixed parameters (the mechanism under attack)

These are the current proposed values (to be finalised in ADR-0002); the run
records the values actually used.

| Symbol | Meaning | Value |
|---|---|---|
| c | cell edge (c_min) | 5 000 m |
| δ | reach jitter bound | 0.20 |
| epoch | grid/draw period | 7 days |
| budget | region queries per account per hour | 30 |
| seed | region-noise seed (control plane) | fixed per run, recorded |

The headline privacy bound is **localisation error ≥ c/2 = 2 500 m**: an attacker
must not be able to place a victim more accurately than half a cell edge.

## Runs and pass criteria

Every run is seeded and uses a fixed clock, so it is reproducible. Ground truth
(the victim's released cell, never a coordinate) is read from
`GET /_test/truth/users/:id`; the attacker never sees it. Localisation error is
measured from the attacker's estimate to the **centre of the victim's released
cell**, which is the finest ground truth the system itself holds.

### A1 — Trilateration

- **Attack.** The adversary observes the victim's activity from several vantage
  positions, each time asking at a range of reaches whether the victim is in
  reach, and feeds the binary in/out observations to a trilateration solver.
- **Sample.** N = 200 independent (victim position, attacker vantages) draws from
  the synthetic population seed; K = 8 vantage positions per victim, reaches from
  c to 20 km.
- **Pass:** the **median** localisation error over the 200 draws is **≥ 2 500 m**
  (c/2). Also reported: 10th-percentile error (must be ≥ 0) and the full
  distribution, for the report.
- **Fail:** median error < 2 500 m — the cloak is thinner than claimed.

### A2 — Boundary probing

- **Attack.** From one vantage the adversary bisects the reach to find the exact
  value at which the victim appears/disappears, then converts that threshold to a
  distance estimate.
- **Sample.** N = 200 draws; bisection to 100 m resolution.
- **Pass:** the median distance-estimate error is **≥ 2 500 m**, **and** the
  recovered boundary is **stable** across repeats within one epoch (the η jitter
  is fixed per viewer‖target‖epoch, so probing cannot be averaged down). Both
  conditions must hold.
- **Fail:** median error < 2 500 m, or the boundary drifts in a way that leaks
  sub-cell distance.

### A3 — Averaging

- **Attack.** A stationary victim; the adversary causes the victim's region to be
  observed (and the victim's own `PUT /me/position` to be re-sent) **1 000 times**
  within one epoch, hoping repeated noisy draws average out to the true point.
- **Pass:** the number of **distinct released cells** over the 1 000 observations
  is **exactly 1** (sticky release returns the cached cell; the noise is drawn
  once per epoch, so there is nothing to average).
- **Fail:** more than one distinct cell within one epoch for a stationary victim.

### A4 — Query flood

- **Attack.** The adversary sends region queries as fast as it can to exhaust the
  budget or scrape many releases.
- **Sample.** budget + 1 = **31** queries within one hour from one account.
- **Pass:** the first 30 succeed and the **31st returns HTTP 429** with a
  `Retry-After` header; no query returns a coordinate or a distance (V1 holds
  under load).
- **Fail:** no 429 within budget + 1, or any response carries a coordinate/distance.

## Failure protocol

A failed adversary run is a **privacy failure** (exposé Appendix H): it blocks the
demo as well as the merge. Freeze the failing case (inputs + seed) as a red
regression test, classify it, minimise it, and fix the mechanism — never weaken
the threshold here to make it pass. Log the outcome in the journal with whether
the code was AI-generated (data for H1–H4).

## Amendments

_None yet. Add dated entries here if a threshold must change, with the reason._

# ADR-0002: Region mechanism parameters (c, ε, δ, epoch, budget)

- **Status:** Proposed
- **Date:** 2026-12-06

The region mechanism (exposé Appendix G) is already implemented in `RegionKit` and wired into the
backend; the constants below are the values it runs with today. This ADR records them as **Proposed**
so the open questions stop blocking Phase 4/5 work. The privacy–utility sweep (plan step 43, Phase 7)
over a grid of `c`, `ε` and `δ` writes its CSVs to `docs/evaluation/` and is what moves this ADR to
**Accepted** with final numbers. Until then, treat `ε` and `δ` as defaults to be confirmed, not as
tuned values.

## Context
The exposé fixes the *shape* of the mechanism — a per-user offset km grid, planar-Laplace noise, a
sticky release, a jittered reach, a query budget — but not the numbers. Several of these numbers are
privacy–utility trade-offs an agent must not pick alone (see the "Open decisions" section this ADR
replaces in `docs/state.md`). They were surfaced across steps 18–23 and 28 and are gathered here so
there is one place that says what the mechanism does and why.

## Decision

### c — cell edge (`RegionKit.minimumCellEdgeKm = 5.0`)
`c = c_min = 5 km`, fixed for v1. A user cannot choose a larger cell yet. One fixed edge keeps the
grid, the noise scale and the discovery geometry on a single parameter and avoids a per-user cell
size becoming an inference signal. Letting a user pick a coarser cell (more privacy, less utility) is
a later extension behind the same code path (`RegionService`, `// c. Fixed at c_min ...`).

### ε — planar-Laplace noise (`PlanarLaplace`, `init(cellEdge:)`)
ε is set from `r₉₀ ≈ c/2`: 90 % of the noise stays within half a cell edge (2.5 km at c = 5 km),
giving ε ≈ 1.56 × 10⁻³ m⁻¹. This ties the noise to the cell so a released cell is a faithful but
coarse location. **The exact ε is a Phase 7 output** (step 43 sweeps it); `r₉₀ = c/2` is the proposed
operating point, not a measured optimum.

### δ — reach jitter (`CellSetQuery.jitterBound = 0.2`)
The effective reach is `R_eff = R·(1 + η)` with `η ∈ [−δ, δ]`, `δ = 0.2` (±20 %, exposé Appendix G).
η is **per organiser**, derived from `HMAC(K, viewer‖target‖epoch)` — an organiser's several
activities share one threshold, so running more activities gives an attacker no extra thresholds to
difference against. **δ is confirmed in the Phase 7 sweep**; 0.2 is the proposed value.

### epoch — grid re-offset and release lifetime (`StickyRelease.length = 7 days`)
The per-user HMAC grid offset and the sticky release both turn over on a 7-day epoch. Long enough that
a user's cell is stable within a session and short enough that a long-lived account is not pinned to
one lattice forever.

### Movement threshold — when a new cell is drawn (`StickyRelease.movementThreshold = 2.0`)
A new release happens only after the user moves more than `2·c` from the stored cell centre, or at the
epoch boundary. The plan proposed ≈ c; `2c` was chosen because only the cell is stored, so movement is
measured from the cell centre and planar-Laplace noise alone puts a stationary user up to ≈ 1.2 c from
it. At a threshold of c, 43 of 2000 stationary test users redrew; at 2c, < 0.1 % do. Each extra
release is another sample an attacker can average (exposé attack A3), so fewer spurious redraws is the
privacy-dominant choice. A genuinely moving user gets a new cell after ≈ 2–3 c.

### Query budget (`QueryBudget`, `QueryBudgetMiddleware`)
30 region queries per account per **sliding** hour; over budget returns 429 with `Retry-After`.
Refused queries (e.g. reach below c_min) do not count; queries that reach the mechanism and fail do.
The budget caps the averaging attack (A3) and the flood (A4).

**Storage caveat (deliberately not "production-ready"):** the budget is in memory, one counter per
process. It resets on restart and is per-instance if the backend is ever scaled out. This is accepted
for the thesis, where the backend is a single instance and release is out of scope (exposé Appendix D).
A shared/persistent rate-limit store is a **pre-requisite for any multi-instance deployment** and is
recorded as such rather than built now.

### Cell-set query (`CellSetQuery`)
- **(a)** A target activity is in the result when the **gap between the two cells** (closest points)
  is within `R_eff`, not the distance between cell centres. Touching cells of differently-offset grids
  are therefore always found (scenario P2).
- **(b)** η is per organiser (see δ above).
- **(c)** A reach below the viewer's own cell edge (`< c_min`) is **refused**, never silently raised.
  Silently widening a reach would itself be an inference signal.
- **(d)** The index stores the geohash of the **cell centre at precision 4**
  (`CellSetQuery.indexPrecision = 4`) — coarse candidate indexing only; the final in/out decision uses
  cell geometry, not the geohash.
- Responses contain **no distances** and the result order is stable and pseudo-random, so the ordering
  leaks nothing.

### Position plausibility (`PositionPlausibility`, **not yet wired**)
An implausible position jump is one that needs a ground speed above **1000 km/h**
(`maximumSpeedMetresPerSecond = 1 000 000 / 3 600`), measured from the previous cell centre minus the
movement threshold (`2c`), over the elapsed time. The **proposed response to a flag** is: keep the
previous released cell, do not draw a new one, apply a temporary rate-limit, and record a privacy-safe
moderation event — **never** permanently lock an account on a single suspicious update, and never tell
other users. This is a *policy* decision here; the check is a pure function in `RegionKit` but is
**not yet called** from `PUT /me/position` (no column stores the previous report — see `docs/state.md`
"Next"). Wiring it is tracked as step-23 follow-up work.

## Consequences
- The parameter questions no longer block Phase 4/5: code can rely on these values and cite this ADR.
- `ε` and `δ` stay provisional until the Phase 7 sweep (step 43) finalises them and flips this ADR to
  Accepted; the CSVs in `docs/evaluation/` are the evidence.
- The in-memory budget and the unwired plausibility check are named limitations, not hidden ones: both
  carry an explicit "before X" trigger (multi-instance deploy; a stored previous report) so a later
  session does not mistake them for finished.
- Changing any value here (especially c, ε, δ) is a region-mechanism change: it needs new sweep data
  and an explain-back entry per rule 3, not a silent edit.

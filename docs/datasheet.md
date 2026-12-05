# Datasheet: the synthetic test population

This datasheet describes the synthetic population the agent harness
(`Sources/AgentHarness/`) uses to drive the backend in Phase 5. It follows the
spirit of Gebru et al., *Datasheets for Datasets*, cut down to what a
generated, non-personal test fixture needs. There are **no real people** in
it: every account is produced from a seed by `Population.make(count:seed:)`.

## Motivation

- **Why it exists.** The harness (exposé Appendix H) runs scripted agents and
  adversaries against the server to check the privacy and safety properties
  (P1–P4, N1–N5, V1). Those scenarios need a reproducible set of accounts with
  plausible profiles and positions.
- **Why synthetic.** The app's whole point is that it never stores a user's
  position (exposé Appendix G). Testing it with real location traces would both
  be impossible to obtain lawfully and defeat the purpose. A seeded generator
  gives reproducibility without any personal data.

## Composition

Each `SyntheticUser` carries exactly what onboarding needs:

| Field | Values | Notes |
|---|---|---|
| `subject` | `pop-0000`, `pop-0001`, … | test sign-in id; unique; stable across runs |
| `birthDate` | year 1950–2004, month 1–12, day 1–28 | absolute window, so everyone stays ≥ 18 whatever year the harness runs in; day capped at 28 so every date is real |
| `home` | lat 45.818–47.808, lon 5.956–10.492, 5 decimals | one transient position reported to `PUT /me/position`; the server turns it into a region cell and forgets the coordinates |
| `profile.displayName` | `Agent NNNN` | within `Limits.displayName` (1–40) |
| `profile.skills` | 1–3 distinct kinds, each with a level | drawn from the real `ActivityKind`s (never `.other`, which would need free text) |
| `profile.countries` | `CH`, sometimes plus one of `FR`/`IT`/`DE`/`AT` | distinct; within `Limits.maxCountries` |

- **Size.** Chosen per run (`--count`, default 8 for the smoke flow; scenarios
  will ask for more). The population is a **prefix**: the first _N_ users are
  the same for any larger size and the same seed.
- **Labels / ground truth.** The population carries no region labels. The
  server-side ground truth (which cell a user landed in) is read back at test
  time from the test control plane (`GET /_test/truth/users/:id`, step 32); it
  is never a coordinate.

## Collection / generation process

- **Generator.** `SeededGenerator`, a SplitMix64 PRNG, seeded by `--seed`
  (default 1). It is **not** the server's region-noise generator (step 32);
  this one only builds the population.
- **Determinism.** `make` reads no clock, environment or network, so
  `(count, seed)` fully determines the output. This is asserted by
  `AgentHarnessTests`.
- **Sampling.** Birth date, position, skill count, skill kinds, skill levels
  and the optional neighbour country are each drawn in a fixed order from the
  generator. Positions are uniform over the bounding box.

## Known limitations and distribution shift

- **Bounding box, not borders.** Positions are uniform over a rectangle around
  Switzerland, so a minority fall in neighbouring countries or on a lake. This
  is intentional and cheap; the region mechanism does not care about borders.
- **Uniform, not realistic density.** Real users cluster in cities; this
  population does not. Scenarios that depend on density (e.g. k-anonymity of a
  cell) must place agents deliberately rather than rely on the uniform draw.
- **Profiles are shallow.** Names and skills are templated, not natural
  language, so they exercise validation and the API, not the content filter.
  Adversarial and benign text for the filter live with step 27, not here.

## Maintenance

- **Owner.** The harness module; changes go through the same review as code.
- **Stability.** The generation order and the SplitMix64 constants are part of
  the fixture: changing them changes every seed's population, so a scenario
  pinned to a seed would shift. Treat such a change as breaking and note it in
  `docs/state.md` and the journal.

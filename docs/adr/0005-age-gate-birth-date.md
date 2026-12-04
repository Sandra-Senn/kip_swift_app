# ADR-0005: 18+ gate asks for the birth date, checks it and discards it

- **Status:** Accepted
- **Date:** 2026-12-04

## Context
The exposé (MVP item 4) requires that only adults can create an account. Unhinged brings
strangers together to meet in person, so keeping minors out is part of user safety (see
ADR-0003). Sign in with Apple gives no age. Two self-declared options were considered: the birth
date, or a plain "I am 18 or older" confirmation.

## Decision
- A new account must send its birth date (`SignInRequest.birthDate`, `YYYY-MM-DD`).
  `AgeGate.refusal` in `Sources/UnhingedCore/Auth.swift` checks it in UTC days:
  missing → 403 `birthDateRequired`, under 18 → 403 `underage`, future or over 130 years →
  422 `invalidBirthDate`.
- The birth date is never stored or logged. Under 18 nothing is written at all.
- Existing accounts sign in without a birth date.
- Rejected: an "I am 18 or older" checkbox. It is the same level of trust but easier to click
  through without reading, and it cannot catch an obviously wrong entry.

## Consequences
- Data minimisation (nDSG): the server learns only "18 or older" for an instant.
- Still a self-declaration, not an age verification: a minor who lies gets in. The app's terms
  of use and App Store age rating must say so.
- Whether this is enough for liability is a legal question, not settled by this ADR (see "Open
  decisions" in `docs/state.md`).
- If age verification is needed later (e.g. an Apple age-range API or an ID check), it replaces
  this gate behind the same `AuthFailure` reasons.

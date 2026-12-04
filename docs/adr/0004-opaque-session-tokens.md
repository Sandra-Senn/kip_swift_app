# ADR-0004: Opaque session tokens, stored only as their SHA-256

- **Status:** Accepted
- **Date:** 2026-12-04

## Context
After Sign in with Apple (step 13) the backend gives the app a bearer token for later requests.
The draft (`ai-draft/auth`) had to choose between a server-side session and a signed, stateless
token (JWT, HS256 with `SESSION_SIGNING_KEY`). Two things matter for Unhinged: a session must end
at once on sign-out and on account deletion, and a database leak must not let anyone act as a user.

## Decision
- A session token is 32 random bytes from the system's secure random source, base64url, valid
  for 30 days (`SessionToken` in `Sources/App/Auth/Sessions.swift`).
- The database stores only the token's SHA-256 (`sessions.token_hash`, unique). Each request
  hashes the bearer token and looks the hash up; expired sessions are deleted on use.
- Plain SHA-256, not a slow password hash (bcrypt, Argon2). Slow hashes protect low-entropy
  secrets that can be guessed; a 256-bit random token cannot be guessed, so a slow hash would only
  add cost to every request.
- No signed JWT. `SESSION_SIGNING_KEY` is removed from `.env.example`.

## Consequences
- Sign-out and account deletion end a session immediately (delete the row; deletion cascades).
- A leaked database contains no usable tokens: a hash cannot be sent as a bearer token.
- No signing key to generate, store or rotate.
- One indexed database lookup per authenticated request. Acceptable at the expected scale.
- The token travels only over TLS and is kept in the iOS Keychain by the app (Phase 5).

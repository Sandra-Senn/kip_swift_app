# ADR-0003: Scan chat messages and let recipients decide on flagged ones

- **Status:** Accepted
- **Date:** 2026-12-01

## Context
The exposé (section 4, safety layer) requires a server-side restricted-term filter for activity
titles and descriptions, plus block, report and account deletion. Group chats are not filtered.

Unhinged brings strangers together for risky activities and then into a group chat. User safety is
a crucial part of the app's success: if people are harassed in chats, they leave, and the app
fails at what it is for. Activity text only covers what is public on the map, not how members
treat each other afterwards.

Refusing chat messages outright is a poor fit: a word filter has false positives, and in a chat
among adults that know each other, a flagged word is often fine in context.

## Decision
- Chat messages are scanned by the same content filter (ContentFilter, Phase 4), with a harassment term list. A match **never blocks** the message.
- A matched message is delivered with the flag `possible_harassment`. Each recipient is asked to
  **report** it or **keep** it ("appropriate for this conversation"), similar to other apps that let strangers meet each other.
- The author never sees the flag, so the filter cannot be probed by rewording until it passes.
- Each recipient decides for themselves; nobody sees another member's decision or who reported.
- "Report" feeds the report and removal process required by the exposé.
- Public text (profile, activity, including the free-text `other` activity name) stays strict:
  a match refuses the request (422).
- Every user-written field is listed in `ContainsUserText.userTexts` with its action
  (`reject` or `flagForRecipients`); a test fails if a request has text that is not listed.

## Consequences
- Deviation from the exposé (scope extended to chat); recorded in Appendix E of the report.
- Phase 4 grows: harassment term list, per-message flag, per-recipient decision, review endpoint,
  link to the report flow. Agent harness (Phase 5) gets scenarios for flag, keep and report.
- A term list misses harassment without listed words and flags harmless messages; the recipient
  decision limits the cost of false positives. An ML classifier stays out of scope.
- The server stores which recipient kept or reported a message: personal data, deleted with the
  account (nDSG), like all chat data.

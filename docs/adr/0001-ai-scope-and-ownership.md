# ADR-0001: AI scope and ownership of security-critical code

- **Status:** Accepted
- **Date:** 2026-11-26

## Context
The exposé (section 6) says security-critical modules (region mechanism, authentication/authorization,
restricted-term filter) are written by the author, with AI only as reviewer or explainer.
Hypotheses H1 and H4 need AI first drafts of comparable modules to compare against.
Development happens mostly on an Ubuntu VM; a Mac is only available late in the project.

## Decision
- AI may draft **all** modules, including security-critical ones.
- Every AI first draft of a security-critical module is frozen with a git tag
  `ai-draft/<module>` (e.g. `ai-draft/auth`, `ai-draft/regionkit-grid`) **before** any human edit.
- No AI-drafted security-critical code is merged without an explain-back entry in the journal.
- AI-assisted commits carry the trailer `AI-Assisted: yes`.
- The final versions are compared against the tagged drafts for H1/H4
  (MASVS-L1 findings, warnings, test pass rate, defects).

## Consequences
- Deviation from the exposé's ownership rule; recorded in Appendix E of the report.
- Ownership risk (R5) increases; mitigated by explain-back, weekly ownership self-assessment
  and security review before merge.
- H1/H4 comparisons stay possible because drafts are preserved unchanged.

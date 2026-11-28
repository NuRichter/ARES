# ADR-004 — Lambert solver: Izzo (2015)

* **Date:** 2026-11-28
* **Status:** accepted

## Question
Which Lambert algorithm for porkchop grids (millions of solves) and multi-revolution cases?

## Sources
Izzo, D. (2015) "Revisiting Lambert's problem", CMDA 121:1–15, doi:10.1007/s10569-014-9587-y (Crossref-
verified). Initial-guess formulas match the author's published reference implementation in ESA pykep
(formulas only; no code copied).

## Alternatives
Universal-variable bisection/Newton (Bate–Mueller–White, Curtis): robust but slower and awkward for
multi-revolution. Gooding (1990): accurate, more complex. Izzo: Householder iteration, typically 2–3
iterations, uniform single/multi-rev handling.

## Decision
Izzo 2015 with: singular-geometry detection (0/180 deg, `ARES_ERR_SINGULAR`), feasibility via
`lambert_max_revs(..., prograde)`, branch selection `lowpath`.

## Validation
* Independent check: every solution propagated with the universal-variable propagator must close.
  Scenario battery (2 400 seeded cases, 8 categories incl. multi-rev, retrograde, near-180, geocentric and
  extreme hyperbolic): worst closure ≤ 1e-8 relative in every category, 0 solver failures on feasible cases.
* Endpoint energy and angular momentum consistency (1e-15 / 1e-11) and an independent DOP853 integration
  were used to show that early closure failures came from the check propagator, not from Lambert.
* Curtis textbook example: matches the recalled answer to 1e-4 km/s (source text not verified; see
  REFERENCE_VALIDATION.md).

## Bug found and fixed
`lambert_max_revs` initially ignored the sign of lambda for long-way transfers, declaring infeasible cases
feasible (2 multi-rev failures in the battery). Fixed by sharing the signed-lambda convention.

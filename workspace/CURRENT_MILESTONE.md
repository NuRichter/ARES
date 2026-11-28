# Current Milestone

**M1 — Native scientific engine, first validated Earth→Mars trajectory: DONE (2026-11-28).**

Acceptance evidence: docs/TESTING_REPORT.md (0 FAIL), NASA/TM-2010-216764 agreement for 9 opportunities
(|ΔC3| ≤ 0.083 km²/s²), SciPy step-sequence equivalence, Horizons calendar/ephemeris checks.

**M2a — Research block: DONE (2026-11-28)** — reference collections (515), software licence audit, UI research pass 1.

## Next milestone candidates (in order)
1. **M2a Research block:** UI reference research (Addendum §4), GMAT/EMTG/SPICE/Basilisk audit, reference
   harvest toward 500 (environment-first: Mars atmosphere, EDL).
2. **M2b Engine:** native SPK reader, per-body constants, two-part JD, Mars-equatorial frame, B-plane.
3. **M3 Environment:** US Standard Atmosphere 1976 + Mars atmosphere model (with source research).
4. Linux/WSL build + GitHub Actions CI.

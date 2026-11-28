# ARES — Validation Protocol

1. **Every numerical routine gets at least one check by an independent method**, not a re-run of itself:
   Lambert ↔ universal propagation ↔ DOP853 integration ↔ analytic Kepler equation; integrators ↔ SciPy.
2. **External references are primary sources**, retrieved and stored with sha256 where redistribution is
   allowed (JPL Horizons, JPL SSD pages, IERS) or cited with URL where it is not (ULA brochure, NASA TM text
   kept outside the repository).
3. **Thresholds are stated with their origin**: published accuracy, rounding of a printed value, a physical
   bound, or an explicit "engineering acceptance threshold (not from literature)".
4. **A changed threshold needs a written reason** in the test and in TESTING_REPORT.md. Thresholds are never
   relaxed to hide a defect: the extreme-hyperbolic tolerance was loosened only while the cause was being
   isolated, then restored after the fix.
5. **Weak references are labelled weak** (e.g. Mars 2020 brochure: launch date of the values inferred).
6. **Recalled values are not validation**: textbook numbers that could not be checked against the source
   are marked "UNVERIFIED RECALL" and can only produce WARNING.
7. **Status vocabulary**: PASS, FAIL, WARNING, SKIPPED, NOT VALIDATED. Every check writes JSON to
   `tests/reports/`.
8. **Scenario generation is seeded** (`tk_rand_seed`) so every failure is reproducible.

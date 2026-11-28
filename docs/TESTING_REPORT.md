# ARES — Testing Report

**Run date:** 2026-11-28 · **Build:** Release (`-O2 -march=x86-64-v3`), gfortran 16.2.0, Windows 11 ·
**Machine-readable reports:** `tests/reports/*.json`

Status vocabulary: PASS · FAIL · WARNING · SKIPPED · NOT VALIDATED (measured, no independent reference).

## Summary

| Suite | Kind | PASS | FAIL | WARNING | NOT VALIDATED |
|---|---|---:|---:|---:|---:|
| test_time | unit | 12 | 0 | 0 | 0 |
| test_kepler | unit | 15 | 0 | 1 | 0 |
| test_lambert | unit | 13 | 0 | 0 | 0 |
| test_ode | unit | 11 | 0 | 0 | 0 |
| scn_lambert_battery | scenarios (2 400 cases) | 25 | 0 | 0 | 0 |
| val_ephemeris | scientific validation | 26 | 0 | 11 | 6 |
| val_earth_mars | scientific validation | 31 | 0 | 2 | 3 |
| test_capi_scipy | integration / cross-implementation | 16 | 0 | 0 | 0 |
| val_spk (added 2026-11-29) | scientific validation | 23 | 0 | 0 | 0 |
| test_bodies (added 2026-11-29) | constants vs JPL pages | 21 | 0 | 0 | 0 |
| val_atmosphere (added 2026-11-29) | environmental validation (USSA-1976) | 29 | 0 | 0 | 0 |
| test_binding_labels (added 2026-11-29) | static guard (C labels vs module names) | 1 | 0 | 0 | 0 |
| val_drag (added 2026-11-29) | environment → dynamics coupling | 5 | 0 | 0 | 0 |
| val_rotation (added 2026-11-29) | body orientation vs Horizons | 14 | 0 | 0 | 0 |
| val_bplane (added 2026-11-29) | B-plane geometry, numerical asymptote | 14 | 0 | 0 | 1 |
| val_mars_profile (added 2026-11-29) | Mars measured profile, profile drag | 12 | 0 | 0 | 0 |
| **Total** | | **268** | **0** | **14** | **10** |

Reproduce: `cmake -S . -B build -G Ninja && cmake --build build && ctest --test-dir build` then
`python -I -m unittest discover -s tests/python -v`.

## Key results against independent references

### NASA/TM-2010-216764 (Earth-to-Mars Mission Opportunities 2026–2045)
Evaluated at the handbook's own dates (DE441 tabulated ephemeris, 407 km parking orbit):

| Case | Quantity | Handbook | ARES | Status |
|---|---|---:|---:|---|
| 2026 Type II min-C3 (10/31/26 → 8/19/27) | C3 km²/s² | 9.144 | 9.184 | PASS |
| | v∞ arrival km/s | 2.729 | 2.7285 | PASS |
| | RLA / DLA deg | 130.7 / 23.16 | 130.60 / 23.18 | PASS |
| 2026 Type I min-C3 (11/14/26 → 8/9/27) | C3 | 11.11 | 11.098 | PASS |
| | v∞ arrival | 2.915 | 2.9151 | PASS |
| | RLA / DLA | 120 / 28.28 | 119.47 / 28.40 | WARNING (RLA 0.53° > 0.5°) |
| 2026 Type II min-v∞ (11/6/26 → 9/8/27) | C3 | 9.646 | 9.582 | WARNING (0.064 > 0.05) |
| | v∞ arrival | 2.565 | 2.5640 | PASS |

Optimal C3 per opportunity (ARES grid + Nelder–Mead vs handbook Table 1), all within 0.1 km²/s²:
2026 9.182/9.144 · 2028 8.995/8.928 · 2031 8.170/8.237 · 2033 7.705/7.781 · 2035 (Type I) 10.262/10.19 ·
2037 14.757/14.84 · 2039 12.203/12.17 · 2041 9.760/9.818 · 2043 9.032/8.969.

2026 Type I: see ADR-005. Restricted to transfer angle ≤ 176.84° ARES reproduces the handbook
(C3 11.093, v∞ 2.9145, dates within 0.44 d). Unrestricted, ARES finds a near-nodal region with
C3 ≈ 10.44 (NOT VALIDATED).

### Mars 2020 (ULA launch brochure, weak reference)
Departure 2020-07-17 (brochure date / original launch-period opening — an inference), arrival 2021-02-18:
C3 14.399 vs 14.49, DLA 34.77° vs 35.32°, RLA 14.11° vs 13.93° → PASS within the documented wide bands.
For the actual 2020-07-30 launch ARES gives C3 14.58 (no published reference located → NOT VALIDATED).

### SciPy equivalence
ARES DOP853 and DP5(4) take exactly the same number of function evaluations as SciPy `solve_ivp`
(DOP853 / RK45) on three orbits (e = 0.001, 0.73, 0.95); final positions agree to ≤ 1.25e-11 · a.

### JPL Horizons
293 JD↔calendar pairs: 0 mismatches. Approximate ephemeris RMS errors within JPL nominal for Mercury,
Venus, EMB, Mars, Jupiter (maxima up to 1.7x nominal → 11 WARNINGs).

## Defects found by the tests and fixed (2026-11-28)

| # | Defect | Found by | Fix |
|---|---|---|---|
| 1 | Universal propagator non-convergence on strongly hyperbolic arcs | scenario battery | step-noise-floor stopping rule |
| 2 | Residual-based stopping rule accepted a wrong χ far from the root | scenario battery (closure 0.41) | replaced by step-based rule |
| 3 | f/g cancellation at large −z (accuracy loss) | battery + DOP853 cross-check | recursive arc splitting at −z > 64 |
| 4 | `lambert_max_revs` ignored signed λ | battery (multi-rev) | shared sign convention |
| 5 | Kepler solver ulp-level oscillation reported as non-convergence | unit test (1 of 1e5) | Danby start + residual-floor acceptance |
| 6 | Optimizer exploited ill-conditioned near-180° plane | val_earth_mars | conditioning guard, ADR-005 |
| 7 | `optimize_transfer` passed one array as both `intent(in)` and `intent(out)` | compiler warning | separate variable |
| 8 | C binding label equal to module name → infinite recursion in DLL | Python binding test + gdb | renamed entry points |
| 9 | Porkchop CSV writer dominated run time (13.3 s) | benchmark | direct formatted records (5.5 s) |
| 10 | gfortran 16.2 (MinGW) runtime: unformatted reads corrupt later internal list-directed reads | val_spk (Horizons tables parsed as 2458849.0, -2, 1 …) | binary I/O via C stdio (D-011) + regression check |
| 11 | JD-based finite-difference check limited by binary64 JD resolution (~40 µs) | val_spk | difference in ET seconds |
| 12 | Binding label `ares_atm_ussa76` equal to module name again (stack overflow) | Python binding | renamed + static guard test |
| 13 | USSA M₀ normalised by ΣF (28.96451) instead of the standard's ΣF·M (28.9644) | val_atmosphere | use Table 10 value |
| 14 | PCK parser treated a prose line beginning with `\begindata` as a data block (no value changed: later assignment won) | generator duplicate check | stand-alone token only + duplicate rejection |
| 15 | Pole check failed for Mars/Jupiter/Neptune (1.6°/0.004°/0.6°): Horizons BODY plane is the mean pole | val_rotation | mean option; finding documented (D-014) |

## Threshold changes and their justification
* COE state round-trip 1e-12 → 1e-11: hyperbolic cases near the asymptote amplify ν rounding.
* ODE accuracy thresholds expressed as |Δr|/a with stated engineering values (not literature-derived);
  algorithmic correctness is established by the SciPy equivalence test instead.
* RK4 order test moved from 400/800 to 1600/3200 steps (asymptotic regime; measured p = 3.89).
* Extreme-hyperbolic Lambert closure tolerance was temporarily 1e-6, then restored to 1e-8 after fix 3.

## Not yet tested
Linux / WSL2 builds, other compilers (ifx, flang), Debug/Validation build types end-to-end, GPU paths
(none exist), clean-machine installation, CI (no workflow written yet).

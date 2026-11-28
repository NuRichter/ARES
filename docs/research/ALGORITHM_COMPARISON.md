# Algorithm Comparison (measured in ARES)

Every number here was measured by the ARES test suites or CLI on 2026-11-29 (Release build, Windows,
gfortran 16.2). Literature claims are not repeated here; this file compares the alternatives ARES actually
implements.

## 1. Numerical integrators (two-body, 10 revolutions, `tests/unit/test_ode.f90`)

| Orbit | Method | rtol = atol | function evaluations | rejected steps | final \|Δr\| / a |
|---|---|---:|---:|---:|---:|
| LEO e = 0.001 | DOP853 | 1e-12 | 6 026 | 0 | 1.1e-11 |
| LEO e = 0.001 | DP5(4) | 1e-11 | 19 430 | 85 | 6.9e-9 |
| GTO e = 0.73 | DOP853 | 1e-12 | 12 002 | 106 | 4.1e-9 |
| GTO e = 0.73 | DP5(4) | 1e-11 | 25 730 | 89 | 2.9e-8 |
| Molniya e = 0.74 | DOP853 | 1e-12 | 12 290 | 114 | 3.4e-9 |
| Molniya e = 0.74 | DP5(4) | 1e-11 | 26 006 | 90 | 3.1e-8 |
| HEO e = 0.95 | DOP853 | 1e-12 | 20 246 | 240 | 2.5e-8 |
| HEO e = 0.95 | DP5(4) | 1e-11 | 36 398 | 83 | 3.5e-7 |

Reading: at a tolerance ten times tighter, DOP853 needs 1.8–3.2× fewer evaluations than DP5(4) and lands
7–630× closer to the analytic solution. RK4 (fixed step) shows observed order 3.89 (1 600 vs 3 200 steps) and is
kept only as a reference method. Both adaptive methods take exactly SciPy's step sequence (identical nfev).
**Decision:** DOP853 is the default for high-accuracy propagation; DP5(4) for loose tolerances.

## 2. Ephemeris models (vs JPL Horizons DE441, 2020–2036/2045)

| Model | Earth / EMB position error | Mars position error | Coverage | Cost |
|---|---|---|---|---|
| JPL approximate Keplerian elements | EMB RMS 3 193 km, max 7 848 km | RMS 13 191 km, max 35 438 km | 3000 BC–3000 AD | no data files |
| Horizons DE441 table + Hermite (1-day) | Earth ~0.1 km (inferred from 2-day leave-one-out 1.6 km) | ~0.01 km (2-day: 0.14 km) | 2020–2045 | 3 × 1.4 MB CSV |
| Native SPK, DE440s | Earth 5.1e-5 km max | 2.1e-4 km max | 1849–2150 | 32 MB kernel, lazy load |

Effect on a mission result (NASA handbook 2026 Type II point, 10/31/26 → 8/19/27, 407 km parking orbit):

| Model | C3 [km²/s²] | v∞ arrival [km/s] | DLA [°] | RLA [°] |
|---|---:|---:|---:|---:|
| SPK DE440s | 9.1841 | 2.7285 | 23.184 | 130.604 |
| Horizons table | 9.1841 | 2.7285 | 23.184 | 130.604 |
| Approximate elements | 9.1434 | 2.7297 | 23.250 | 130.393 |
| Handbook (MIDAS) | 9.144 | 2.729 | 23.16 | 130.7 |

The approximate model shifts C3 by −0.041 km²/s² (0.44 %) and RLA by 0.21° — acceptable for survey work, not for
launch-period design. **Decision:** `EPHEM_AUTO` = SPK → table → approximate, always reporting the model used.

## 3. Kepler/propagation formulations
| Formulation | Accuracy measured | Notes |
|---|---|---|
| Kepler's equation (Danby start + Halley) | residual ≤ 1.8e-15 rad, 1e5 cases, e ≤ 0.999 | elliptic only |
| Universal variables + Laguerre–Conway | ≤ 1.8e-11 rel. vs Kepler equation (5 000 elliptic, up to 5 revs) | all conics; needed arc splitting when −αχ² > 64 (extreme hyperbolic closure improved 0.41 → 2e-10) |
| DOP853 numerical integration | see §1 | independent cross-check of both |

## 4. Optimisation of launch windows
Grid scan (1-day × 2-day) followed by Nelder–Mead: 9 opportunities 2026–2043 within 0.083 km²/s² of the
NASA handbook's 2-day-grid optima. The grid alone (2-day) can miss narrow features such as the 2026 near-nodal
region (ADR-005); the local refinement does not search globally. Gradient-based and global methods are not
yet implemented, so no comparison with them is claimed.

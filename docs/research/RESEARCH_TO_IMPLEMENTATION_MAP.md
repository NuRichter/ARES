# Research → Implementation Map

Only references that actually shaped code or tests are listed (keys from `CORE_REFERENCES.csv`).
Harvested literature (`REFERENCES.csv`, `ENVIRONMENTAL_REFERENCES.csv`) is screened background reading and is
mapped here only once a paper is used.

| Reference | What was taken | Where | How verified |
|---|---|---|---|
| izzo2015 | Lambert formulation, Householder iteration, multi-rev T_min, initial guesses | `fortran/orbital/ares_lambert.f90` | 2 400-case closure battery; textbook regression (unverified recall) |
| conway1986 | Laguerre iteration (n = 5) for the universal Kepler equation | `fortran/orbital/ares_kepler.f90` | vs Kepler-equation analytic propagation (≤ 1.8e-11 rel.) |
| fliegel1968 | Integer JD algorithm | `fortran/core/ares_time.f90` | 293 Horizons epochs, 0 mismatches |
| dormand1980 | DP5(4) tableau | `fortran/integration/ares_rk_tableaux.f90` (generated) | identical nfev vs SciPy RK45 |
| hairer1993 | DOP853 tableau, error norm, step control, initial step heuristic | `fortran/integration/ares_ode.f90` | identical nfev vs SciPy DOP853 |
| scipy2020 | coefficient source text, reference implementation | `tools/gen_rk_tableaux.py`, `tests/python/` | cross-implementation test |
| nelder1965 | simplex minimiser | `fortran/optimization/ares_neldermead.f90` | reproduces handbook optima |
| standish_approx | Tables 1, 2a, 2b, Kepler formulae, error table | `fortran/ephemeris/ares_ephem_approx.f90` | vs DE441 (val_ephemeris) |
| park2021, jpl_astro_par | GM values (DE440), au, obliquity | `fortran/core/ares_constants.f90` | values transcribed from the JPL page |
| archinal2018, jpl_phys_par | Earth and Mars radii | `ares_constants.f90` | as above |
| jpl_horizons | DE441 states 2020–2045 | `data/ephemeris/`, `ares_ephem_table.f90` | Hermite leave-one-out |
| iers_leap | TAI−UTC table | `ares_time.f90` | test_time parses the IERS file |
| burke2010 | 2026–2045 opportunity data | `tests/scientific_validation/val_earth_mars.f90` | 31 PASS checks |
| ula_m2020 | Mars 2020 C3/DLA/RLA | `val_earth_mars.f90` | weak reference |
| NASA-STD-3001 V2 Rev C, WCAG 2.2, GMAT docs, QGIS docs | UI requirements UIR-01…13 | `docs/design/UI_REFERENCE_RESEARCH.md` | not yet implemented (no GUI) |

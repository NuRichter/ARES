# ARES — Roadmap

Ordered by dependency. Status: ✅ done (with tests) · 🔶 partial · ⬜ not started.

## Phase 0 — Environment and research
* ✅ Environment audit
* 🔶 Reference programme: 16 / 500 verified (environmental 0 / 200)
* ⬜ NASA GMAT / EMTG / SPICE / Basilisk / Tudat / Orekit architecture & licence audit (SOFTWARE_REVERSE_ENGINEERING.md)
* ⬜ UI reference research (docs/design/UI_REFERENCE_RESEARCH.md) — required before any GUI work (Addendum §4)

## Phase 2 — Native scientific engine
* ✅ Time systems, Kepler, Lambert, RK4/DP5(4)/DOP853, approx + DE441 ephemerides, Earth–Mars porkchop & optimiser
* ⬜ Native SPK (DE440s) reader to replace the 2020–2045 tabulation limit
* ⬜ Two-part Julian dates; ICRF↔Mars-equatorial frames (IAU 2015 rotation); B-plane targeting
* ⬜ Symplectic and Gauss–Legendre integrators; CR3BP
* ⬜ Per-body constants table so the CLI can analyse any planet pair

## Phase 3 — Environment engine
* ⬜ US Standard Atmosphere 1976 (Earth), Mars atmosphere (MCD/Mars-GRAM access to be researched), dust, terrain (MOLA)

## Phase 4 — Propulsion and advanced dynamics
* ⬜ Rocket equation & finite burns with mass depletion, staging, J2 and higher harmonics, TCM design, Monte Carlo

## Phase 5 — ML (after the scenario database exists)
* ⬜ Physics-generated datasets, surrogate C3/v∞ model with numerical fallback

## Phase 6 — GUI and visualisation
* ⬜ Only after UI research; candidate stack PySide6 + VTK pending Python 3.14 wheel verification

## Phase 7–9
* 🔶 Scenarios: 2 400 seeded Lambert cases + 9 opportunity validations (target 5 000 across 12 categories)
* 🔶 Performance: porkchop benchmark done; binary/HDF5 output next
* ⬜ CI workflow (not written yet: needs a tested Linux build first), packaging (licence: MIT, done)

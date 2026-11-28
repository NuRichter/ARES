# Changelog

## Unreleased — 2026-11-29
### Added
* Native SPK reader (`ares_spk`), DE440s default, `EPHEM_SPK` model and `--model spk`; `tools/fetch_kernels.py`.
* `ares_binfile`: binary reads via C stdio.
* `val_spk` suite (23 checks incl. New Horizons Earth→Jupiter weak reference).
* `ares_bodies` (GM, radii for Sun, Mercury–Neptune, Moon); CLI `--from/--to` any pair; `ares_body_info` C API;
  `tests/python/test_bodies.py` checks the table against the stored JPL SSD pages.
* U.S. Standard Atmosphere 1976 (0–86 km): `ares_atm_ussa76`, `ares atm`, `ares_atm_ussa76_eval`,
  `ares.atmosphere_ussa76`; `val_atmosphere` (29 checks); `docs/ENVIRONMENTAL_MODELS.md`.
* `tools/literature_corpus.py` (OpenAlex/Crossref corpus) and `docs/research/ALGORITHM_COMPARISON.md`.
* Literature discovery corpus up to 2026-11-29: 48,397 DOI-registry records from 84 queries (167,600 screened);
  ≈ 39,500 estimated in scope from two judged precision samples; post-cutoff 2026-11-22..29 reported
  separately (36). `docs/research/corpus/`.
* Static guard `tests/python/test_binding_labels.py`.
* `earth_drag_t`: Earth gravity + drag in a co-rotating USSA-1976 atmosphere; `val_drag` (5 checks).
* Body orientation (IAU 2015, generated from NAIF pck00011): `ares_rotation`, `ares orient`,
  `ares_body_orientation`, `ares.body_orientation`; true and mean frames; `val_rotation` (14 checks) against
  Horizons; `tools/fetch_frame_validation.py`, `tools/gen_iau_rotation.py`.
* B-plane (Kizner 1961): `ares_bplane`, `ares bplane` (arrival asymptote in the arrival body's true
  equator, minimum inclination, B·T/B·R for a target inclination); `val_bplane` (14 PASS, 1 NOT VALIDATED).
* Mars atmosphere, first step (ADR-006): tabulated-profile model `ares_atm_profile`, Mars Pathfinder measured
  EDL profile from PDS (`tools/fetch_mars_profiles.py`), `profile_drag_t`, `ares atm --body 499`;
  `val_mars_profile` (12 checks).
### Changed
* `EPHEM_AUTO` prefers SPK when the kernel is present.
### Fixed
* CLI substitution note for barycenter-substituted bodies.

## 0.1.0-dev — 2026-11-28
### Added
* Fortran 2018 core: time scales, vector algebra, Kepler/universal propagation, Izzo Lambert, JPL approximate
  and DE441-tabulated ephemerides, RK4/DP5(4)/DOP853, two-body and heliocentric n-body dynamics,
  Nelder–Mead, patched-conic transfer analysis, OpenMP porkchop and optimiser.
* `ares` CLI (ephem, transfer, optimize, porkchop; JSON/CSV output).
* `ares_capi` C ABI and `python/ares` ctypes binding.
* Test kit with JSON reports; 7 Fortran suites + 1 Python suite; porkchop benchmark.
* Data: Horizons DE441 tables 2020–2045 (Earth, Mars, EMB), IERS leap seconds, JPL SSD constants.
* Tools: Horizons→CSV converter, RK tableau generator, Crossref reference verifier.
### Fixed (found by the new tests — details in docs/TESTING_REPORT.md)
* Nine defects, including hyperbolic propagation conditioning, multi-rev feasibility sign, a binding-label/
  module-name clash causing infinite recursion, and an ill-conditioned near-180° optimum.

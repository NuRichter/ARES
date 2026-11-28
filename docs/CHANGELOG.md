# Changelog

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

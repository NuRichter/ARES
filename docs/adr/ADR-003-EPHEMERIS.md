# ADR-003 — Ephemeris providers: JPL approximate elements + tabulated Horizons DE441

* **Date:** 2026-11-28
* **Status:** accepted for milestone 1; native SPK reader planned

## Question
Which planetary ephemeris should the first Earth–Mars calculations use, without making SPICE mandatory?

## Sources consulted
* JPL SSD "Approximate Positions of the Planets" (Standish & Williams) — official elements, rates and error
  table (page saved, sha256 9f7b30ca…d742).
* JPL Horizons API v1.2 — DE441 states (centre: Sun body centre, frame: ecliptic of J2000.0, km, km/s).
* Park et al. 2021, AJ 161:105 (DE440/DE441), doi:10.3847/1538-3881/abd414.

## Options
1. Approximate Keplerian elements only — compact, but Mars errors reach tens of thousands of km.
2. Tabulated Horizons states, Hermite-interpolated (chosen as the high-fidelity default 2020–2045).
3. Native Fortran SPK (type 2 Chebyshev) reader for DE440s — best long-term option; not yet implemented.
4. Mandatory CSPICE — rejected by the specification (optional backend only).

## Decision
`ares_ephemeris` facade with `EPHEM_APPROX`, `EPHEM_TABLE`, `EPHEM_AUTO` (table if it covers the epoch, else
approximate). Daily Horizons tables for Earth (399), Mars (499) and the Earth–Moon barycentre (3),
2020-01-01 to 2045-01-01, loaded lazily. The model actually used is reported in every result.

## Measured accuracy (tests/scientific_validation/val_ephemeris.f90)
* Hermite interpolation, leave-one-out at 2-day node spacing: Earth max 1.60 km, Mars max 0.14 km. With
  h^4 error scaling the production 1-day tables are expected near 0.1 km (Earth) — an inference, not a
  direct measurement.
* Approximate model vs DE441, 2020–2036: RMS errors within the JPL nominal errors for all 5 bodies tested;
  maxima exceed nominal by up to 1.7x (Mars longitude 68" vs 40"; distance 35 400 km vs 25 000 km) →
  reported as WARNING. JPL does not state whether its nominal values are RMS or maxima.
* Earth vs EMB offset: max 4 941 km / 13.4 m/s — the error made when the approximate model substitutes the
  EMB for the Earth (flagged in outputs).

## Consequences
High-fidelity work is limited to 2020–2045 until the SPK reader exists. Outside that span `EPHEM_AUTO`
falls back to the approximate model and says so.

## Update 2026-11-29 — native SPK reader (option 3 implemented)
* `fortran/ephemeris/ares_spk.f90` reads JPL/NAIF SPK files (DAF architecture, type 2 Chebyshev) natively,
  written from NAIF's DAF and SPK Required Reading; no SPICE code. Segments load lazily into memory, so
  evaluation is thread-safe. Default kernel **DE440s** (1849-12-26 to 2150-01-22), fetched and MD5-verified by
  `tools/fetch_kernels.py` (not committed). DE442s (2024 update for Uranus) is also supported.
* `EPHEM_AUTO` order is now SPK → Horizons table → approximate; the model used is reported in every result.
* Measured (tests/scientific_validation/val_spk.f90, 1 305 epochs 2020–2045, at Horizons nodes):
  DE440s vs Horizons DE441 — Earth 5.1e-5 km, Mars 2.1e-4 km (Mars barycenter vs Mars body included),
  EMB 1.9e-7 km; velocities ≤ 3.9e-8 km/s. Chebyshev velocity vs ET central difference ≤ 1.7e-9 km/s.
  2026 Type II C3 with SPK vs table model: 8.8e-8 km²/s².
* NAIF 499 maps to the Mars barycenter (Phobos/Deimos offset < 1 m); 599–999 map to system barycenters and are
  flagged as substitutions (Jupiter offset reaches ~10² km).
* B-7 (2045 limit) is resolved for SPK users.

# ADR-006 — Mars atmosphere: measured profile first; MCD and Mars-GRAM not bundled; Glenn fit rejected

* **Date:** 2026-11-29
* **Status:** accepted (first step of M3; revisit when a redistributable climatology is identified)

## Context
The spec requires a Mars atmosphere that affects the physics, with a stated source, validity range and
uncertainty. Before choosing, the candidate sources were researched (2026-11-29).

## Options researched

| Option | Access / licence (as found) | Fidelity | Decision |
|---|---|---|---|
| Mars Climate Database (LMD, v6.1; v6.2 announced) | free on request through a form; the terms forbid passing it to third parties and commercial use | GCM climatology: season, local time, dust and solar scenarios, variability | **Not bundled.** It cannot ship in an MIT repository. A user with their own MCD can export profiles into the ARES table format. |
| Mars-GRAM (NASA GRAM Suite, MFS-33888-1) | distributed through the NASA Software Catalog; licence terms and procedure not confirmed | engineering model with dispersions, used for EDL | **Not bundled.** Same adapter route as MCD; to be revisited once the catalogue terms are read. |
| NASA Glenn "Beginner's Guide" curve fit | public web page | two-zone fit T(h), p(h) | **Rejected.** The page is educational, attributed to a middle-school mentoring project. It cites Mars Global Surveyor data from "April 1996", but MGS launched in November 1996. The fits are discontinuous at 7 km: pressure constant 0.699 vs 0.669 kPa (4.3 %) and ≈ 1 K in temperature. |
| **Mars Pathfinder ASI/MET derived EDL profile** (PDS MPFL-M-ASIMET-4-DDR-EDL-V1.0) | public NASA PDS data | one measured atmosphere state, 9–141 km, with 3σ uncertainties | **Adopted** as the bundled default data set. |

## Decision
1. `ares_atm_profile`: a body-agnostic tabulated profile. ln ρ and ln p are interpolated linearly in
   altitude; T, M and the uncertainties linearly. There is no extrapolation: out-of-range altitudes
   return `ARES_ERR_DOMAIN`.
2. Default Mars data set: the Pathfinder EDL profile, fetched by `tools/fetch_mars_profiles.py` with the MD5
   recorded at first retrieval. The raw PDS label and table are committed for provenance.
3. `profile_drag_t`: point mass plus drag in a co-rotating tabulated atmosphere. Evaluations outside the
   table are counted (`n_above`, `n_below`), not silently set to zero.
4. MCD and Mars-GRAM enter only as profiles exported by a user who holds them; no adapter code exists yet.

## Consequences and limits
* The default is **one atmosphere state**: Ares Vallis, ~19°N, 1997-07-04, local night. It is not a
  climatology. Seasonal, diurnal, latitudinal and dust variability are not represented, and the measured
  3σ bands describe measurement uncertainty only, not variability.
* No data below 8.96 km (parachute deployment) or above 140.9 km. Landing-phase and aerobraking analyses
  need another source.
* Validation (`val_mars_profile`, 12/12) checks the data's internal consistency:
  * ideal gas to 1×10⁻⁴
  * hydrostatic integral to 1.5×10⁻³, with the PDS g model not stated
  * interpolation and domain handling
  * the coupled dynamics (terminal velocity within 0.4 %)

  It does not compare against a second, independent measurement such as the Viking or MSL/InSight
  reconstructions. That comparison is the next validation step.

## Sources
* Magalhães, Schofield & Seiff (1999), J. Geophys. Res. 104(E4), doi:10.1029/1998JE900041 (Crossref-verified).
* PDS label `EDL_DDR.LBL`, data set MPFL-M-ASIMET-4-DDR-EDL-V1.0 (read 2026-11-29).
* LMD MCD access pages; NASA GRAM Suite NTRS records 20210023957 and 20220005313; NASA Software Catalog
  MFS-33888-1; NASA Glenn "Mars Atmosphere Model – Metric Units" page (all accessed 2026-11-29).

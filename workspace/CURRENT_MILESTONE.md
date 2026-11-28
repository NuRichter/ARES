# Current Milestone

**M1 — Native scientific engine, first validated Earth→Mars trajectory: DONE (2026-11-28).**

Acceptance evidence: docs/TESTING_REPORT.md (0 FAIL), NASA/TM-2010-216764 agreement for 9 opportunities
(|ΔC3| ≤ 0.083 km²/s²), SciPy step-sequence equivalence, Horizons calendar/ephemeris checks.

**M2a — Research block: DONE (2026-11-28)** — reference collections (515), software licence audit, UI research pass 1.

## Next milestone candidates (in order)
1. **M2b Engine:** native SPK reader, per-body constants, two-part JD, Mars-equatorial frame, B-plane.
2. **M3 Environment:** US Standard Atmosphere 1976 + Mars atmosphere model (with source research).
3. Linux/WSL build + GitHub Actions CI.

Side deliverable: web demo in `demo/` (static, engine-computed data), deployed on Vercel.

**M3 — Environment engine (started 2026-11-29)**
* ✅ U.S. Standard Atmosphere 1976, 0–86 km (val_atmosphere 29/29)
* ✅ drag in dynamics below 86 km (val_drag 5/5)
* ✅ Mars atmosphere step 1: measured Pathfinder profile + profile drag (val_mars_profile 12/12; ADR-006)
* ⬜ second independent Mars profile (Viking/MSL/InSight) for cross-validation; Mars climatology; upper atmosphere > 86 km; winds

**M2b — Engine generality (in progress, started 2026-11-29)**
* ✅ Native SPK reader, DE440s 1849–2150 (val_spk 19/19)
* ✅ Per-body constants (`ares_bodies`, checked against JPL pages 21/21); any planet pair in CLI/C API; New Horizons Earth→Jupiter C3 158.78 inside published 157.7–163.9
* ✅ Mars-equatorial / body-fixed frames, IAU 2015 for Sun, planets, Moon (val_rotation 14/14)
* ✅ B-plane (patched-conic targeting; val_bplane 14 PASS + 1 NV)
* ⬜ two-part Julian date (measured impact of single JD ≤ ~1 mm; low priority); B-plane differential correction

## Master-spec coverage (status against the original mission; updated each block)
| Spec § | Area | Status |
|---|---|---|
| 2 | Environment audit | ✅ docs/ENVIRONMENT_AUDIT.md · ⬜ resource profiles Eco/Balanced/Performance/HPC |
| 3 | Research 500 refs (300+200, ≥100 recent) | 🔶 515 metadata-verified curated refs; full-text review pending · ✅ ALGORITHM_COMPARISON.md · ✅ discovery corpus 48,397 records to 2026-11-29 (docs/research/corpus/, ≈ 39,500 in scope, 3,893 in the recent window) · ⬜ PLANETARY_ENVIRONMENT_REVIEW.md |
| 4 | Software study | 🔶 licence audit done; architecture study pending; SPICE-compatible SPK reader done |
| 5 | Architecture (Fortran core, Python orchestration, C ABI) | ✅ core + C ABI + ctypes · ⬜ FastAPI/SQLite/HDF5 backend |
| 6 | Fortran engine | 🔶 Kepler, Lambert, RK4/DP54/DOP853, n-body, SPK, transfer · ⬜ symplectic/Gauss–Legendre, CR3BP, Hohmann helper, gravity assist, B-plane, J2+, rocket eq./finite burns/staging, TCM, MOI, EDL |
| 7 | Environment laboratory | ⬜ Earth atmosphere, Mars atmosphere, terrain, space environment |
| 8 | 3D assets | ⬜ blocked on Blender (B-2) and asset research |
| 9/14/16 | Design system, GUI, brand | 🔶 UI research pass 1 + web demo · ⬜ desktop GUI, brand package |
| 10 | ML | ⬜ (needs scenario datasets first) |
| 11 | 5 000 scenarios | 🔶 2 400 Lambert + 9 opportunities |
| 12 | Backend & DB | ⬜ |
| 13 | 3D/2D visualisation | 🔶 2D web demo only |
| 15 | DevOps | 🔶 CMake, hooks, tests · ⬜ CI, Linux build, static analysis, packaging |
| 17 | Performance | 🔶 porkchop benchmark · ⬜ memory/idle measurements for a resident app |
| 20 | Required docs | 🔶 subset exists (only for built features) |

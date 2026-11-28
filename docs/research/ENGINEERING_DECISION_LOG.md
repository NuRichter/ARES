# Engineering Decision Log

| ID | Date | Decision | Evidence | Record |
|---|---|---|---|---|
| D-001 | 2026-11-28 | Fortran core + coarse `bind(C)` ABI + ctypes | spec; standard interop; measured binding overhead negligible for batched calls | ADR-001 |
| D-002 | 2026-11-28 | CMake/Ninja primary build; fpm deferred | tool audit (fpm absent) | ADR-002 |
| D-003 | 2026-11-28 | Ephemeris: JPL approx + tabulated DE441 (2020–2045) | JPL SSD, Horizons, validation numbers | ADR-003 |
| D-004 | 2026-11-28 | Lambert: Izzo 2015 | paper (Crossref-verified), 2 400-case battery | ADR-004 |
| D-005 | 2026-11-28 | Near-180° conditioning guard; handbook Type I boundary analysis | probe scans, grid replication | ADR-005 |
| D-006 | 2026-11-28 | Leap seconds from IERS file, TAI−UTC = 37 s | Leap_Second.dat (Bulletin C 72) | ares_time.f90 |
| D-007 | 2026-11-28 | TDB−TT two-term formula with 0.001658 coefficient | web search: two published variants (0.001657 leading term of longer series; 0.001658 two-term form used by Orekit); difference ~1 µs | ares_time.f90 |
| D-008 | 2026-11-28 | RK tableaux generated from SciPy source text | avoids transcription errors; SciPy BSD-3 | tools/gen_rk_tableaux.py |
| D-009 | 2026-11-28 | DLL links libgfortran/libgomp statically | `objdump -p` showed libgomp-1.dll dependency, Python load failed | CMakeLists.txt |
| D-010 | 2026-11-28 | GUI, brand and 3D assets deferred until UI-reference research is done | Governing Addendum §3–4 (research first) | workspace/CURRENT_MILESTONE.md |
| D-011 | 2026-11-29 | Binary files are read through C stdio (ISO_C_BINDING: fopen/fread/_fseeki64 or fseeko), never Fortran unformatted I/O | 20-line reproduction: on MinGW-w64 gfortran 16.2 any unformatted read (stream or direct) makes later internal list-directed reads stop at the decimal point; `decimal='point'` and fixed unit numbers do not help. Related upstream reports: GCC PR 121759, PR 126116. Guarded by a regression check in val_spk | fortran/io/ares_binfile.F90 |
| D-012 | 2026-11-29 | DE440s as default SPK kernel; DE442s supported; kernels downloaded and MD5-verified, not committed | NAIF aa_summaries/aa_checksums; DE440 tech comments (DE441 less accurate for the current century); GM values already DE440 | ADR-003 update |
| D-013 | 2026-11-29 | USSA-1976 Sutherland constant S = 110.4 K (not the 110 K printed in Table 2 of the scanned report) | Table 10 sea-level mu0 = 1.7894e-5 kg/(m s) is reproduced only with 110.4 K (110 K gives 1.7912e-5, +0.1 %); PDAS atmos76 reference implementation uses SUTH = 110.4; web search found no explanation of the printed value | fortran/atmosphere/ares_atm_ussa76.f90 |
| D-014 | 2026-11-29 | Body orientation from IAU 2015 elements generated from NAIF pck00011.tpc; both a true (full) and a mean (no periodic pole terms) orientation | Horizons REF_PLANE=BODY matches the mean model to < 1e-13 deg for 7 planets, but disagrees with the full model by 1.6 deg (Mars), 0.61 deg (Neptune), 0.0041 deg (Jupiter); Horizons Q14 sub-observer point matches the full model (5e-5 deg) with light-time-only geometry, and stellar aberration would move it 6e-3 deg. Generator rejects duplicate assignments and accepts only stand-alone `\begindata` tokens (a prose line in the kernel starts with the token) | fortran/ephemeris/ares_rotation.f90, tools/gen_iau_rotation.py |
| D-015 | 2026-11-29 | Mars atmosphere step 1: bundled measured Pathfinder EDL profile (PDS) through a generic profile model; MCD and Mars-GRAM not bundled; NASA Glenn curve fit rejected | MCD terms forbid redistribution; Mars-GRAM catalogue terms unconfirmed; Glenn page educational, cites MGS data before MGS launch, 4.3 % pressure jump at 7 km; PDS data public with 3-sigma uncertainties | ADR-006 |

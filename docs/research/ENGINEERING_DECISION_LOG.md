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

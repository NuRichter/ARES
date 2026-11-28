# Execution Log

## 2026-11-28 — Session 1: environment, research seed, native engine, validation

1. Workspace inspected: empty directory.
2. Environment audit (docs/ENVIRONMENT_AUDIT.md): Ryzen 5 9600X 6C/12T (znver5, AVX-512), 31 GiB RAM,
   RTX 5060 Ti 16 GiB, gfortran 16.2, CMake 4.4.4, Ninja, Python 3.14 + torch CUDA; Blender, fpm, MPI,
   HDF5, PySide6, VTK absent.
3. Governing Addendum received mid-session: GUI/brand/assets deferred until UI-reference research (D-010).
4. Data acquired from official endpoints: JPL approx-elements page, JPL Horizons DE441 vectors (7 bodies,
   20-day, 2020–2036; 3 bodies daily 2020–2045), JPL astrodynamic/physical parameters, IERS leap seconds.
5. Validation references located and read: NASA/TM-2010-216764 Tables 1–2 (NTRS full text); ULA Mars 2020
   brochure (C3/DLA/RLA).
6. Fortran core written (17 modules), CLI, C ABI, Python binding, test kit, 8 suites, benchmark.
7. First full test run: 5 of 7 Fortran suites failing. Root-cause investigation with diagnostic programs
   (scratch) found 9 defects (docs/TESTING_REPORT.md table); all fixed and re-verified.
8. Final state: 149 PASS / 0 FAIL / 14 WARNING / 9 NOT VALIDATED.
9. Porkchop benchmark: 2.42e6 transfers/s (1 thread) → 1.87e7 (12 threads); CLI writer 13.3 s → 5.5 s.
10. 16 references verified (Crossref + official URLs).
11. Repository initialised; pushed to GitHub per user instruction (created private, switched to public on request).

## 2026-11-28 — Session 1 (cont.): M2a research block
1. MIT licence added (user decision).
2. Software audit (GitHub API + licence files): GMAT Apache-2.0, EMTG NOSA + SNOPT, Trick NOSA, OpenSpace MIT, Basilisk ISC,
   Orekit Apache-2.0, Blender GPL, SPICE rules page.
3. UI reference research pass 1: GMAT DocBook sources, NASA-STD-3001 Vol 2 Rev C (PDF), WCAG 2.2, QGIS manual;
   Blender and a GMAT mirror refused automated fetch (403) and are recorded as not accessed.
4. Reference harvest (OpenAlex search, title gate, Crossref re-verification): main pass 478 + top-up 21;
   15 Crossref mismatches excluded. Totals: 515 unique; 108 recent general; 200 environmental.

## 2026-11-28 — Web demo
1. `demo/tools/build_demo_data.py` computes all demo data with the engine via the Python binding (~1 s).
2. Static page `demo/web/` (HTML/CSS/JS, no framework). Palette validated with the dataviz validator on the ARES
   surfaces (all hard gates pass both themes; light-mode contrast relief via direct labels).
3. Checked in Chrome: data load, tooltip, keyboard navigation, tabs, command search, light/dark, no console errors.
   Fixed: red status dot on a zero FAIL count.

## 2026-11-29 — Session 2: engine generality, environment, literature corpus
1. Native SPK DAF type-2 reader (DE440s); gfortran 16.2 MinGW unformatted-read defect isolated (D-011), binary
   I/O moved to C stdio. Per-body constants table; any planet pair in CLI/C API.
2. U.S. Standard Atmosphere 1976 (0–86 km) from the scanned primary document; S = 110.4 K (D-013).
   Drag coupled into Earth dynamics (co-rotating atmosphere). Static guard for bind(C) label/module clashes.
3. Literature corpus to 2026-11-29. OpenAlex: page > 1 needs an API key (needs the user's e-mail; not sent),
   then the keyless daily budget ran out (HTTP 429) after two topics. Switched discovery to Crossref
   (relevance-ranked cursor paging, throttled, no checkpoint written on failure).
   First pass 61,501 records; precision sample v1 exposed loose gates; gates revised and re-applied at merge
   (48,397 records); sample v2: Tier A 40/40, Tier B 18/40 in scope.

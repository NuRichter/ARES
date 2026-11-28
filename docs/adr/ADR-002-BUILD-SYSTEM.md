# ADR-002 — CMake + Ninja as the primary build; fpm deferred

* **Date:** 2026-11-28
* **Status:** accepted (revisit when fpm is installed)

## Question
FPM, CMake or both?

## Evidence
* Environment audit: CMake 4.4.4 and Ninja 1.13.2 present; `fpm` not installed.
* CMake supports Fortran module dependency scanning, OpenMP discovery, shared libraries, CTest and per-target
  link options (needed for the self-contained DLL).

## Decision
CMake is the source of truth. Build types: `Debug` (`-fcheck=all`, FPE traps), `Release` (`-O2`),
`Validation` (`-O2` with bounds/pointer checks kept on), `Performance` (`-O3 -funroll-loops`, **no**
`-ffast-math`, so IEEE semantics used by validation are preserved). Portable `-march=x86-64-v3` by default,
`-DARES_NATIVE=ON` for `-march=native`.

An `fpm.toml` is **not** added yet: it would be untested. It will be added and verified once fpm is installed.

## Consequences / lessons
CMake runs the C preprocessor on `.f90` files for dependency scanning, so `/*` inside Fortran comments
breaks the build (observed). Avoid C comment tokens in sources.

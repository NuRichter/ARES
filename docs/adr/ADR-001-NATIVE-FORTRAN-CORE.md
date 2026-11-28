# ADR-001 — Native Modern Fortran core behind a coarse C ABI

* **Date:** 2026-11-28
* **Status:** accepted

## Question
How should the scientific engine be structured so that Python can orchestrate it (GUI, ML, data) without
becoming the numerical engine or a performance bottleneck?

## Why it matters
The specification makes Fortran the scientific centre and Python the orchestrator. A poor boundary
(fine-grained calls, Python-side loops) would make cross-language overhead dominate and would duplicate
numerics in two languages.

## Options considered
1. **f2py-generated wrappers** — convenient, but generates per-routine wrappers, couples the build to NumPy's
   build system, and encourages fine-grained calls.
2. **ISO_C_BINDING C ABI + ctypes** (chosen) — standard Fortran 2003+ interoperability; no compiled glue; the
   Python side needs only the shared library.
3. **Python extension in C/C++ calling Fortran** — extra language and build complexity for no measured gain.
4. **Subprocess CLI only** — simplest but forces serialization for every call.

## Decision
* Fortran 2018 library `ares_core` (static) holds all numerics.
* `ares_capi` shared library exports a small set of **batched** `bind(C)` entry points
  (`ares_lambert_solve`, `ares_transfer_compute`, `ares_porkchop`, `ares_optimize`, `ares_ephem_state`,
  `ares_kepler_propagate`, `ares_ode_twobody`, time conversions). One call computes a whole porkchop grid.
* Every entry point returns an integer status (`ares_status`), mirrored as `AresError` in Python.
* Python loads the DLL lazily on first use.
* The same core is exposed as the `ares` CLI.

## Consequences
* The DLL is self-contained on Windows (libgfortran, libquadmath, libgomp linked statically under the GCC
  Runtime Library Exception); only KERNEL32 and the UCRT are imported (verified with `objdump -p`).
* **Lesson recorded:** a `bind(C)` label equal to a module name (`ares_lambert`) compiled without
  diagnostics in gfortran 16.2 but produced infinite self-recursion (stack overflow) when called. Binding
  labels now carry verb suffixes and the rule is documented in `ares_capi.f90`.

## Validation
`tests/python/test_capi_scipy.py`: 16/16 PASS (binding round-trips, error propagation, SciPy equivalence).

## Remaining uncertainty
Linux/macOS shared-library builds are untested.
